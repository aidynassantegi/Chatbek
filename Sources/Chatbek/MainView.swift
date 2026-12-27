import AppKit

/// Содержимое главного окна: цветная подложка, слева на ней список чатов, справа — карточка с чатом.
final class MainView: NSView {
    static let sidebarWidth: CGFloat = 240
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
        chatView.mode = .main
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Боковая панель: «Новый чат» и список чатов под ним. Фон прозрачный, видна подложка окна.
final class SidebarView: NSView {
    var onNewChat: (() -> Void)?

    private let newChatRow = SidebarRow(symbol: "square.and.pencil", title: String(localized: "New chat"), shortcut: "⌘N")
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
    static let height: CGFloat = 30
    var onClick: (() -> Void)?

    init(symbol: String, title: String, shortcut: String = "") {
        super.init(color: .clear, radius: 8)
        let icon = Self.icon(symbol)
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        let keys = NSTextField(labelWithString: shortcut)
        keys.font = .systemFont(ofSize: 11)
        keys.textColor = .secondaryLabelColor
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

    static func icon(_ symbol: String) -> NSImageView {
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!)
        icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        icon.contentTintColor = .secondaryLabelColor
        return icon
    }

    override func accessibilityPerformPress() -> Bool { onClick?(); return true }

    override func mouseDown(with event: NSEvent) { color = Palette.rowSelected }
    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        color = inside ? Palette.hover : .clear
        if inside { onClick?() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { color = Palette.hover }
    override func mouseExited(with event: NSEvent) { color = .clear }
}

/// Поиск, который выглядит как строка боковой панели, пока в него не начали печатать.
final class SearchRow: BubbleView {
    let field = NSTextField()

    init(placeholder: String) {
        super.init(color: .clear, radius: 8)
        let icon = SidebarRow.icon("magnifyingglass")
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: 13)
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
