import AppKit

/// Список чатов: поиск, чаты с датой, удаление по корзине при наведении.
/// Показывается во всплывающем окне по кнопке и в боковой панели полноэкранного режима.
final class ChatListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate,
    NSSearchFieldDelegate {
    var onOpen: ((URL) -> Void)?
    /// Возвращает true, если чат удалён.
    var onDelete: ((URL) -> Bool)?
    var onSettings: (() -> Void)?
    /// Во всплывающем окне сразу ставим курсор в поиск, в боковой панели — нет, чтобы не отбирать фокус у поля ввода.
    var focusSearchOnAppear = true

    private var chats: [ChatStore.Info]
    private var filtered: [ChatStore.Info] = []
    private var current: URL?
    private let searchField = NSSearchField()
    private let tableView = ChatTableView()
    private let emptyLabel = NSTextField(labelWithString: "")

    init(chats: [ChatStore.Info], current: URL?) {
        self.chats = chats
        self.current = current
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 400))

        searchField.placeholderString = String(localized: "Search chats")
        searchField.delegate = self
        searchField.focusRingType = .none

        let column = NSTableColumn(identifier: .init("chat"))
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .inset
        tableView.rowHeight = 44
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)
        tableView.onOpen = { [weak self] in self?.openSelected() }
        tableView.onDelete = { [weak self] in
            guard let self, self.tableView.selectedRow >= 0 else { return }
            self.delete(self.filtered[self.tableView.selectedRow])
        }

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center

        let separator = NSBox()
        separator.boxType = .separator
        let settings = NSButton(title: String(localized: "Settings"), image: NSImage(systemSymbolName: "gearshape",
                                                                   accessibilityDescription: nil)!,
                                target: self, action: #selector(openSettings))
        settings.isBordered = false
        settings.imagePosition = .imageLeading
        settings.contentTintColor = .secondaryLabelColor
        settings.font = .systemFont(ofSize: 12)
        let hint = NSTextField(labelWithString: String(localized: "⌘⌫ to delete"))
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor

        for view in [searchField, scroll, emptyLabel, separator, settings, hint] as [NSView] {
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

            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),

            separator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: settings.topAnchor, constant: -8),

            settings.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            settings.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -9),
            hint.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            hint.centerYAnchor.constraint(equalTo: settings.centerYAnchor),
        ])
        view = root
        applyFilter()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if focusSearchOnAppear { view.window?.makeFirstResponder(searchField) }
    }

    /// Обновить список, не теряя текст поиска (для боковой панели).
    func reload(chats: [ChatStore.Info], current: URL?) {
        self.chats = chats
        self.current = current
        if isViewLoaded { applyFilter() }
    }

    // MARK: - Данные

    private func applyFilter() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        filtered = query.isEmpty ? chats : chats.filter { $0.title.localizedCaseInsensitiveContains(query) }
        tableView.reloadData()
        if let index = filtered.firstIndex(where: { $0.url == current }) ?? (filtered.isEmpty ? nil : 0) {
            tableView.selectRowIndexes([index], byExtendingSelection: false)
            tableView.scrollRowToVisible(index)
        }
        emptyLabel.stringValue = chats.isEmpty ? String(localized: "No chats yet") : String(localized: "Nothing found")
        emptyLabel.isHidden = !filtered.isEmpty
    }

    func numberOfRows(in tableView: NSTableView) -> Int { filtered.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let info = filtered[row]
        let cell = ChatCell()
        cell.configure(title: info.title, date: Self.format(info.lastActivity), isCurrent: info.url == current)
        cell.onDelete = { [weak self] in self?.delete(info) }
        return cell
    }

    func controlTextDidChange(_ notification: Notification) { applyFilter() }

    /// Стрелки и Enter прямо из поля поиска.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1); return true
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1); return true
        case #selector(NSResponder.insertNewline(_:)): openSelected(); return true
        default: return false
        }
    }

    private func moveSelection(by delta: Int) {
        guard !filtered.isEmpty else { return }
        let row = min(max(tableView.selectedRow + delta, 0), filtered.count - 1)
        tableView.selectRowIndexes([row], byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    @objc private func rowClicked() {
        guard tableView.clickedRow >= 0 else { return }
        onOpen?(filtered[tableView.clickedRow].url)
    }

    private func openSelected() {
        guard tableView.selectedRow >= 0 else { return }
        onOpen?(filtered[tableView.selectedRow].url)
    }

    @objc private func openSettings() { onSettings?() }

    private func delete(_ info: ChatStore.Info) {
        guard onDelete?(info.url) == true, let index = filtered.firstIndex(where: { $0.url == info.url }) else { return }
        chats.removeAll { $0.url == info.url }
        filtered.remove(at: index)
        tableView.removeRows(at: [index], withAnimation: .effectFade)
        if !filtered.isEmpty {
            tableView.selectRowIndexes([min(index, filtered.count - 1)], byExtendingSelection: false)
        }
        emptyLabel.stringValue = chats.isEmpty ? String(localized: "No chats yet") : String(localized: "Nothing found")
        emptyLabel.isHidden = !filtered.isEmpty
    }

    /// Время сегодня, «вчера», день недели на этой неделе, иначе дата. Формат — по языку системы.
    private static func format(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        if calendar.isDateInToday(date) {
            formatter.timeStyle = .short
        } else if calendar.isDateInYesterday(date) {
            return String(localized: "yesterday")
        } else if let days = calendar.dateComponents([.day], from: date, to: Date()).day, days < 7 {
            formatter.setLocalizedDateFormatFromTemplate("EEE")
        } else if calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
            formatter.setLocalizedDateFormatFromTemplate("dMMM")
        } else {
            formatter.setLocalizedDateFormatFromTemplate("dMMMyyyy")
        }
        return formatter.string(from: date)
    }
}

