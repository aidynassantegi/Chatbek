import AppKit

/// Вкладка «Голос»: включение, модели Whisper со скачиванием, язык и словарь пользователя.
final class VoiceSettingsView: NSView, NSTextViewDelegate {
    /// Что-то поменялось: включение, модель или её наличие — кнопку микрофона нужно обновить.
    var onChange: (() -> Void)?

    private let enabledCheckbox = NSButton(checkboxWithTitle: String(localized: "Enable voice input"), target: nil, action: nil)
    private let languagePopup = NSPopUpButton()
    private let modelsStack = NSStackView()
    private let vocabularyView = NSTextView()
    private let replacementsView = NSTextView()
    private let languages = [("auto", String(localized: "Auto: Russian or English")),
                             ("ru", String(localized: "Russian")), ("en", String(localized: "English"))]

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: SettingsPane.pageWidth, height: 10))

        enabledCheckbox.target = self
        enabledCheckbox.action = #selector(enabledChanged)
        enabledCheckbox.state = VoiceSettings.isEnabled ? .on : .off
        let enabledHint = note(String(localized: "Speak instead of typing: the 🎤 button in the message field or ⌘D. Recognition runs locally on this Mac."))

        modelsStack.orientation = .vertical
        modelsStack.alignment = .leading
        modelsStack.spacing = 10

        for (_, title) in languages { languagePopup.addItem(withTitle: title) }
        languagePopup.selectItem(at: languages.firstIndex { $0.0 == VoiceSettings.language } ?? 0)
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)
        let languageRow = NSStackView(views: [NSTextField(labelWithString: String(localized: "Language")), NSView(), languagePopup])

        let vocabularyScroll = textArea(vocabularyView, text: VoiceSettings.vocabulary, height: 64)
        let replacementsScroll = textArea(replacementsView, text: VoiceSettings.replacements, height: 52)

        let stack = NSStackView(views: [
            enabledCheckbox, enabledHint,
            heading(String(localized: "Speech model")), modelsStack,
            languageRow,
            heading(String(localized: "Your words")),
            note(String(localized: "Names, terms, English words you use: comma-separated or one per line. Recognition expects them and spells them this way.")),
            vocabularyScroll,
            heading(String(localized: "Corrections")),
            note(String(localized: "If a word is still recognized wrong, one rule per line: as recognized → correct")),
            replacementsScroll,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.setCustomSpacing(4, after: enabledCheckbox)
        stack.setCustomSpacing(18, after: enabledHint)
        stack.setCustomSpacing(16, after: modelsStack)
        stack.setCustomSpacing(18, after: languageRow)
        stack.setCustomSpacing(16, after: vocabularyScroll)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 22, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: SettingsPane.pageWidth),
        ])
        for view in stack.arrangedSubviews where view !== enabledCheckbox {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true
        }

        VoiceModelStore.shared.onChange = { [weak self] in
            self?.rebuildModels()
            self?.onChange?()
        }
        rebuildModels()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Модели

    private func rebuildModels() {
        modelsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for model in VoiceModel.all {
            let row = modelRow(model)
            modelsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: modelsStack.widthAnchor).isActive = true
        }
        modelsStack.useAppFont()
    }

    private func modelRow(_ model: VoiceModel) -> NSView {
        let store = VoiceModelStore.shared
        let recommended = model.id == VoiceModel.recommended.id ? " · " + String(localized: "Recommended") : ""
        let title = NSTextField(labelWithString: "\(model.name) · \(model.sizeText)\(recommended)")
        title.font = .app(ofSize: 14, weight: .semibold)
        let detail = NSTextField(labelWithString: store.errors[model.id].map { "✕ \($0)" } ?? model.detail)
        detail.font = .app(ofSize: 12.5)
        detail.textColor = store.errors[model.id] == nil ? Palette.secondaryText : .systemRed
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let texts = NSStackView(views: [title, detail])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2

        var controls: [NSView] = []
        let index = VoiceModel.all.firstIndex { $0.id == model.id }!
        if let progress = store.progress[model.id] {
            let bar = NSProgressIndicator()
            bar.isIndeterminate = false
            bar.doubleValue = progress * 100
            bar.controlSize = .small
            bar.widthAnchor.constraint(equalToConstant: 90).isActive = true
            controls += [bar, button(String(localized: "Cancel"), #selector(cancelDownload(_:)), index)]
        } else if model.isInstalled {
            if VoiceSettings.modelID == model.id {
                let inUse = NSTextField(labelWithString: "✓ " + String(localized: "In use"))
                inUse.textColor = .systemGreen
                inUse.font = .app(ofSize: 13.5, weight: .medium)
                controls.append(inUse)
            } else {
                controls.append(button(String(localized: "Use"), #selector(useModel(_:)), index))
            }
            let delete = button(String(localized: "Delete"), #selector(deleteModel(_:)), index)
            delete.contentTintColor = Palette.secondaryText
            controls.append(delete)
        } else {
            controls.append(button(String(localized: "Download"), #selector(downloadModel(_:)), index))
        }

        let row = NSStackView(views: [texts, NSView()] + controls)
        row.spacing = 8
        return row
    }

    private func button(_ title: String, _ action: Selector, _ tag: Int) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.controlSize = .small
        button.bezelStyle = .push
        button.tag = tag
        return button
    }

    @objc private func downloadModel(_ sender: NSButton) {
        let model = VoiceModel.all[sender.tag]
        // Первая скачанная модель сразу становится активной.
        if !(VoiceModel.find(VoiceSettings.modelID)?.isInstalled ?? false) { VoiceSettings.modelID = model.id }
        VoiceModelStore.shared.download(model)
    }

    @objc private func cancelDownload(_ sender: NSButton) { VoiceModelStore.shared.cancel(VoiceModel.all[sender.tag]) }

    @objc private func useModel(_ sender: NSButton) {
        VoiceSettings.modelID = VoiceModel.all[sender.tag].id
        rebuildModels()
        onChange?()
    }

    @objc private func deleteModel(_ sender: NSButton) { VoiceModelStore.shared.delete(VoiceModel.all[sender.tag]) }

    // MARK: - Остальное

    @objc private func enabledChanged() {
        VoiceSettings.isEnabled = enabledCheckbox.state == .on
        onChange?()
    }

    @objc private func languageChanged() {
        VoiceSettings.language = languages[max(0, languagePopup.indexOfSelectedItem)].0
    }

    func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? NSTextView else { return }
        if view === vocabularyView { VoiceSettings.vocabulary = view.string }
        if view === replacementsView { VoiceSettings.replacements = view.string }
    }

    private func textArea(_ textView: NSTextView, text: String, height: CGFloat) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        textView.isRichText = false
        textView.textColor = Palette.text
        textView.backgroundColor = Palette.composer
        textView.font = .app(ofSize: 13.5)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.textContainerInset = NSSize(width: 4, height: 4)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.minSize = NSSize(width: 0, height: height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.frame = NSRect(x: 0, y: 0, width: 400, height: height)
        textView.string = text
        textView.delegate = self
        scroll.documentView = textView
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
        return scroll
    }

    private func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .app(ofSize: 14, weight: .semibold)
        return label
    }

    private func note(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .app(ofSize: 12.5)
        label.textColor = Palette.secondaryText
        return label
    }
}
