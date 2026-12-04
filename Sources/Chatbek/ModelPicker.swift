import AppKit

/// Поповер выбора модели: поиск и модели, сгруппированные по провайдерам.
final class ModelPickerViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate,
    NSSearchFieldDelegate {
    var onSelect: ((ModelRef) -> Void)?
    var onSettings: (() -> Void)?

    private enum Row {
        case header(ProviderKind)
        case model(ModelRef, String)
    }

    private let sections: [(ProviderKind, [ModelInfo])]
    private let selected: ModelRef?
    private var rows: [Row] = []
    private let searchField = NSSearchField()
    private let tableView = PickerTableView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")

    init(sections: [(ProviderKind, [ModelInfo])], selected: ModelRef?) {
        self.sections = sections
        self.selected = selected
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 380))

        searchField.placeholderString = String(localized: "Search models")
        searchField.delegate = self
        searchField.focusRingType = .none

        tableView.addTableColumn(NSTableColumn(identifier: .init("model")))
        tableView.headerView = nil
        tableView.style = .inset
        tableView.floatsGroupRows = false
        tableView.backgroundColor = .clear
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)
        tableView.onEnter = { [weak self] in self?.chooseSelected() }

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center

        let separator = NSBox()
        separator.boxType = .separator
        let settings = NSButton(title: String(localized: "Connect models…"), image: NSImage(systemSymbolName: "gearshape",
                                                                            accessibilityDescription: nil)!,
                                target: self, action: #selector(openSettings))
        settings.isBordered = false
        settings.imagePosition = .imageLeading
        settings.contentTintColor = .secondaryLabelColor
        settings.font = .systemFont(ofSize: 12)

        for view in [searchField, scroll, emptyLabel, separator, settings] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            searchField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            searchField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: separator.topAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            separator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: settings.topAnchor, constant: -8),
            settings.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            settings.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -9),
        ])
        view = root
        applyFilter()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(searchField)
        if tableView.selectedRow >= 0 { tableView.scrollRowToVisible(tableView.selectedRow) }
    }

    private func applyFilter() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        rows = []
        for (kind, models) in sections {
            let matching = query.isEmpty ? models : models.filter {
                $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query)
            }
            guard !matching.isEmpty else { continue }
            rows.append(.header(kind))
            rows += matching.map { .model(ModelRef(provider: kind, id: $0.id), $0.name) }
        }
        tableView.reloadData()
        let index = rows.firstIndex { if case .model(let ref, _) = $0 { return ref == selected }; return false }
            ?? rows.firstIndex { if case .model = $0 { return true }; return false }
        if let index { tableView.selectRowIndexes([index], byExtendingSelection: false) }
        emptyLabel.stringValue = sections.isEmpty
            ? String(localized: "No models connected yet.\nAdd an API key or install Claude Code / Ollama.")
            : String(localized: "Nothing found")
        emptyLabel.isHidden = !rows.isEmpty
    }

    // MARK: - Таблица

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .header = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        !self.tableView(tableView, isGroupRow: row)
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .header = rows[row] { return 26 }
        return 30
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .header(let kind):
            let label = NSTextField(labelWithString: kind.title.uppercased())
            label.font = .systemFont(ofSize: 10.5, weight: .semibold)
            label.textColor = .secondaryLabelColor
            return wrap(label, inset: 6)
        case .model(let ref, let name):
            let label = NSTextField(labelWithString: name)
            label.font = .systemFont(ofSize: 13)
            label.lineBreakMode = .byTruncatingTail
            let check = NSImageView(image: NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)!)
            check.contentTintColor = Palette.accent
            check.isHidden = ref != selected
            let stack = NSStackView(views: [label, NSView(), check])
            stack.toolTip = ref.id
            return wrap(stack, inset: 10)
        }
    }

    private func wrap(_ content: NSView, inset: CGFloat) -> NSView {
        let cell = NSTableCellView()
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
            content.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func controlTextDidChange(_ notification: Notification) { applyFilter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1); return true
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1); return true
        case #selector(NSResponder.insertNewline(_:)): chooseSelected(); return true
        default: return false
        }
    }

    /// Стрелки перескакивают через заголовки провайдеров.
    private func moveSelection(by delta: Int) {
        var row = tableView.selectedRow
        repeat {
            row += delta
        } while rows.indices.contains(row) && tableView(tableView, isGroupRow: row)
        guard rows.indices.contains(row) else { return }
        tableView.selectRowIndexes([row], byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    @objc private func rowClicked() { choose(tableView.clickedRow) }
    private func chooseSelected() { choose(tableView.selectedRow) }

    private func choose(_ row: Int) {
        guard rows.indices.contains(row), case .model(let ref, _) = rows[row] else { return }
        onSelect?(ref)
    }

    @objc private func openSettings() { onSettings?() }
}

private final class PickerTableView: NSTableView {
    var onEnter: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { onEnter?() } else { super.keyDown(with: event) }
    }
}
