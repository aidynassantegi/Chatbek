import AppKit

/// Содержимое главного окна: боковая панель со списком чатов слева и чат справа.
final class MainView: NSView {
    static let sidebarWidth: CGFloat = 260

    let chatView: ChatView
    let sidebar = SidebarView()

    init(frame: NSRect, chatView: ChatView) {
        self.chatView = chatView
        super.init(frame: frame)
        for view in [sidebar, chatView] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: leadingAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: Self.sidebarWidth),
            chatView.topAnchor.constraint(equalTo: topAnchor),
            chatView.bottomAnchor.constraint(equalTo: bottomAnchor),
            chatView.trailingAnchor.constraint(equalTo: trailingAnchor),
            chatView.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
        ])
        chatView.mode = .main
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Боковая панель: заголовок с кнопкой нового чата и список чатов под ним.
final class SidebarView: NSView {
    var onNewChat: (() -> Void)?

    private let newChatButton = HoverButton(symbol: "square.and.pencil", toolTip: String(localized: "New chat (⌘N)"))
    private var list: NSView?

    init() {
        super.init(frame: .zero)
        let title = NSTextField(labelWithString: "Chatbek")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        newChatButton.onClick = { [weak self] in self?.onNewChat?() }

        for view in [title, newChatButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            // Слева в шапке — кнопки окна macOS (закрыть, свернуть, развернуть).
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 84),
            title.centerYAnchor.constraint(equalTo: topAnchor, constant: ChatView.headerHeight / 2),
            newChatButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            newChatButton.centerYAnchor.constraint(equalTo: title.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Вид списка чатов (ChatListViewController) под заголовком.
    func setList(_ view: NSView) {
        list?.removeFromSuperview()
        list = view
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor, constant: ChatView.headerHeight - 4),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.sidebar.setFill()
        dirtyRect.intersection(bounds).fill()
        // Тонкая линия справа отделяет панель от чата.
        Palette.border.setFill()
        NSRect(x: bounds.maxX - 1, y: 0, width: 1, height: bounds.height).intersection(dirtyRect).fill()
    }
}
