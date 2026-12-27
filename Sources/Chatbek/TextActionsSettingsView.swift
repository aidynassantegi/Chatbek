import AppKit

/// Вкладка «Действия»: промпты для выделенного текста, у каждого своё сочетание клавиш.
final class TextActionsSettingsView: NSView, NSTextFieldDelegate, NSTextViewDelegate {
    /// Поменялся список или сочетания: хоткеи нужно зарегистрировать заново.
    var onChange: (() -> Void)?
    var onRecordingChange: ((Bool) -> Void)?
    /// Сочетание действия занято другим действием или приложением.
    var isShortcutTaken: ((UUID) -> Bool)?
    /// Открыть выбор модели рядом с кнопкой.
    var onChooseModel: ((NSView) -> Void)?

    private var actions = TextActionStore.actions
    private let list = NSStackView()
    private let accessLabel = NSTextField(labelWithString: "")
    private let accessButton = NSButton(title: String(localized: "Allow…"), target: nil, action: nil)
    private let modelPopup = NSPopUpButton()
    private let modelName: (ModelRef) -> String
    private var recorders: [UUID: ShortcutRecorder] = [:]
    private var warnings: [UUID: NSTextField] = [:]

    init(modelName: @escaping (ModelRef) -> String) {
        self.modelName = modelName
        super.init(frame: NSRect(x: 0, y: 0, width: SettingsPane.pageWidth, height: 10))

        let intro = note(String(localized: "Select text in any app and press the shortcut: the model rewrites it in place using your prompt."))
        accessLabel.font = .app(ofSize: 12.5)
        accessButton.target = self
        accessButton.action = #selector(allowPressed)
        accessButton.controlSize = .small
        let accessRow = NSStackView(views: [accessLabel, NSView(), accessButton])

        modelPopup.target = self
        modelPopup.action = #selector(modelChanged)
        let modelRow = NSStackView(views: [NSTextField(labelWithString: String(localized: "Model")), NSView(), modelPopup])

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 18

        let add = NSButton(title: String(localized: "Add action"), target: self, action: #selector(addAction))
        let stack = NSStackView(views: [intro, accessRow, modelRow, list, add])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 22, right: 22)
        stack.pin(to: self)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: SettingsPane.pageWidth),
        ])
        for view in [intro, accessRow, modelRow, list] as [NSView] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true
        }
        rebuild()
        updateModel()
        updateAccess()
        // Доступ выдают в Системных настройках: проверяем, когда вернулись.
        NotificationCenter.default.addObserver(self, selector: #selector(updateAccess),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func stopRecording() { recorders.values.forEach { $0.stop() } }

    // MARK: - Действия

    private func rebuild() {
        stopRecording()
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        recorders = [:]
        warnings = [:]
        for (index, action) in actions.enumerated() {
            let block = makeBlock(action, index: index)
            list.addArrangedSubview(block)
            block.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
        }
        list.useAppFont()
    }

    private func makeBlock(_ action: TextAction, index: Int) -> NSView {
        let name = NSTextField(string: action.name)
        name.placeholderString = String(localized: "Name")
        name.tag = index
        name.delegate = self
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let recorder = ShortcutRecorder(shortcut: action.shortcut)
        recorder.onRecordingChange = { [weak self] in self?.onRecordingChange?($0) }
        recorder.onChange = { [weak self] shortcut in
            self?.actions[index].shortcut = shortcut
            self?.save()
        }
        recorders[action.id] = recorder

        let delete = HoverButton(icon: .trash, toolTip: String(localized: "Delete"), pointSize: 13)
        delete.onClick = { [weak self] in
            self?.actions.remove(at: index)
            self?.rebuild()
            self?.save()
        }

        let warning = note(String(localized: "This shortcut is used by another app"))
        warning.textColor = .systemRed
        warning.isHidden = true
        warnings[action.id] = warning

        let promptView = NSTextView()
        promptView.identifier = NSUserInterfaceItemIdentifier(String(index))
        let prompt = textArea(promptView, text: action.prompt, height: 66)

        let header = NSStackView(views: [name, recorder, delete])
        header.spacing = 8
        let block = NSStackView(views: [header, warning, prompt])
        block.orientation = .vertical
        block.alignment = .leading
        block.spacing = 6
        for view in [header, prompt] as [NSView] { view.widthAnchor.constraint(equalTo: block.widthAnchor).isActive = true }
        return block
    }

    @objc private func addAction() {
        actions.append(TextAction(name: String(localized: "New action"), prompt: ""))
        rebuild()
        save()
        layoutSubtreeIfNeeded()
        list.arrangedSubviews.last.map { _ = $0.scrollToVisible($0.bounds) }
    }

    private func save() {
        TextActionStore.actions = actions
        onChange?()
        for (id, warning) in warnings { warning.isHidden = isShortcutTaken?(id) != true }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, actions.indices.contains(field.tag) else { return }
        actions[field.tag].name = field.stringValue
        save()
    }

    func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? NSTextView, let index = view.identifier.flatMap({ Int($0.rawValue) }),
              actions.indices.contains(index) else { return }
        actions[index].prompt = view.string
        save()
    }

    // MARK: - Модель и доступ

    func updateModel() {
        modelPopup.removeAllItems()
        modelPopup.addItem(withTitle: String(localized: "Same as in new chats"))
        if let model = TextActionStore.model {
            modelPopup.addItem(withTitle: modelName(model))
            modelPopup.selectItem(at: 1)
        }
        modelPopup.menu?.addItem(.separator())
        modelPopup.addItem(withTitle: String(localized: "Choose another…"))
    }

    @objc private func modelChanged() {
        if modelPopup.indexOfSelectedItem == 0 {
            TextActionStore.model = nil
        } else if modelPopup.indexOfSelectedItem == modelPopup.numberOfItems - 1 {
            onChooseModel?(modelPopup)
        }
        updateModel()
    }

    @objc private func allowPressed() { TextActionRunner.requestAccess() }

    @objc private func updateAccess() {
        let allowed = TextActionRunner.isAllowed
        accessLabel.stringValue = allowed ? "✓ " + String(localized: "Accessibility access is on")
                                          : String(localized: "Needs Accessibility access to copy and paste for you")
        accessLabel.textColor = allowed ? .systemGreen : .systemOrange
        accessButton.isHidden = allowed
    }

    private func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .app(ofSize: 12.5)
        label.textColor = Palette.secondaryText
        return label
    }

    private func textArea(_ textView: NSTextView, text: String, height: CGFloat) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        textView.isRichText = false
        textView.textColor = Palette.text
        textView.backgroundColor = Palette.composer
        textView.allowsUndo = true
        textView.font = .app(ofSize: 13.5)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.minSize = NSSize(width: 0, height: height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.frame = NSRect(x: 0, y: 0, width: 0, height: height) // ширину задаст autoresizing, начиная с нуля
        textView.string = text
        textView.delegate = self
        scroll.documentView = textView
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
        return scroll
    }
}
