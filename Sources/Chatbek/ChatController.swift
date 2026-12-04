import AppKit

private var helpText: String { String(localized: "/new — new chat,  /chats — list chats,  /open N — open a chat,  /folder — show chat folder in Finder\n⌘N — new chat,  ⌘D — voice input,  ⌃⌘F — full screen,  ⌘, — settings,  Esc — hide window,  ⌃C — stop answer,  Shift+Enter — new line") }

/// Логика одного окна с чатом: какой чат открыт, модель, список чатов, команды. Главное и мини-окно —
/// два таких контроллера над общим ChatHub.
@MainActor
final class ChatController: ChatHubObserver {
    let chatView: ChatView
    private(set) var currentChat: URL?
    private(set) var currentModel: ModelRef?

    /// Открыть настройки на нужной вкладке (0 — основные, 1 — модели, 2 — голос).
    var onOpenSettings: ((Int) -> Void)?
    /// Открылось всплывающее окно (список чатов или моделей): применить к нему скрытие от записи экрана.
    var onPopoverShown: (() -> Void)?
    /// Название окна для Mission Control, ⌘Tab и меню «Окно».
    var onTitleChange: ((String) -> Void)?

    private let hub: ChatHub
    private var store: ChatStore { hub.store }
    private var providers: ProviderStore { hub.providers }
    private let lastChatKey: String
    private let sidebarList: ChatListViewController?
    private var chatListPopover: NSPopover?
    private var modelPopover: NSPopover?
    /// Нумерация из последнего /chats, чтобы /open N совпадал с тем, что видно на экране.
    private var listedChats: [URL] = []

    init(hub: ChatHub, chatView: ChatView, lastChatKey: String, sidebarList: ChatListViewController? = nil) {
        self.hub = hub
        self.chatView = chatView
        self.lastChatKey = lastChatKey
        self.sidebarList = sidebarList

        chatView.onSubmit = { [weak self] text in self?.submit(text) ?? false }
        chatView.onStop = { [weak self] in self?.stopGeneration() }
        chatView.onNewChat = { [weak self] in self?.startNewChat() }
        chatView.onChatList = { [weak self] anchor in self?.showChatList(anchor) }
        chatView.onModelPicker = { [weak self] anchor in self?.showModelPicker(anchor) }

        if let sidebarList {
            sidebarList.focusSearchOnAppear = false
            sidebarList.onOpen = { [weak self] chat in
                guard let self, chat != self.currentChat else { return }
                self.openChat(chat)
            }
            sidebarList.onDelete = { [weak self] chat in self?.deleteChat(chat) ?? false }
            sidebarList.onSettings = { [weak self] in self?.onOpenSettings?(0) }
        }
        hub.addObserver(self)
    }

    /// Всплывающие окна этого контроллера — для скрытия от записи экрана.
    var popoverWindows: [NSWindow] {
        [chatListPopover, modelPopover].compactMap { $0?.contentViewController?.view.window }
    }

    func closePopovers() {
        chatListPopover?.close()
        modelPopover?.close()
    }

    /// Открыть чат, который был открыт в этом окне в прошлый раз.
    func restoreLastChat() {
        let last = UserDefaults.standard.string(forKey: lastChatKey).map { URL(fileURLWithPath: $0) }
        if let last, FileManager.default.fileExists(atPath: ChatStore.markdownURL(last).path) {
            openChat(last)
        } else {
            startNewChat()
        }
    }

    // MARK: - Чаты

    func startNewChat() {
        currentChat = nil
        UserDefaults.standard.removeObject(forKey: lastChatKey)
        setTitle(String(localized: "New chat"))
        currentModel = providers.defaultModel
        updateModelTitle()
        chatView.clear()
        chatView.setBusy(false)
        refreshSidebar()
    }

    func openChat(_ chat: URL) {
        currentChat = chat
        UserDefaults.standard.set(chat.path, forKey: lastChatKey)
        setTitle(chat.lastPathComponent)
        // Старые чаты без .model велись в Claude Code.
        currentModel = store.model(for: chat)
            ?? (store.sessionID(for: chat) != nil && ClaudeRunner.isInstalled
                ? ModelRef(provider: .claudeCode, id: "default") : providers.defaultModel)
        updateModelTitle()
        chatView.clear()
        for (role, text) in store.messages(in: chat) {
            switch role {
            case .user: chatView.showUser(text)
            case .assistant: chatView.showAssistant(text)
            }
        }
        if hub.isRunning(chat) {
            chatView.beginAssistant(partial: hub.partialAnswer(chat) ?? "")
        }
        chatView.setBusy(hub.isRunning(chat))
        refreshSidebar()
    }

    func revealChat() {
        let url = currentChat ?? store.root
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func stopGeneration() { hub.stop(currentChat) }

    func refreshSidebar() {
        sidebarList?.reload(chats: store.infos(), current: currentChat)
    }

    private func setTitle(_ title: String) {
        chatView.title = title
        onTitleChange?(title)
    }

    @discardableResult
    private func deleteChat(_ chat: URL) -> Bool {
        do {
            try hub.delete(chat)
            return true
        } catch {
            chatView.showError(String(localized: "Couldn't delete chat: \(error.localizedDescription)"))
            return false
        }
    }

    private func showChatList(_ anchor: NSView) {
        if let chatListPopover, chatListPopover.isShown {
            chatListPopover.close()
            return
        }
        let list = ChatListViewController(chats: store.infos(), current: currentChat)
        let popover = NSPopover()
        popover.contentViewController = list
        popover.behavior = .transient
        list.onOpen = { [weak self, weak popover] chat in
            popover?.close()
            self?.openChat(chat)
        }
        list.onDelete = { [weak self] chat in self?.deleteChat(chat) ?? false }
        list.onSettings = { [weak self, weak popover] in
            popover?.close()
            self?.onOpenSettings?(0)
        }
        chatListPopover = popover
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor.isFlipped ? .maxY : .minY)
        onPopoverShown?()
    }

