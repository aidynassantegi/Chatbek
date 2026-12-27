import AppKit

/// Вкладка «Модели»: ключи и адреса провайдеров, у каждого статус подключения.
final class ProvidersSettingsView: NSView, NSTextFieldDelegate {
    var onKeyChange: ((ProviderKind, String) -> Void)?
    var onCustomURLChange: ((String) -> Void)?
    var onRefresh: ((ProviderKind) -> Void)?

    private var statusLabels: [ProviderKind: NSTextField] = [:]
    private var keyFields: [NSTextField: ProviderKind] = [:]
    private let customURLField = NSTextField()

    init(store: ProviderStore) {
        super.init(frame: NSRect(x: 0, y: 0, width: SettingsPane.pageWidth, height: 10))

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 18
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

        for kind in ProviderKind.allCases {
            let block = makeBlock(kind, store: store)
            stack.addArrangedSubview(block)
            block.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true
        }
        let note = NSTextField(wrappingLabelWithString:
            String(localized: "Keys are stored in the macOS Keychain. Requests go directly to the provider and are billed at its rates."))
        note.font = .app(ofSize: 12.5)
        note.textColor = Palette.secondaryText
        stack.addArrangedSubview(note)
        note.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true

        update(store)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func makeBlock(_ kind: ProviderKind, store: ProviderStore) -> NSView {
        let title = NSTextField(labelWithString: kind.title)
        title.font = .app(ofSize: 14, weight: .semibold)
        let status = NSTextField(labelWithString: "")
        status.font = .app(ofSize: 12.5)
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabels[kind] = status
        let header = NSStackView(views: [title, NSView(), status])

        let subtitle = NSTextField(labelWithString: kind.subtitle)
        subtitle.font = .app(ofSize: 12.5)
        subtitle.textColor = Palette.secondaryText

        var controls: [NSView] = []
        switch kind {
        case .claudeCode:
            if !ClaudeRunner.isInstalled { controls.append(linkButton(String(localized: "How to install"), kind)) }
        case .ollama:
            let refresh = NSButton(title: String(localized: "Check"), target: self, action: #selector(refreshPressed(_:)))
            refresh.tag = ProviderKind.allCases.firstIndex(of: kind)!
            refresh.controlSize = .small
            controls += [refresh, linkButton(String(localized: "Download Ollama"), kind)]
        case .custom:
            customURLField.placeholderString = String(localized: "Address, e.g. http://localhost:1234/v1")
            customURLField.stringValue = store.customBaseURL ?? ""
            customURLField.delegate = self
            let key = keyField(kind, store: store, placeholder: String(localized: "Key, if needed"))
            key.widthAnchor.constraint(equalToConstant: 130).isActive = true
            customURLField.setContentHuggingPriority(.defaultLow, for: .horizontal)
            controls += [customURLField, key]
        default:
            controls += [keyField(kind, store: store, placeholder: String(localized: "API key")), linkButton(String(localized: "Get a key"), kind)]
        }

        var rows: [NSView] = [header, subtitle]
        if !controls.isEmpty {
            let row = NSStackView(views: controls)
            row.spacing = 8
            rows.append(row)
        }
        let block = NSStackView(views: rows)
        block.orientation = .vertical
        block.alignment = .leading
        block.spacing = 4
        block.setCustomSpacing(8, after: subtitle)
        for row in rows where row !== subtitle {
            row.widthAnchor.constraint(equalTo: block.widthAnchor).isActive = true
        }
        return block
    }

    private func keyField(_ kind: ProviderKind, store: ProviderStore, placeholder: String) -> NSTextField {
        let field = NSSecureTextField()
        field.placeholderString = placeholder
        field.stringValue = store.apiKey(kind) ?? ""
        field.delegate = self
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        keyFields[field] = kind
        return field
    }

    private func linkButton(_ title: String, _ kind: ProviderKind) -> NSButton {
        let button = NSButton(title: title, target: self, action: #selector(openHelp(_:)))
        button.isBordered = false
        button.contentTintColor = .linkColor
        button.font = .app(ofSize: 13.5)
        button.tag = ProviderKind.allCases.firstIndex(of: kind)!
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    @objc private func openHelp(_ sender: NSButton) {
        if let url = ProviderKind.allCases[sender.tag].helpURL { NSWorkspace.shared.open(url) }
    }

    @objc private func refreshPressed(_ sender: NSButton) {
        onRefresh?(ProviderKind.allCases[sender.tag])
    }

    /// Ключ сохраняем, когда поле теряет фокус или нажат Enter.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === customURLField {
            onCustomURLChange?(field.stringValue)
        } else if let kind = keyFields[field] {
            onKeyChange?(kind, field.stringValue)
        }
    }

    func update(_ store: ProviderStore) {
        for kind in ProviderKind.allCases {
            guard let label = statusLabels[kind] else { continue }
            let count = store.models[kind]?.count ?? 0
            let (text, color): (String, NSColor)
            if let error = store.errors[kind] {
                (text, color) = ("✕ \(error)", .systemRed)
            } else if count > 0 {
                // Склонение по языку интерфейса, а не по региону: «5 моделей», а не «5 модели».
                let language = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
                let models = String(localized: "\(count) models", locale: language)
                (text, color) = (kind == .claudeCode ? "✓ " + String(localized: "installed") : "✓ \(models)", .systemGreen)
            } else {
                switch kind {
                case .claudeCode: (text, color) = (String(localized: "not installed"), Palette.secondaryText)
                case .ollama: (text, color) = (String(localized: "not running"), Palette.secondaryText)
                case .custom: (text, color) = (String(localized: "not set up"), Palette.secondaryText)
                default: (text, color) = (store.apiKey(kind) == nil ? String(localized: "no key") : String(localized: "checking…"), Palette.secondaryText)
                }
            }
            label.stringValue = text
            label.textColor = color
            label.toolTip = text
        }
    }

}
