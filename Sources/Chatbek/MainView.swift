import AppKit

/// Содержимое главного окна: цветная подложка, слева на ней список чатов, справа — карточка с чатом.
final class MainView: NSView {
    static let sidebarWidth: CGFloat = 256
    private static let cardInset: CGFloat = 8

    let chatView: ChatView
    let sidebar = SidebarView()

    init(frame: NSRect, chatView: ChatView) {
        self.chatView = chatView
        super.init(frame: frame)
        LagunaBackdrop().pin(to: self)
        let card = BubbleView(color: Palette.background, radius: ChatView.cardRadius, shadow: true)
        for view in [sidebar, card] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        chatView.pin(to: card)
        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: leadingAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: Self.sidebarWidth),
            card.topAnchor.constraint(equalTo: topAnchor, constant: Self.cardInset),
            card.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.cardInset),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.cardInset),
            card.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
        ])
        self.card = card
        chatView.mode = .main
    }

    private var card: NSView!
    private(set) var settings: SettingsPane?

    /// Настройки вместо чатов и переписки; nil — вернуть чат.
    func showSettings(_ pane: SettingsPane?) {
        settings?.sidebar.removeFromSuperview()
        settings?.content.removeFromSuperview()
        settings = pane
        sidebar.isHidden = pane != nil
        chatView.isHidden = pane != nil
        guard let pane else { return }
        pane.content.pin(to: card)
        pane.sidebar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pane.sidebar)
        NSLayoutConstraint.activate([
            pane.sidebar.topAnchor.constraint(equalTo: sidebar.topAnchor),
            pane.sidebar.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
            pane.sidebar.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            pane.sidebar.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Настройки внутри главного окна: слева разделы вместо чатов, справа выбранный раздел.
final class SettingsPane: NSObject {
    let sidebar = NSView()
    let content = NSView()
    var onClose: (() -> Void)?

    private let pages: [(title: String, view: NSView)]
    private var rows: [SidebarRow] = []
    private let titleLabel = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let document = FlippedView()

    static let pageWidth: CGFloat = 620

    init(pages: [(icon: Icon, title: String, view: NSView)]) {
        self.pages = pages.map { ($0.title, $0.view) }
        super.init()

        let back = SidebarRow(icon: .back, title: String(localized: "Back to chats"), shortcut: "Esc")
        back.onClick = { [weak self] in self?.onClose?() }
        let stack = NSStackView(views: [back])
        stack.orientation = .vertical
        stack.spacing = 1
        for (index, page) in pages.enumerated() {
            let row = SidebarRow(icon: page.icon, title: page.title)
            row.onClick = { [weak self] in self?.select(index) }
            rows.append(row)
            stack.addArrangedSubview(row)
            page.view.useAppFont()
        }
        stack.setCustomSpacing(14, after: back)
        stack.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(stack)

        titleLabel.font = .app(ofSize: 22, weight: .semibold)
        titleLabel.textColor = Palette.text
        scroll.documentView = document
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.pin(to: content)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(titleLabel)

        let inset = ChatListViewController.inset
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: ChatView.headerHeight),
            stack.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -inset),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            titleLabel.topAnchor.constraint(equalTo: document.topAnchor, constant: 44),
        ])
        for row in stack.arrangedSubviews { row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    }

    func select(_ index: Int) {
        content.window?.makeFirstResponder(nil) // сохранить ключ из поля, в котором ещё курсор
        for (i, row) in rows.enumerated() { row.isSelected = i == index }
        titleLabel.stringValue = pages[index].title
        pages.forEach { $0.view.removeFromSuperview() }
        let page = pages[index].view
        page.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            page.centerXAnchor.constraint(equalTo: document.centerXAnchor),
            page.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -24),
            page.widthAnchor.constraint(lessThanOrEqualTo: document.widthAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: 22),
        ])
        scroll.contentView.scroll(to: .zero)
    }
}

/// Боковая панель: «Новый чат» и список чатов под ним. Фон прозрачный, видна подложка окна.
final class SidebarView: NSView {
    var onNewChat: (() -> Void)?

    private let newChatRow = SidebarRow(icon: .newChat, title: String(localized: "New chat"), shortcut: "⌘N")
    private var list: NSView?

    init() {
        super.init(frame: .zero)
        newChatRow.onClick = { [weak self] in self?.onNewChat?() }
        newChatRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(newChatRow)
        NSLayoutConstraint.activate([
            // Над строкой — кнопки окна macOS (закрыть, свернуть, развернуть).
            newChatRow.topAnchor.constraint(equalTo: topAnchor, constant: ChatView.headerHeight),
            newChatRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: ChatListViewController.inset),
            newChatRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -ChatListViewController.inset),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Вид списка чатов (ChatListViewController) под «Новым чатом».
    func setList(_ view: NSView) {
        list?.removeFromSuperview()
        list = view
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: newChatRow.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
}

/// Строка-кнопка боковой панели: иконка, название, сочетание клавиш справа.
final class SidebarRow: BubbleView {
    static let height: CGFloat = 33
    var onClick: (() -> Void)?
    /// Открытый раздел настроек.
    var isSelected = false { didSet { color = restColor } }
    private var restColor: NSColor { isSelected ? Palette.rowSelected : .clear }

    init(icon: Icon, title: String, shortcut: String = "") {
        super.init(color: .clear, radius: 8)
        let icon = Self.iconView(icon)
        let label = NSTextField(labelWithString: title)
        label.font = .app(ofSize: 14)
        let keys = NSTextField(labelWithString: shortcut)
        keys.font = .app(ofSize: 13)
        keys.textColor = Palette.secondaryText
        for view in [icon, label, keys] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            keys.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            keys.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func iconView(_ icon: Icon) -> NSImageView {
        let view = NSImageView(image: icon.image(size: 16))
        view.contentTintColor = Palette.secondaryText
        return view
    }

    override func accessibilityPerformPress() -> Bool { onClick?(); return true }

    override func mouseDown(with event: NSEvent) { color = Palette.rowSelected }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        color = inside && !isSelected ? Palette.hover : restColor
        if inside { onClick?() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { if !isSelected { color = Palette.hover } }
    override func mouseExited(with event: NSEvent) { color = restColor }
}

/// Поиск, который выглядит как строка боковой панели, пока в него не начали печатать.
final class SearchRow: BubbleView {
    let field = NSTextField()

    init(placeholder: String) {
        super.init(color: .clear, radius: 8)
        let icon = SidebarRow.iconView(.search)
        field.placeholderString = placeholder
        field.font = .app(ofSize: 14)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        for view in [icon, field] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: SidebarRow.height),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 5),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { color = Palette.hover }
    override func mouseExited(with event: NSEvent) { color = .clear }
}