    // MARK: - Модели

    func updateModelTitle() {
        if currentModel == nil { currentModel = providers.defaultModel }
        chatView.modelTitle = currentModel.map(providers.displayName) ?? String(localized: "Choose model")
    }

    private func showModelPicker(_ anchor: NSView) {
        if let modelPopover, modelPopover.isShown {
            modelPopover.close()
            return
        }
        let sections = providers.availableProviders.compactMap { kind -> (ProviderKind, [ModelInfo])? in
            guard let models = providers.models[kind], !models.isEmpty else { return nil }
            return (kind, models)
        }
        let picker = ModelPickerViewController(sections: sections, selected: currentModel)
        let popover = NSPopover()
        popover.contentViewController = picker
        popover.behavior = .transient
        picker.onSelect = { [weak self, weak popover] model in
            popover?.close()
            self?.selectModel(model)
        }
        picker.onSettings = { [weak self, weak popover] in
            popover?.close()
            self?.onOpenSettings?(1)
        }
        modelPopover = popover
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        onPopoverShown?()
    }

    private func selectModel(_ model: ModelRef) {
        currentModel = model
        providers.defaultModel = model
        if let currentChat {
            store.setModel(model, for: currentChat)
            // Сессия Claude Code не знает ответов других моделей: при возврате к нему уйдёт вся история.
            if model.provider != .claudeCode { store.setSessionID(nil, for: currentChat) }
        }
        updateModelTitle()
    }

    // MARK: - Ввод

    private func submit(_ text: String) -> Bool {
        if text.hasPrefix("/") {
            runCommand(text)
            return true
        }
        guard !hub.isRunning(currentChat) else { return false }
        guard let model = currentModel, providers.isAvailable(model.provider) else {
            chatView.showError(String(localized: "No model connected. Choose a model below or add a key in Settings → Models."))
            return false
        }

        let chat: URL
        if let currentChat {
            chat = currentChat
        } else {
            do {
                chat = try store.createChat(firstMessage: text)
            } catch {
                chatView.showError(String(localized: "Couldn't create chat folder: \(error.localizedDescription)"))
                return false
            }
            currentChat = chat
            UserDefaults.standard.set(chat.path, forKey: lastChatKey)
            setTitle(chat.lastPathComponent)
        }

        chatView.showUser(text)
        chatView.beginAssistant()
        chatView.setBusy(true)
        hub.send(text, in: chat, model: model)
        return true
    }

    private func runCommand(_ line: String) {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)

        switch parts[0] {
        case "/new":
            startNewChat()
        case "/chats":
            listedChats = Array(store.chats().prefix(30))
            if listedChats.isEmpty {
                chatView.showSystem(String(localized: "No chats yet"))
            } else {
                let lines = listedChats.enumerated().map { index, chat in
                    "\(index + 1).  \(chat.lastPathComponent)\(chat == currentChat ? "  " + String(localized: "← current") : "")"
                }
                chatView.showSystem(lines.joined(separator: "\n") + "\n\n" + String(localized: "/open N to open"))
            }
        case "/open":
            if listedChats.isEmpty { listedChats = Array(store.chats().prefix(30)) }
            if parts.count == 2, let n = Int(parts[1]), listedChats.indices.contains(n - 1) {
                openChat(listedChats[n - 1])
            } else {
                chatView.showError(String(localized: "Give a number from /chats, e.g. /open 2"))
            }
        case "/folder":
            revealChat()
        case "/help":
            chatView.showSystem(helpText)
        default:
            chatView.showError(String(localized: "Unknown command \(parts[0]). /help lists commands"))
        }
    }

    // MARK: - События двигателя

    func hub(didStream chunk: String, in chat: URL) {
        guard chat == currentChat else { return }
        // Вопрос задан в другом окне: подхватываем чат целиком, дальше ответ печатается и здесь.
        if chatView.isStreaming { chatView.streamAssistant(chunk) } else { openChat(chat) }
    }

    func hub(didFinish chat: URL, outcome: ChatOutcome) {
        guard chat == currentChat else { return }
        // Вопрос задан в другом окне, а здесь открыт тот же чат: показываем вопрос и ответ из chat.md.
        if !chatView.isStreaming {
            openChat(chat)
        } else {
            chatView.endAssistant()
            switch outcome {
            case .success: break
            case .interrupted: chatView.showSystem(String(localized: "Answer stopped"))
            case .failed(let message): chatView.showError(message)
            }
        }
        chatView.setBusy(false)
    }

    func hub(didRename chat: URL, to renamed: URL) {
        listedChats = listedChats.map { $0 == chat ? renamed : $0 }
        guard chat == currentChat else { return }
        currentChat = renamed
        UserDefaults.standard.set(renamed.path, forKey: lastChatKey)
        setTitle(renamed.lastPathComponent)
    }

    func hub(didDelete chat: URL) {
        if chat == currentChat { startNewChat() }
    }

    func hubChatsChanged() { refreshSidebar() }
}
