import AppKit

/// Список чатов: поиск, чаты по датам, время и корзина при наведении.
/// Показывается во всплывающем окне по кнопке и в боковой панели главного окна.
final class ChatListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate,
    NSTextFieldDelegate {
    var onOpen: ((URL) -> Void)?
    /// Возвращает true, если чат удалён.
    var onDelete: ((URL) -> Bool)?
    var onSettings: (() -> Void)?
    /// Во всплывающем окне сразу ставим курсор в поиск, в боковой панели — нет, чтобы не отбирать фокус у поля ввода.
    var focusSearchOnAppear = true

    /// Отступ строк от краёв панели.
    static let inset: CGFloat = 8

    private enum Row {
        case header(String)
        case chat(ChatStore.Info)

        var chat: ChatStore.Info? {
            if case .chat(let info) = self { return info }
            return nil
        }
    }

    private var chats: [ChatStore.Info]
    private var rows: [Row] = []
    private var current: URL?
    private let search = SearchRow(placeholder: String(localized: "Search chats"))
    private var searchField: NSTextField { search.field }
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

        searchField.delegate = self

        let column = NSTableColumn(identifier: .init("chat"))
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)
        tableView.onOpen = { [weak self] in self?.openSelected() }
        tableView.onDelete = { [weak self] in
            guard let self, let info = self.selectedChat else { return }
            self.delete(info)
        }

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center

        let settings = SidebarRow(symbol: "gearshape", title: String(localized: "Settings"), shortcut: "⌘,")
        settings.onClick = { [weak self] in self?.onSettings?() }

        for view in [search, scroll, emptyLabel, settings] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        let inset = Self.inset
        NSLayoutConstraint.activate([
            // Во всплывающем окне сверху нужен отступ, в боковой панели над поиском уже стоит «Новый чат».
            search.topAnchor.constraint(equalTo: root.topAnchor, constant: focusSearchOnAppear ? inset : 1),
            search.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            search.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),

            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: settings.topAnchor, constant: -4),

            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),

            settings.leadingAnchor.constraint(equalTo: search.leadingAnchor),
            settings.trailingAnchor.constraint(equalTo: search.trailingAnchor),
            settings.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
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
        let found = query.isEmpty ? chats : chats.filter { $0.title.localizedCaseInsensitiveContains(query) }
        rows = []
        var section = ""
        for info in found { // уже отсортированы: сверху самые свежие
            let title = Self.section(info.lastActivity)
            if title != section { rows.append(.header(title)) }
            section = title
            rows.append(.chat(info))
        }
        tableView.reloadData()
        // В новом чате боковая панель ничего не выделяет, а в поиске и всплывающем окне Enter открывает первый.
        let first = query.isEmpty && !focusSearchOnAppear ? nil : rows.firstIndex { $0.chat != nil }
        select(rows.firstIndex { $0.chat != nil && $0.chat?.url == current } ?? first)
        emptyLabel.stringValue = chats.isEmpty ? String(localized: "No chats yet") : String(localized: "Nothing found")
        emptyLabel.isHidden = !rows.isEmpty
    }

    private var selectedChat: ChatStore.Info? {
        rows.indices.contains(tableView.selectedRow) ? rows[tableView.selectedRow].chat : nil
    }

    private func select(_ row: Int?) {
        guard let row else { return tableView.deselectAll(nil) }
        tableView.selectRowIndexes([row], byExtendingSelection: false)
        // Первый чат показываем вместе с заголовком над ним.
        tableView.scrollRowToVisible(row == 1 ? 0 : row)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        rows[row].chat == nil ? 32 : SidebarRow.height
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].chat != nil }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        rows[row].chat == nil ? nil : ChatRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .header(let title):
            return SectionCell(title: title)
        case .chat(let info):
            let cell = ChatCell()
            cell.configure(title: info.title, date: Self.format(info.lastActivity))
            cell.onDelete = { [weak self] in self?.delete(info) }
            return cell
        }
    }

    func controlTextDidChange(_ notification: Notification) { applyFilter() }

    /// Стрелки и Enter прямо из поля поиска.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: 1); return true
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -1); return true
        case #selector(NSResponder.insertNewline(_:)): openSelected(); return true
        case #selector(NSResponder.cancelOperation(_:)) where !searchField.stringValue.isEmpty:
            searchField.stringValue = ""
            applyFilter()
            return true
        default: return false
        }
    }

    private func moveSelection(by delta: Int) {
        var row = tableView.selectedRow + delta
        while rows.indices.contains(row), rows[row].chat == nil { row += delta } // заголовки пропускаем
        if rows.indices.contains(row) { select(row) }
    }

    @objc private func rowClicked() {
        guard rows.indices.contains(tableView.clickedRow), let info = rows[tableView.clickedRow].chat else { return }
        onOpen?(info.url)
    }

    private func openSelected() {
        if let info = selectedChat { onOpen?(info.url) }
    }

    private func delete(_ info: ChatStore.Info) {
        // Боковую панель после удаления обновляет сам контроллер, всплывающее окно — мы.
        guard onDelete?(info.url) == true, chats.contains(where: { $0.url == info.url }) else { return }
        chats.removeAll { $0.url == info.url }
        applyFilter()
    }

    /// Заголовок группы: сегодня, вчера, последние 7 и 30 дней, раньше.
    private static func section(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return String(localized: "Today") }
        if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: Date()).day ?? 0
        if days < 0 { return String(localized: "Today") }
        if days <= 7 { return String(localized: "Previous 7 days") }
        return days <= 30 ? String(localized: "Previous 30 days") : String(localized: "Earlier")
    }

    /// Время сегодня и вчера, день недели на этой неделе, иначе дата. Формат — по языку системы.
    private static func format(_ date: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) {
            formatter.timeStyle = .short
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

/// Подложка строки: открытый чат — светлая плашка, при наведении — едва заметная.
private final class ChatRowView: NSTableRowView {
    private var hovering = false { didSet { needsDisplay = true } }

    // Выделение рисуем сами, поэтому текст в нём не должен белеть, как в системном.
    override var isEmphasized: Bool { get { false } set {} }

    override func drawBackground(in dirtyRect: NSRect) {
        if hovering && !isSelected { fill(Palette.hover) }
    }

    override func drawSelection(in dirtyRect: NSRect) { fill(Palette.rowSelected) }

    private func fill(_ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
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
        hovering = hover
        (numberOfColumns > 0 ? view(atColumn: 0) as? ChatCell : nil)?.setHover(hover)
    }
}

/// Заголовок группы чатов.
private final class SectionCell: NSTableCellView {
    init(title: String) {
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Строка списка: название, при наведении время и корзина.
private final class ChatCell: NSTableCellView {
    var onDelete: (() -> Void)?
    private let titleLabel = NSTextField(labelWithString: "")
    private let dateLabel = NSTextField(labelWithString: "")
    private let deleteButton = HoverButton(symbol: "trash", toolTip: String(localized: "Delete chat"), pointSize: 11)
    private var titleToEdge: NSLayoutConstraint!
    private var titleToDate: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        titleLabel.font = .systemFont(ofSize: 13)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        dateLabel.font = .systemFont(ofSize: 11)
        dateLabel.textColor = .secondaryLabelColor
        dateLabel.setContentHuggingPriority(.required, for: .horizontal)
        deleteButton.onClick = { [weak self] in self?.onDelete?() }

        for view in [titleLabel, dateLabel, deleteButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        titleToEdge = titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8)
        titleToDate = titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: dateLabel.leadingAnchor, constant: -8)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            dateLabel.trailingAnchor.constraint(equalTo: deleteButton.leadingAnchor, constant: -1),
            dateLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            deleteButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -1),
            deleteButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setHover(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(title: String, date: String) {
        titleLabel.stringValue = title
        dateLabel.stringValue = date
    }

    /// Без наведения названию достаётся вся ширина строки.
    func setHover(_ hover: Bool) {
        deleteButton.isHidden = !hover
        dateLabel.isHidden = !hover
        (hover ? titleToEdge : titleToDate)?.isActive = false
        (hover ? titleToDate : titleToEdge)?.isActive = true
    }
}