/// Таблица, которая понимает Enter (открыть) и ⌘⌫ (удалить).
private final class ChatTableView: NSTableView {
    var onOpen: (() -> Void)?
    var onDelete: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 36 || event.keyCode == 76 { // Return, Enter
            onOpen?()
        } else if event.keyCode == 51 && flags.contains(.command) { // ⌘⌫
            onDelete?()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// Строка списка: название, дата, корзина при наведении.
private final class ChatCell: NSTableCellView {
    var onDelete: (() -> Void)?
    private let titleLabel = NSTextField(labelWithString: "")
    private let dateLabel = NSTextField(labelWithString: "")
    private let currentDot = NSView()
    private let deleteButton = HoverButton(symbol: "trash", toolTip: String(localized: "Delete chat"), pointSize: 12)

    init() {
        super.init(frame: .zero)
        titleLabel.font = .systemFont(ofSize: 13)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        dateLabel.font = .systemFont(ofSize: 11)
        dateLabel.textColor = .secondaryLabelColor
        dateLabel.setContentHuggingPriority(.required, for: .horizontal)
        currentDot.wantsLayer = true
        currentDot.layer?.cornerRadius = 3
        deleteButton.onClick = { [weak self] in self?.onDelete?() }
        deleteButton.isHidden = true

        for view in [currentDot, titleLabel, dateLabel, deleteButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            currentDot.widthAnchor.constraint(equalToConstant: 6),
            currentDot.heightAnchor.constraint(equalToConstant: 6),
            currentDot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            currentDot.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: dateLabel.leadingAnchor, constant: -8),
            dateLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            dateLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            deleteButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            deleteButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(title: String, date: String, isCurrent: Bool) {
        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 13, weight: isCurrent ? .semibold : .regular)
        dateLabel.stringValue = date
        currentDot.isHidden = !isCurrent
        currentDot.layer?.backgroundColor = Palette.accent.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    private func setHover(_ hover: Bool) {
        deleteButton.isHidden = !hover
        dateLabel.isHidden = hover
    }
}
