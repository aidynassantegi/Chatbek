import AppKit
import ServiceManagement

/// Приложение целиком: главное окно и мини-окно, меню, Dock, menu bar, хоткей, настройки, голос.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let onTopKey = "alwaysOnTop"
    private let miniFrameName = "ChatbekWindow"
    private let mainFrameName = "ChatbekMainWindow"
    private let hideFromCaptureKey = "hideFromCapture"

    private let store = ChatStore()
    private let providers = ProviderStore()
    private lazy var hub = ChatHub(store: store, providers: providers)

    private var mainWindow: MainWindow!
    private var main: ChatController!
    private var miniPanel: FloatingPanel!
    private var mini: ChatController!

    /// Через столько после закрытия мини-окно открывается с чистым полем, а не с прошлым чатом.
    private static let miniFreshAfter: TimeInterval = 10 * 60
    private var miniHiddenAt: Date?

    private var statusItem: NSStatusItem!
    private var miniItem: NSMenuItem!
    private var recentMenu: NSMenu!
    private var privacyItem: NSMenuItem!
    private var hotKey: HotKey?
    private var shortcut = Shortcut.load()
    private lazy var textActions = TextActionRunner(providers: providers)
    private var actionHotKeys: [UUID: HotKey] = [:]
    private var actionModelPopover: NSPopover?
    private var mainView: MainView!
    private weak var generalView: SettingsView?
    private weak var providersView: ProvidersSettingsView?

    private let recorder = AudioRecorder()
    /// Окно, в котором идёт запись голоса: туда же вставим распознанный текст.
    private weak var dictating: ChatController?

    /// Окно, с которым сейчас работают: мини, если оно в фокусе, иначе главное.
    private var active: ChatController { miniPanel.isKeyWindow ? mini : main }

    func applicationWillTerminate(_ notification: Notification) {
        WhisperTranscriber.shared.unload()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [onTopKey: true, ChatHub.autoTitleKey: true])
        buildMainMenu()
        buildMainWindow()
        buildMiniPanel()
        buildStatusItem()
        registerHotKey()
        registerActionHotKeys()
        providers.onChange = { [weak self] in
            guard let self else { return }
            self.main.updateModelTitle()
            self.mini.updateModelTitle()
            self.providersView?.update(self.providers)
        }
        providers.refreshAll()

        main.restoreLastChat()
        mini.startNewChat()
        applyHideFromCapture()
        updateVoiceAvailability()
        showMainWindow()
    }

    /// Клик по иконке в Dock, когда главное окно закрыто, — открыть его снова.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    /// Закрыли главное окно — приложение продолжает жить в Dock, menu bar и по хоткею.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: - Окна

    private func buildMainWindow() {
        let size = NSSize(width: 1100, height: 720)
        mainWindow = MainWindow(contentRect: NSRect(origin: .zero, size: size))
        if !mainWindow.setFrameUsingName(mainFrameName) { mainWindow.center() }
        mainWindow.setFrameAutosaveName(mainFrameName)

        let chatView = ChatView(frame: NSRect(origin: .zero, size: size))
        let sidebarList = ChatListViewController(chats: [], current: nil)
        sidebarList.focusSearchOnAppear = false
        mainView = MainView(frame: NSRect(origin: .zero, size: size), chatView: chatView)
        mainView.sidebar.setList(sidebarList.view)
        mainWindow.contentView = mainView
        mainWindow.typingTarget = chatView.inputView
        mainWindow.onCancel = { [weak self] in self?.closeSettings() }

        main = makeController(chatView, lastChatKey: "lastChat", sidebarList: sidebarList)
        main.onTitleChange = { [weak self] title in self?.mainWindow.title = title }
        mainView.sidebar.onNewChat = { [weak self] in self?.main.startNewChat() }
        chatView.onEscape = { [weak self] in self?.cancelDictationIfNeeded() }
        chatView.onSwitchWindow = { [weak self] in self?.openInMini() }
    }

    private func buildMiniPanel() {
        let size = NSSize(width: 460, height: 480)
        miniPanel = FloatingPanel(contentRect: NSRect(origin: .zero, size: size))
        miniPanel.onHide = { [weak self] in self?.hideMini() }
        if !miniPanel.setFrameUsingName(miniFrameName), let vf = NSScreen.main?.visibleFrame {
            // По центру в верхней трети экрана, как Spotlight и Raycast.
            miniPanel.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.maxY - size.height - vf.height * 0.2))
        }
        miniPanel.setFrameAutosaveName(miniFrameName)
        applyOnTop()

        let chatView = ChatView(frame: NSRect(origin: .zero, size: size))
        chatView.mode = .mini
        let glass = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        BubbleView(color: Palette.miniBackground, radius: 0).pin(to: glass)
        chatView.pin(to: glass)
        miniPanel.contentView = glass
        miniPanel.typingTarget = chatView.inputView

        chatView.onHeightChange = { [weak self] height, compact in self?.miniPanel.fit(height: height, compact: compact) }
        mini = makeController(chatView, lastChatKey: "lastMiniChat")
        mini.onTitleChange = { [weak self] title in self?.miniPanel.title = title }
        chatView.onEscape = { [weak self] in
            guard let self else { return }
            // Esc во время записи отменяет её, иначе прячет мини-окно.
            if !self.cancelDictationIfNeeded() { self.hideMini() }
        }
        chatView.onSwitchWindow = { [weak self] in self?.openInMain() }
    }

    private func makeController(_ chatView: ChatView, lastChatKey: String,
                                sidebarList: ChatListViewController? = nil) -> ChatController {
        let controller = ChatController(hub: hub, chatView: chatView, lastChatKey: lastChatKey, sidebarList: sidebarList)
        controller.onOpenSettings = { [weak self] tab in self?.openSettings(tab: tab) }
        controller.onPopoverShown = { [weak self] in self?.applyHideFromCapture() }
        chatView.onMic = { [weak self, weak controller] in
            guard let controller else { return }
            self?.dictate(in: controller)
        }
        return controller
    }

    @objc func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        mainWindow.makeKeyAndOrderFront(nil)
        if mainView.settings == nil { mainWindow.makeFirstResponder(main.chatView.inputView) }
    }

    /// Хоткей: показать мини-окно поверх всего, не вытаскивая главное окно; повторно — спрятать.
    @objc func toggleMini() {
        if miniPanel.isVisible && miniPanel.isKeyWindow { return hideMini() }
        // Вернулись не сразу — скорее всего, с новым вопросом. Прошлый чат остаётся в списке.
        if !miniPanel.isVisible, let miniHiddenAt, Date().timeIntervalSince(miniHiddenAt) > Self.miniFreshAfter,
           !mini.chatView.isStreaming, !mini.chatView.hasDraft {
            mini.startNewChat()
        }
        showMini()
    }

    private func showMini() {
        mini.chatView.reportHeight() // сразу нужной высоты, без скачка на глазах
        miniPanel.makeKeyAndOrderFront(nil)
        miniPanel.makeFirstResponder(mini.chatView.inputView)
    }

    private func hideMini() {
        if dictating === mini { stopDictation(transcribe: false) }
        mini.closePopovers()
        miniPanel.orderOut(nil)
        miniHiddenAt = Date()
    }

    /// Кнопка в мини-окне или ⌃⌘F: открыть тот же чат в главном окне.
    private func openInMain() {
        if let chat = mini.currentChat { main.openChat(chat) } else { main.startNewChat() }
        closeSettings()
        hideMini()
        showMainWindow()
    }

    /// Кнопка в главном окне: открыть тот же чат в мини-окне поверх всех окон.
    private func openInMini() {
        if let chat = main.currentChat { mini.openChat(chat) } else { mini.startNewChat() }
        showMini()
    }

    /// ⌃⌘F: в главном окне — полный экран macOS и обратно, в мини-окне — перейти в главное.
    @objc func fullScreenShortcut() {
        if miniPanel.isKeyWindow { openInMain() } else { mainWindow.toggleFullScreen(nil) }
    }

    private func applyOnTop() {
        miniPanel.level = UserDefaults.standard.bool(forKey: onTopKey) ? .floating : .normal
    }

    // MARK: - Действия для активного окна (меню и горячие клавиши)

    @objc func newChat() {
        if active === main { closeSettings() }
        active.startNewChat()
        if active === main { showMainWindow() }
    }

    @objc func revealChat() { active.revealChat() }
    @objc func stopGeneration() { active.stopGeneration() }
    @objc func showSettings() { openSettings(tab: 0) }

    // MARK: - Хоткей

    private func registerHotKey() {
        hotKey = nil // старый снимается в deinit
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            self?.toggleMini()
        }
        miniItem.title = String(localized: "Mini window (\(shortcut.label))")
        statusItem.button?.toolTip = hotKey?.isRegistered == false
            ? String(localized: "\(shortcut.label) is used by another app") : nil
    }

    /// Хоткеи действий над выделенным текстом. Действие без промпта ничего не делает.
    private func registerActionHotKeys() {
        actionHotKeys = [:]
        for action in TextActionStore.actions {
            guard let shortcut = action.shortcut,
                  !action.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            actionHotKeys[action.id] = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
                self?.textActions.run(action)
            }
        }
    }

    /// Пока записывают новое сочетание, старые не должны срабатывать.
    private func suspendHotKeys(_ suspended: Bool) {
        if suspended {
            hotKey = nil
            actionHotKeys = [:]
        } else {
            registerHotKey()
            registerActionHotKeys()
        }
    }

    private func showActionModelPicker(_ anchor: NSView, settings: TextActionsSettingsView) {
        let sections = providers.availableProviders.compactMap { kind in providers.models[kind].map { (kind, $0) } }
        let picker = ModelPickerViewController(sections: sections, selected: TextActionStore.model)
        let popover = NSPopover()
        popover.contentViewController = picker
        popover.behavior = .transient
        picker.onSelect = { [weak popover, weak settings] model in
            popover?.close()
            TextActionStore.model = model
            settings?.updateModel()
        }
        picker.onSettings = { [weak self, weak popover] in
            popover?.close()
            self?.openSettings(tab: 1)
        }
        actionModelPopover = popover
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        applyHideFromCapture()
    }

    // MARK: - Настройки

    private func openSettings(tab: Int) {
        if let settings = mainView.settings {
            settings.select(tab)
            showMainWindow()
            return
        }

        let general = SettingsView(shortcut: shortcut)
        generalView = general
        general.setFolder(store.root)
        general.setHotKeyAvailable(hotKey?.isRegistered != false)
        general.onTopCheckbox.state = UserDefaults.standard.bool(forKey: onTopKey) ? .on : .off
        general.loginCheckbox.state = SMAppService.mainApp.status == .enabled ? .on : .off
        general.recorder.onRecordingChange = { [weak self] recording in
            self?.suspendHotKeys(recording)
        }
        general.recorder.onChange = { [weak self, weak general] newShortcut in
            guard let self else { return }
            self.shortcut = newShortcut
            newShortcut.save()
            self.registerHotKey()
            general?.setHotKeyAvailable(self.hotKey?.isRegistered != false)
        }
        general.onTopCheckbox.target = self
        general.onTopCheckbox.action = #selector(onTopChanged(_:))
        general.loginCheckbox.target = self
        general.loginCheckbox.action = #selector(launchAtLoginChanged(_:))
        general.autoTitleCheckbox.state = UserDefaults.standard.bool(forKey: ChatHub.autoTitleKey) ? .on : .off
        general.autoTitleCheckbox.target = self
        general.autoTitleCheckbox.action = #selector(autoTitleChanged(_:))
        general.hideFromCaptureCheckbox.state = UserDefaults.standard.bool(forKey: hideFromCaptureKey) ? .on : .off
        general.hideFromCaptureCheckbox.target = self
        general.hideFromCaptureCheckbox.action = #selector(toggleHideFromCapture)
        general.folderButton.target = self
        general.folderButton.action = #selector(chooseRoot)

        let models = ProvidersSettingsView(store: providers)
        models.onKeyChange = { [weak self] kind, key in
            guard let self, key != (self.providers.apiKey(kind) ?? "") else { return }
            self.providers.setAPIKey(key, for: kind)
            self.providers.refresh(kind)
            models.update(self.providers)
        }
        models.onCustomURLChange = { [weak self] url in
            guard let self, url != (self.providers.customBaseURL ?? "") else { return }
            self.providers.customBaseURL = url
            self.providers.refresh(.custom)
        }
        models.onRefresh = { [weak self] kind in self?.providers.refresh(kind) }
        providersView = models

        let voice = VoiceSettingsView()
        voice.onChange = { [weak self] in self?.updateVoiceAvailability() }

        let actions = TextActionsSettingsView { [weak self] in self?.providers.displayName($0) ?? $0.id }
        actions.onChange = { [weak self] in self?.registerActionHotKeys() }
        actions.onRecordingChange = { [weak self] in self?.suspendHotKeys($0) }
        actions.isShortcutTaken = { [weak self] id in self?.actionHotKeys[id]?.isRegistered == false }
        actions.onChooseModel = { [weak self, weak actions] anchor in
            if let actions { self?.showActionModelPicker(anchor, settings: actions) }
        }

        let pane = SettingsPane(pages: [(.settings, String(localized: "General"), general), (.cpu, String(localized: "Models"), models),
                                        (.mic, String(localized: "Voice"), voice), (.wand, String(localized: "Actions"), actions)])
        pane.onClose = { [weak self] in self?.closeSettings() }
        mainView.showSettings(pane)
        pane.select(tab)
        mainWindow.typingTarget = nil // поля ввода чата не видно: печать туда не перенаправляем
        mainWindow.title = String(localized: "Settings")
        showMainWindow()
    }

    /// Вернуться из настроек к чату. Возвращает true, если настройки были открыты.
    @discardableResult
    private func closeSettings() -> Bool {
        guard mainView.settings != nil else { return false }
        mainWindow.makeFirstResponder(nil) // сохранить ключ из поля, в котором ещё курсор
        mainView.showSettings(nil)
        mainWindow.typingTarget = main.chatView.inputView
        mainWindow.title = main.chatView.title
        mainWindow.makeFirstResponder(main.chatView.inputView)
        return true
    }

    @objc private func autoTitleChanged(_ sender: NSButton) {
        UserDefaults.standard.set(sender.state == .on, forKey: ChatHub.autoTitleKey)
    }

    @objc private func onTopChanged(_ sender: NSButton) {
        UserDefaults.standard.set(sender.state == .on, forKey: onTopKey)
        applyOnTop()
    }

    @objc private func launchAtLoginChanged(_ sender: NSButton) {
        do {
            if sender.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Chatbek: launch at login error: \(error)")
        }
        sender.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func chooseRoot() {
        let openPanel = NSOpenPanel()
        openPanel.canChooseDirectories = true
        openPanel.canChooseFiles = false
        openPanel.canCreateDirectories = true
        openPanel.directoryURL = store.root
        openPanel.prompt = String(localized: "Choose")
        guard openPanel.runModal() == .OK, let url = openPanel.url else { return }
        store.root = url
        generalView?.setFolder(url)
        main.startNewChat()
        mini.startNewChat()
    }

    // MARK: - Голосовой ввод

    private func updateVoiceAvailability() {
        main.chatView.voiceAvailable = VoiceSettings.isReady
        mini.chatView.voiceAvailable = VoiceSettings.isReady
    }

    /// ⌘D в активном окне.
    @objc func toggleDictation() {
        if active === main { closeSettings() }
        dictate(in: active)
    }

    /// 🎤 или ⌘D: первое нажатие начинает запись, второе — распознаёт и вставляет текст в поле ввода.
    private func dictate(in controller: ChatController) {
        guard VoiceSettings.isReady else {
            openSettings(tab: 2) // голос выключен или модель не скачана — показываем, где это включить
            return
        }
        if let dictating {
            let sameWindow = dictating === controller
            stopDictation(transcribe: sameWindow)
            if sameWindow { return }
        }
        startDictation(in: controller)
    }

    private func startDictation(in controller: ChatController) {
        AudioRecorder.requestPermission { [weak self, weak controller] granted in
            guard let self, let controller else { return }
            guard granted else {
                controller.chatView.showError(String(localized: "No access to the microphone. Allow Chatbek in System Settings → Privacy & Security → Microphone."))
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(url)
                }
                return
            }
            do {
                try self.recorder.start()
                self.dictating = controller
                controller.chatView.voiceState = .recording
            } catch {
                controller.chatView.showError(String(localized: "Couldn't start recording: \(error.localizedDescription)"))
            }
        }
    }

    /// Esc во время записи: отменить её. Возвращает true, если запись шла.
    @discardableResult
    private func cancelDictationIfNeeded() -> Bool {
        guard dictating != nil else { return false }
        stopDictation(transcribe: false)
        return true
    }

    private func stopDictation(transcribe: Bool) {
        guard let controller = dictating else { return }
        let samples = recorder.stop()
        dictating = nil
        guard transcribe, let model = VoiceModel.find(VoiceSettings.modelID) else {
            controller.chatView.voiceState = .idle
            return
        }
        controller.chatView.voiceState = .transcribing
        WhisperTranscriber.shared.transcribe(samples, modelURL: model.localURL, language: VoiceSettings.language,
                                             prompt: Vocabulary.prompt()) { [weak controller] result in
            guard let controller else { return }
            controller.chatView.voiceState = .idle
            switch result {
            case .success(let text):
                let fixed = Vocabulary.apply(text)
                if !fixed.isEmpty { controller.chatView.insertTranscript(fixed) }
            case .failure(let error):
                controller.chatView.showError(error.localizedDescription)
            }
        }
    }

    // MARK: - Скрытие от записи экрана

    @objc private func toggleHideFromCapture() {
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: hideFromCaptureKey), forKey: hideFromCaptureKey)
        applyHideFromCapture()
    }

    /// Окна с sharingType = .none не попадают в скриншоты, запись и показ экрана, но видны на самом Mac.
    private func applyHideFromCapture() {
        let hidden = UserDefaults.standard.bool(forKey: hideFromCaptureKey)
        let type: NSWindow.SharingType = hidden ? .none : .readOnly
        let windows = [mainWindow, miniPanel, textActions.hud,
                       actionModelPopover?.contentViewController?.view.window] + main.popoverWindows + mini.popoverWindows
        windows.compactMap { $0 }.forEach { $0.sharingType = type }
        privacyItem?.state = hidden ? .on : .off
        main.chatView.isHiddenFromCapture = hidden
        mini.chatView.isHiddenFromCapture = hidden
        generalView?.hideFromCaptureCheckbox.state = hidden ? .on : .off
    }

    // MARK: - Меню приложения

    /// Строка меню сверху, как у обычного приложения macOS: Chatbek, File, Edit, View, Window.
    private func buildMainMenu() {
        let menu = NSMenu()

        let app = NSMenu()
        app.addItem(NSMenuItem(title: String(localized: "About Chatbek"),
                               action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""))
        app.addItem(.separator())
        app.addItem(menuItem(String(localized: "Settings…"), #selector(showSettings), ","))
        app.addItem(.separator())
        app.addItem(NSMenuItem(title: String(localized: "Hide Chatbek"), action: #selector(NSApplication.hide(_:)),
                               keyEquivalent: "h"))
        let hideOthers = NSMenuItem(title: String(localized: "Hide Others"),
                                    action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        app.addItem(hideOthers)
        app.addItem(NSMenuItem(title: String(localized: "Show All"),
                               action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""))
        app.addItem(.separator())
        app.addItem(menuItem(String(localized: "Quit Chatbek"), #selector(quit), "q"))
        addSubmenu(app, title: "Chatbek", to: menu)

        let file = NSMenu(title: String(localized: "File"))
        file.addItem(menuItem(String(localized: "New chat"), #selector(newChat), "n"))
        file.addItem(menuItem(String(localized: "Mini window"), #selector(toggleMini), ""))
        file.addItem(menuItem(String(localized: "Show chat in Finder"), #selector(revealChat), "o"))
        file.addItem(.separator())
        file.addItem(NSMenuItem(title: String(localized: "Close Window"), action: #selector(NSWindow.performClose(_:)),
                                keyEquivalent: "w"))
        addSubmenu(file, title: file.title, to: menu)

        let edit = NSMenu(title: String(localized: "Edit"))
        edit.addItem(NSMenuItem(title: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: String(localized: "Select All"), action: #selector(NSResponder.selectAll(_:)),
                                keyEquivalent: "a"))
        edit.addItem(.separator())
        edit.addItem(menuItem(String(localized: "Voice input"), #selector(toggleDictation), "d"))
        addSubmenu(edit, title: edit.title, to: menu)

        let view = NSMenu(title: String(localized: "View"))
        let fullScreen = menuItem(String(localized: "Toggle Full Screen"), #selector(fullScreenShortcut), "f")
        fullScreen.keyEquivalentModifierMask = [.control, .command]
        view.addItem(fullScreen)
        addSubmenu(view, title: view.title, to: menu)

        let window = NSMenu(title: String(localized: "Window"))
        window.addItem(NSMenuItem(title: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)),
                                  keyEquivalent: "m"))
        window.addItem(NSMenuItem(title: String(localized: "Zoom"), action: #selector(NSWindow.performZoom(_:)),
                                  keyEquivalent: ""))
        window.addItem(.separator())
        window.addItem(menuItem(String(localized: "Main window"), #selector(showMainWindow), "0"))
        addSubmenu(window, title: window.title, to: menu)
        NSApp.windowsMenu = window

        NSApp.mainMenu = menu
    }

    private func addSubmenu(_ submenu: NSMenu, title: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        menu.addItem(item)
    }

    private func menuItem(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // MARK: - Menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Self.statusIcon()

        let menu = NSMenu()
        menu.addItem(makeItem(String(localized: "Open Chatbek"), #selector(showMainWindow)))
        miniItem = makeItem(String(localized: "Mini window"), #selector(toggleMini))
        menu.addItem(miniItem)
        menu.addItem(makeItem(String(localized: "New chat"), #selector(newChatInMain)))

        let recentItem = NSMenuItem(title: String(localized: "Recent chats"), action: nil, keyEquivalent: "")
        recentMenu = NSMenu()
        recentMenu.delegate = self
        recentItem.submenu = recentMenu
        menu.addItem(recentItem)

        menu.addItem(.separator())
        privacyItem = makeItem(String(localized: "Hide from screen sharing and recording"), #selector(toggleHideFromCapture))
        menu.addItem(privacyItem)
        menu.addItem(makeItem(String(localized: "Settings…"), #selector(showSettings)))
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Quit"), #selector(quit)))
        statusItem.menu = menu
    }

    @objc private func newChatInMain() {
        closeSettings()
        main.startNewChat()
        showMainWindow()
    }

    /// Силуэт иконки приложения для menu bar: облачко с вырезанными строками текста.
    /// Шаблонное изображение, поэтому macOS сама красит его под светлую и тёмную строку меню.
    private static func statusIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            let bubble = NSBezierPath(roundedRect: NSRect(x: 1, y: 3.5, width: 16, height: 11.5),
                                      xRadius: 4.5, yRadius: 4.5)
            bubble.move(to: NSPoint(x: 3.2, y: 5))
            bubble.line(to: NSPoint(x: 2, y: 0.8))
            bubble.line(to: NSPoint(x: 7.5, y: 3.8))
            bubble.close()
            NSColor.black.setFill()
            bubble.fill()

            NSGraphicsContext.current?.compositingOperation = .destinationOut
            for (y, width) in [(9.8, 8.0), (6.6, 5.0)] {
                NSBezierPath(roundedRect: NSRect(x: 5, y: y, width: width, height: 1.7), xRadius: 0.85, yRadius: 0.85).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Chatbek"
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === recentMenu else { return }
        menu.removeAllItems()
        let chats = store.chats().prefix(15)
        if chats.isEmpty {
            menu.addItem(NSMenuItem(title: String(localized: "No chats yet"), action: nil, keyEquivalent: ""))
        }
        for chat in chats {
            let item = makeItem(chat.lastPathComponent, #selector(openRecent(_:)))
            item.representedObject = chat
            item.state = chat == main.currentChat ? .on : .off
            menu.addItem(item)
        }
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let chat = sender.representedObject as? URL else { return }
        closeSettings()
        main.openChat(chat)
        showMainWindow()
    }

    private func makeItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func quit() {
        hub.stopAll()
        NSApp.terminate(nil)
    }
}
