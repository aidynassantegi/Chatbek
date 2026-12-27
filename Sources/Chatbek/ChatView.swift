import AppKit

/// «Лагуна», приглушённая: серо-голубые тона без чистого чёрного и белого, чтобы глаза не уставали.
enum Palette {
    static let background = dynamic(light: rgb(0.973, 0.980, 0.984), dark: rgb(0.122, 0.141, 0.149))
    static let text = dynamic(light: rgb(0.173, 0.196, 0.212), dark: rgb(0.851, 0.871, 0.875))
    static let secondaryText = dynamic(light: rgb(0.376, 0.420, 0.447), dark: rgb(0.616, 0.655, 0.671))
    /// Подложка главного окна сверху вниз, полупрозрачная: под ней стекло macOS.
    static let backdrop = [
        dynamic(light: rgb(0.859, 0.910, 0.922, 0.92), dark: rgb(0.078, 0.106, 0.118, 0.94)),
        dynamic(light: rgb(0.878, 0.902, 0.925, 0.92), dark: rgb(0.078, 0.098, 0.114, 0.94)),
        dynamic(light: rgb(0.894, 0.894, 0.922, 0.92), dark: rgb(0.086, 0.090, 0.110, 0.94)),
    ]
    /// Мини-окно: почти непрозрачный фон поверх стекла.
    static let miniBackground = dynamic(light: rgb(0.973, 0.980, 0.984, 0.92), dark: rgb(0.122, 0.141, 0.149, 0.94))
    static let placeholder = dynamic(light: rgb(0.478, 0.518, 0.545), dark: rgb(0.506, 0.545, 0.561))
    static let rowSelected = dynamic(light: NSColor(white: 1, alpha: 0.7), dark: NSColor(white: 1, alpha: 0.09))
    static let bubble = dynamic(light: rgb(0.882, 0.929, 0.941), dark: rgb(0.169, 0.227, 0.247))
    static let quote = dynamic(light: rgb(0.933, 0.957, 0.965), dark: rgb(0.149, 0.180, 0.192))
    static let composer = dynamic(light: rgb(0.996, 0.998, 1), dark: rgb(0.153, 0.176, 0.188))
    static let border = dynamic(light: NSColor(white: 0, alpha: 0.09), dark: NSColor(white: 1, alpha: 0.08))
    static let codeBlock = dynamic(light: rgb(0.937, 0.949, 0.957), dark: rgb(0.098, 0.114, 0.122))
    static let inlineCode = dynamic(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 1, alpha: 0.08))
    static let hover = dynamic(light: NSColor(white: 0, alpha: 0.04), dark: NSColor(white: 1, alpha: 0.05))
    static let accent = dynamic(light: rgb(0.196, 0.471, 0.553), dark: rgb(0.522, 0.718, 0.773))
    /// Тонкая рамка вокруг поля ввода в фокусе.
    static let focusRing = dynamic(light: rgb(0.196, 0.471, 0.553, 0.14), dark: rgb(0.522, 0.718, 0.773, 0.14))
    static let send = dynamic(light: rgb(0.247, 0.510, 0.588), dark: rgb(0.267, 0.490, 0.557))
    static let sendDisabled = dynamic(light: rgb(0.859, 0.878, 0.890), dark: NSColor(white: 1, alpha: 0.10))

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}

/// Шапка, лента сообщений и поле ввода: вопросы справа в «пузырях», ответы модели слева обычным текстом.
final class ChatView: NSView {
    static let headerHeight: CGFloat = 44
    /// В широком окне переписка идёт колонкой этой ширины по центру.
    static let contentMaxWidth: CGFloat = 760
    /// Скругление карточки чата в главном окне.
    static let cardRadius: CGFloat = 12

    /// Возвращает true, если сообщение принято и поле ввода можно очистить.
    var onSubmit: ((String) -> Bool)?
    var onEscape: (() -> Void)?
    var onStop: (() -> Void)?
    var onNewChat: (() -> Void)?
    var onChatList: ((NSView) -> Void)?
    var onModelPicker: ((NSView) -> Void)?
    var onMic: (() -> Void)?

    /// Голосовой ввод включён и модель скачана — показываем кнопку микрофона.
    var voiceAvailable: Bool {
        get { composer.voiceAvailable }
        set { composer.voiceAvailable = newValue }
    }

    var voiceState: Composer.VoiceState {
        get { composer.voiceState }
        set { composer.voiceState = newValue }
    }

    func insertTranscript(_ text: String) { composer.insertTranscript(text) }
    /// Кнопка справа в шапке: из мини-окна — в главное, из главного — в мини-окно.
    var onSwitchWindow: (() -> Void)?

    enum Mode { case mini, main }

    /// Мини-окно: список чатов и «новый чат» в шапке, а пустой чат — это одно поле ввода.
    /// Главное окно: они в боковой панели, в пустом чате поле ввода по центру.
    var mode = Mode.mini {
        didSet {
            switchButton.icon = mode == .main ? .miniWindow : .expand
            switchButton.toolTip = mode == .main ? String(localized: "Open in mini window")
                                                 : String(localized: "Open in main window (⌃⌘F)")
            composer.isFlat = mode == .mini
            let margin: CGFloat = mode == .main ? 28 : 0
            composerWidths.forEach { $0.constant = -margin }
            composerMaxWidth.isActive = mode == .main
            composerBottom.constant = mode == .main ? -16 : 0
            arrange()
        }
    }

    /// В чате ещё нет сообщений.
    private(set) var isEmpty = true
    /// Мини-окну: сколько места по высоте нужно содержимому. compact — видно только поле ввода.
    var onHeightChange: ((_ height: CGFloat, _ compact: Bool) -> Void)?

    /// Ответ сейчас печатается в этом окне.
    var isStreaming: Bool { streaming != nil }

    var modelTitle: String {
        get { composer.modelButton.text }
        set { composer.modelButton.text = newValue }
    }

    var title: String {
        get { titleLabel.stringValue }
        set { titleLabel.stringValue = newValue }
    }

    private let titleLabel = NSTextField(labelWithString: "")
    private let hiddenIcon = NSImageView(image: Icon.hidden.image(size: 15, lineWidth: 2))

    /// Значок перед названием: окно скрыто от показа и записи экрана, собеседники его не видят.
    var isHiddenFromCapture = false {
        didSet { arrange() }
    }
    private let listButton = HoverButton(icon: .list, toolTip: String(localized: "Chats"))
    private let newChatButton = HoverButton(icon: .newChat, toolTip: String(localized: "New chat (⌘N)"))
    private let switchButton = HoverButton(icon: .expand,
                                           toolTip: String(localized: "Open in main window (⌃⌘F)"))
    private let scrollView = NSScrollView()
    private let stack = NSStackView()
    private let composer = Composer()
    private var composerWidths: [NSLayoutConstraint] = []
    private var composerMaxWidth: NSLayoutConstraint!
    private var composerBottom: NSLayoutConstraint!
    private var composerCenter: NSLayoutConstraint!
    private var heightReportPending = false
    private var userLabels: [NSTextField] = []
    private var streaming: AssistantMessageView?
    private var lastAssistant: AssistantMessageView?

    override init(frame: NSRect) {
        super.init(frame: frame)

        titleLabel.font = .app(ofSize: 15, weight: .semibold)
        titleLabel.textColor = Palette.text
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hiddenIcon.contentTintColor = Palette.accent
        hiddenIcon.toolTip = String(localized: "Hidden from screen sharing and recording")
        hiddenIcon.setContentHuggingPriority(.required, for: .horizontal)
        hiddenIcon.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Значок и название в одной строке: скрытый значок не занимает места.
        let titleRow = NSStackView(views: [hiddenIcon, titleLabel])
        titleRow.spacing = 6
        titleRow.translatesAutoresizingMaskIntoConstraints = false
        listButton.onClick = { [weak self] in
            guard let self else { return }
            self.onChatList?(self.listButton)
        }
        newChatButton.onClick = { [weak self] in self?.onNewChat?() }
        switchButton.onClick = { [weak self] in self?.onSwitchWindow?() }

        let document = FlippedView()
        scrollView.documentView = document
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 0, bottom: 20, right: 0)

        composer.onSend = { [weak self] text in self?.onSubmit?(text) ?? false }
        composer.onStop = { [weak self] in self?.onStop?() }
        composer.onEscape = { [weak self] in self?.onEscape?() }
        composer.onMic = { [weak self] in self?.onMic?() }
        composer.modelButton.onClick = { [weak self] in
            guard let self else { return }
            self.onModelPicker?(self.composer.modelButton)
        }
        composer.chatsButton.onClick = { [weak self] in
            guard let self else { return }
            self.onChatList?(self.composer.chatsButton)
        }
        composer.onHeightChange = { [weak self] in self?.reportHeightSoon() }
        stack.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(reportHeightSoon),
                                               name: NSView.frameDidChangeNotification, object: stack)

        for view in [titleLabel, listButton, newChatButton, switchButton, scrollView, document, stack, composer]
            as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        document.addSubview(stack)
        for view in [titleRow, listButton, newChatButton, switchButton, scrollView, composer] as [NSView] {
            addSubview(view)
        }

        let clip = scrollView.contentView
        let headerCenter = topAnchor
        // Когда мини-окно сжато до поля ввода, ленте места нет: этот отступ уступает. Приоритет ниже 500 (windowSizeStayPut),
        // иначе он не сжимается сам, а распирает окно.
        let scrollTop = scrollView.topAnchor.constraint(equalTo: topAnchor, constant: Self.headerHeight)
        scrollTop.priority = .init(490)
        composerWidths = [composer.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -28),
                          fill(composer.widthAnchor.constraint(equalTo: widthAnchor, constant: -28))]
        composerMaxWidth = composer.widthAnchor.constraint(lessThanOrEqualToConstant: Self.contentMaxWidth + 12)
        composerBottom = composer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16)
        composerCenter = composer.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 6)
        NSLayoutConstraint.activate(composerWidths)
        NSLayoutConstraint.activate([
            titleRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            titleRow.centerYAnchor.constraint(equalTo: headerCenter, constant: Self.headerHeight / 2),
            titleRow.trailingAnchor.constraint(lessThanOrEqualTo: listButton.leadingAnchor, constant: -8),

            switchButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            switchButton.centerYAnchor.constraint(equalTo: headerCenter, constant: Self.headerHeight / 2),
            newChatButton.trailingAnchor.constraint(equalTo: switchButton.leadingAnchor, constant: -2),
            newChatButton.centerYAnchor.constraint(equalTo: headerCenter, constant: Self.headerHeight / 2),
            listButton.trailingAnchor.constraint(equalTo: newChatButton.leadingAnchor, constant: -2),
            listButton.centerYAnchor.constraint(equalTo: headerCenter, constant: Self.headerHeight / 2),

            scrollTop,
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: composer.topAnchor, constant: -8),

            document.topAnchor.constraint(equalTo: clip.topAnchor),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            document.widthAnchor.constraint(equalTo: clip.widthAnchor),

            stack.topAnchor.constraint(equalTo: document.topAnchor),
            // Колонка по центру: на всю ширину с отступами, но не шире contentMaxWidth.
            stack.centerXAnchor.constraint(equalTo: document.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: Self.contentMaxWidth),
            stack.widthAnchor.constraint(lessThanOrEqualTo: document.widthAnchor, constant: -40),
            fill(stack.widthAnchor.constraint(equalTo: document.widthAnchor, constant: -40)),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),

            composer.centerXAnchor.constraint(equalTo: centerXAnchor),
            composerMaxWidth,
        ])
        arrange()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// «Растянуть на всю ширину, если позволяет максимум» — ниже по приоритету, чем ограничения сверху.
    private func fill(_ constraint: NSLayoutConstraint) -> NSLayoutConstraint {
        constraint.priority = .defaultHigh
        return constraint
    }

    // MARK: - Пустой чат

    /// Расставляет поле ввода и показывает то, что нужно пустому чату или переписке в этом режиме.
    private func arrange() {
        let compact = isEmpty && mode == .mini
        let welcome = isEmpty && mode == .main
        titleLabel.isHidden = isEmpty
        hiddenIcon.isHidden = !isHiddenFromCapture || compact
        composer.isCompact = compact
        composer.showsHiddenIcon = compact && isHiddenFromCapture
        scrollView.isHidden = isEmpty
        listButton.isHidden = mode == .main || compact
        newChatButton.isHidden = mode == .main || compact
        switchButton.isHidden = compact
        (welcome ? composerBottom : composerCenter).isActive = false
        (welcome ? composerCenter : composerBottom).isActive = true
        reportHeightSoon()
    }

    private func setEmpty(_ empty: Bool, animated: Bool = false) {
        guard empty != isEmpty else { return }
        let oldY = composer.frame.minY
        isEmpty = empty
        arrange()
        // После первого вопроса поле ввода съезжает из центра вниз.
        if animated, mode == .main {
            layoutSubtreeIfNeeded()
            Motion.slide(composer, fromOffset: oldY - composer.frame.minY)
        }
    }

    /// Высота меняется посреди раскладки, а окно оттуда двигать нельзя: сообщаем в следующем цикле, один раз.
    @objc private func reportHeightSoon() {
        guard onHeightChange != nil, !heightReportPending else { return }
        heightReportPending = true
        DispatchQueue.main.async { [weak self] in self?.reportHeight() }
    }

    func reportHeight() {
        heightReportPending = false
        guard let onHeightChange else { return }
        layoutSubtreeIfNeeded()
        let compact = isEmpty && mode == .mini
        let height = compact ? composer.preferredHeight
                             : Self.headerHeight + stack.frame.height + 8 + composer.preferredHeight
        onHeightChange(ceil(height), compact)
    }

    /// Ширину переноса для «пузырей» задаём сами: у NSTextField в стеке автоматический расчёт ненадёжен.
    override func layout() {
        super.layout()
        let width = floor((stack.frame.width - stack.edgeInsets.left - stack.edgeInsets.right) * 0.8 - 28)
        guard width > 0 else { return }
        var changed = false
        for label in userLabels where label.preferredMaxLayoutWidth != width {
            label.preferredMaxLayoutWidth = width
            changed = true
        }
        if changed { super.layout() }
    }

    var inputView: NSView { composer.textView }

    // MARK: - Сообщения

    func clear() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        userLabels.removeAll()
        streaming = nil
        lastAssistant = nil
        setEmpty(true)
    }

    /// animated — вопрос только что задан, а не загружен из истории.
    func showUser(_ text: String, animated: Bool = false) {
        setEmpty(false, animated: animated)
        let label = WrappingLabel.make(autoWidth: false)
        label.attributedStringValue = NSAttributedString(string: text, attributes: Markdown.bodyAttributes)
        userLabels.append(label)

        let bubble = BubbleView(color: Palette.bubble, radius: 17)
        bubble.addSubview(label)
        let row = NSView()
        row.addSubview(bubble)
        bubble.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 9),
            label.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -9),
            label.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -14),
            bubble.topAnchor.constraint(equalTo: row.topAnchor),
            bubble.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            bubble.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            bubble.leadingAnchor.constraint(greaterThanOrEqualTo: row.leadingAnchor, constant: 40),
        ])
        addRow(row)
        scrollToBottom()
        if animated { Motion.appear(row) }
    }

    /// Ответ из истории целиком.
    func showAssistant(_ text: String) {
        let message = AssistantMessageView()
        message.update(text)
        message.finish()
        addRow(message)
        markLast(message)
    }

    /// Начало ответа: пока текста нет, стоит «Думаю…».
    func beginAssistant(partial: String = "") {
        let message = AssistantMessageView()
        message.update(partial)
        streaming = message
        addRow(message)
        scrollToBottom()
    }

    func streamAssistant(_ chunk: String) {
        guard let streaming else { return }
        let atBottom = isNearBottom
        streaming.update(streaming.markdown + chunk)
        if atBottom { scrollToBottom() }
    }

    func endAssistant() {
        guard let streaming else { return }
        if streaming.markdown.isEmpty {
            streaming.removeFromSuperview()
        } else {
            streaming.finish()
            markLast(streaming)
        }
        self.streaming = nil
    }

    func showSystem(_ text: String) { showNote(text, color: Palette.secondaryText) }
    func showError(_ text: String) { showNote(text, color: .systemRed) }

    func setBusy(_ busy: Bool) { composer.busy = busy }

    /// Черновик в поле ввода.
    var hasDraft: Bool { !composer.textView.string.isEmpty }

    /// У последнего ответа кнопка «Копировать» видна всегда, у остальных — при наведении.
    private func markLast(_ message: AssistantMessageView) {
        lastAssistant?.isLast = false
        message.isLast = true
        lastAssistant = message
    }

    private func showNote(_ text: String, color: NSColor) {
        let label = WrappingLabel.make()
        label.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: NSFont.app(ofSize: 13.5),
            .foregroundColor: color,
        ])
        addRow(label)
        scrollToBottom()
    }

    private func addRow(_ row: NSView) {
        setEmpty(false)
        row.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(
            equalTo: stack.widthAnchor,
            constant: -(stack.edgeInsets.left + stack.edgeInsets.right)).isActive = true
        needsLayout = true
    }

    private var isNearBottom: Bool {
        let clip = scrollView.contentView
        return clip.bounds.maxY >= (scrollView.documentView?.frame.height ?? 0) - 60
    }

    private func scrollToBottom() {
        layoutSubtreeIfNeeded()
        guard let document = scrollView.documentView else { return }
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: max(0, document.frame.height - clip.bounds.height)))
        scrollView.reflectScrolledClipView(clip)
    }
}

// MARK: - Ответ Claude

/// Ответ: абзацы текста и блоки кода, под ними кнопка «Копировать».
final class AssistantMessageView: NSView {
    private(set) var markdown = ""
    var isLast = false { didSet { updateActions() } }

    private let content = BlockStackView()
    private let pulse = NSTextField(labelWithString: String(localized: "Thinking…"))
    private let copyButton = HoverButton(icon: .copy, toolTip: String(localized: "Copy"), pointSize: 12.5)
    private var finished = false
    private var hovering = false

    init() {
        super.init(frame: .zero)
        copyButton.onClick = { [weak self] in self?.copy() }
        pulse.font = Markdown.bodyFont
        pulse.textColor = Palette.secondaryText

        for view in [content, pulse, copyButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            pulse.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            pulse.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            copyButton.topAnchor.constraint(equalTo: content.bottomAnchor, constant: 2),
            copyButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -6),
            copyButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 22),
        ])
        updateActions()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(_ markdown: String) {
        self.markdown = markdown
        pulse.isHidden = !markdown.isEmpty

        content.update(Markdown.blocks(markdown))
    }

    func finish() {
        finished = true
        updateActions()
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        copyButton.flashCheckmark()
    }

    private func updateActions() {
        copyButton.isHidden = !finished
        copyButton.alphaValue = isLast || hovering ? 1 : 0
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; updateActions() }
    override func mouseExited(with event: NSEvent) { hovering = false; updateActions() }
}

/// Блок кода: скруглённая подложка, сверху язык и «Копировать».
final class CodeBlockView: BubbleView {
    private let languageLabel = NSTextField(labelWithString: "")
    private let copyButton = NSButton(title: " " + String(localized: "Copy"), target: nil, action: nil)
    private let codeLabel = WrappingLabel.make()
    private var code = ""
    private var language = ""

    var text: String { code }

    init() {
        super.init(color: Palette.codeBlock, radius: 10)
        languageLabel.font = .app(ofSize: 12.5, weight: .medium)
        languageLabel.textColor = Palette.secondaryText

        copyButton.isBordered = false
        copyButton.font = .app(ofSize: 13)
        copyButton.contentTintColor = Palette.secondaryText
        copyButton.image = Icon.copy.image(size: 13)
        copyButton.imagePosition = .imageLeading
        copyButton.imageHugsTitle = true
        copyButton.target = self
        copyButton.action = #selector(copyCode)

        for view in [languageLabel, copyButton, codeLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            languageLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            languageLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            copyButton.centerYAnchor.constraint(equalTo: languageLabel.centerYAnchor),
            copyButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            codeLabel.topAnchor.constraint(equalTo: languageLabel.bottomAnchor, constant: 8),
            codeLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            codeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            codeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(language: String, code: String) {
        guard code != self.code || language != self.language else { return }
        self.code = code
        self.language = language
        languageLabel.stringValue = language.isEmpty ? String(localized: "code") : language
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        codeLabel.attributedStringValue = SyntaxHighlighter.highlight(code, language: language,
                                                                      font: Markdown.codeFont, style: style)
    }

    @objc private func copyCode() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        copyButton.title = " " + String(localized: "Copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.copyButton.title = " " + String(localized: "Copy")
        }
    }
}

// MARK: - Поле ввода

/// Закруглённое поле ввода с круглой кнопкой отправки, растёт до шести строк.
final class Composer: BubbleView, NSTextViewDelegate {
    var onSend: ((String) -> Bool)?
    var onStop: (() -> Void)?
    var onEscape: (() -> Void)?
    var onMic: (() -> Void)?
    var onHeightChange: (() -> Void)?
    var busy = false {
        didSet {
            updateButton()
        }
    }

    /// Без рамки, фона и тени: в мини-окне поле ввода — часть самого окна.
    var isFlat = false {
        didSet {
            color = isFlat ? .clear : Palette.composer
            hasShadow = !isFlat
            updateRing()
        }
    }

    /// Мини-окно сжато до поля ввода: шапки нет, поэтому список чатов открывается отсюда.
    var isCompact = false { didSet { chatsButton.isHidden = !isCompact } }
    var showsHiddenIcon = false { didSet { hiddenIcon.isHidden = !showsHiddenIcon } }

    /// Высота, при которой видно весь набранный текст (до шести строк).
    var preferredHeight: CGFloat { heightConstraint.constant + 58 }

    enum VoiceState { case idle, recording, transcribing }

    var voiceAvailable = false { didSet { micButton.isHidden = !voiceAvailable } }

    /// Запись — красный микрофон и «Говорите…», распознавание — «…» и «Распознаю…».
    var voiceState = VoiceState.idle {
        didSet {
            switch voiceState {
            case .idle:
                micButton.icon = .mic
                micButton.activeTint = nil
                textView.placeholder = String(localized: "Type a message…")
            case .recording:
                micButton.icon = .mic
                micButton.activeTint = .systemRed
                textView.placeholder = String(localized: "Listening… click 🎤 or ⌘D to finish, Esc to cancel")
            case .transcribing:
                micButton.icon = .ellipsis
                micButton.activeTint = Palette.accent
                textView.placeholder = String(localized: "Transcribing…")
            }
            textView.needsDisplay = true
        }
    }

    let textView = PlaceholderTextView()
    let modelButton = ChipButton()
    private let scroll = NSScrollView()
    private let button = SendButton()
    private let micButton = HoverButton(icon: .mic, toolTip: String(localized: "Voice input (⌘D)"), pointSize: 14)
    let chatsButton = HoverButton(icon: .list, toolTip: String(localized: "Chats"), pointSize: 14)
    private let hiddenIcon = NSImageView(image: Icon.hidden.image(size: 15, lineWidth: 2))
    private let ring = CALayer()
    private var focused = false { didSet { updateRing() } }
    private var heightConstraint: NSLayoutConstraint!

    init() {
        super.init(color: Palette.composer, radius: 20, border: Palette.border, shadow: true)
        textView.onFocusChange = { [weak self] focused in self?.focused = focused }
        ring.cornerRadius = 23
        ring.borderWidth = 3
        ring.opacity = 0
        layer?.addSublayer(ring)

        textView.placeholder = String(localized: "Type a message…")
        textView.font = Markdown.bodyFont
        textView.textColor = Palette.text
        textView.insertionPointColor = Palette.accent
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = .zero
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.delegate = self

        scroll.documentView = textView
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false // иначе в мини-окне текст сдвигается под невидимый заголовок
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        button.target = self
        button.action = #selector(buttonPressed)

        micButton.onClick = { [weak self] in self?.onMic?() }
        micButton.isHidden = true
        chatsButton.isHidden = true
        hiddenIcon.isHidden = true
        hiddenIcon.contentTintColor = Palette.accent
        hiddenIcon.toolTip = String(localized: "Hidden from screen sharing and recording")
        let tools = NSStackView(views: [hiddenIcon, chatsButton, micButton])
        tools.spacing = 2

        for view in [scroll, modelButton, tools, button] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        // Текст сверху, снизу слева модель, справа кнопка отправки.
        heightConstraint = scroll.heightAnchor.constraint(equalToConstant: lineHeight)
        NSLayoutConstraint.activate([
            heightConstraint,
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            scroll.bottomAnchor.constraint(equalTo: button.topAnchor, constant: -6),
            modelButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            modelButton.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            modelButton.trailingAnchor.constraint(lessThanOrEqualTo: tools.leadingAnchor, constant: -8),
            tools.trailingAnchor.constraint(equalTo: button.leadingAnchor, constant: -4),
            tools.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            button.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            button.widthAnchor.constraint(equalToConstant: 30),
            button.heightAnchor.constraint(equalToConstant: 30),
        ])
        updateButton()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds.insetBy(dx: -3, dy: -3)
        CATransaction.commit()
    }

    override func updateLayer() {
        super.updateLayer()
        ring.borderColor = Palette.focusRing.cgColor
    }

    private func updateRing() {
        border = isFlat ? nil : Palette.border
        ring.opacity = !isFlat && focused ? 1 : 0
    }

    private var lineHeight: CGFloat {
        ceil(textView.layoutManager?.defaultLineHeight(for: Markdown.bodyFont) ?? 18)
    }

    private var trimmedText: String { textView.string.trimmingCharacters(in: .whitespacesAndNewlines) }

    @objc private func buttonPressed() {
        if busy { onStop?() } else { send() }
    }

    private func send() {
        let text = trimmedText
        guard !text.isEmpty, onSend?(text) == true else { return }
        textView.string = ""
        textDidChange(Notification(name: NSText.didChangeNotification))
    }

    /// Вставляет распознанный текст туда, где стоит курсор, с пробелом при необходимости.
    func insertTranscript(_ text: String) {
        let range = textView.selectedRange()
        let before = (textView.string as NSString).substring(to: range.location)
        let needsSpace = !(before.isEmpty || before.last?.isWhitespace == true)
        textView.insertText((needsSpace ? " " : "") + text, replacementRange: range)
        textView.window?.makeFirstResponder(textView)
    }

    private func updateButton() {
        button.icon = busy ? .stop : .send
        button.isEnabled = busy || !trimmedText.isEmpty
    }

    func textDidChange(_ notification: Notification) {
        if let layoutManager = textView.layoutManager, let container = textView.textContainer {
            layoutManager.ensureLayout(for: container)
            let used = ceil(layoutManager.usedRect(for: container).height)
            let height = min(max(used, lineHeight), lineHeight * 6)
            if height != heightConstraint.constant {
                heightConstraint.constant = height
                onHeightChange?()
            }
        }
        textView.needsDisplay = true
        updateButton()
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            // Shift+Enter — новая строка, Enter — отправить.
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
            if !busy { send() }
            return true
        case #selector(NSResponder.cancelOperation(_:)), #selector(NSResponder.complete(_:)):
            onEscape?()
            return true
        default:
            return false
        }
    }
}

/// NSTextView с серой подсказкой, пока поле пустое.
final class PlaceholderTextView: NSTextView {
    var placeholder = ""
    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocusChange?(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { onFocusChange?(false) }
        return accepted
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let font else { return }
        let padding = textContainer?.lineFragmentPadding ?? 0
        let origin = NSPoint(x: textContainerOrigin.x + padding, y: textContainerOrigin.y)
        (placeholder as NSString).draw(at: origin, withAttributes: [
            .font: font, .foregroundColor: Palette.placeholder])
    }
}

/// Круглая кнопка: ↑ отправить или ■ остановить.
final class SendButton: NSControl {
    var icon = Icon.send { didSet { needsDisplay = true } }
    override var isEnabled: Bool { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds)
        (isEnabled ? Palette.send : Palette.sendDisabled).setFill()
        circle.fill()

        let side: CGFloat = icon == .stop ? 13 : 17
        icon.image(size: side, color: "#FFFFFF", lineWidth: 2.5, filled: icon == .stop)
            .draw(in: NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side))
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        sendAction(action, to: target)
    }
}

// MARK: - Вспомогательные виды

/// Кнопка-«чип» с названием модели и стрелкой, подсвечивается при наведении.
final class ChipButton: NSView {
    var onClick: (() -> Void)?
    var text = "" { didSet { label.stringValue = text } }

    private let label = NSTextField(labelWithString: "")
    private let chevron = NSImageView(image: Icon.chevronDown.image(size: 13, lineWidth: 2))
    private var hovering = false { didSet { needsDisplay = true } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        label.font = .app(ofSize: 13.5)
        label.textColor = Palette.secondaryText
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chevron.contentTintColor = .tertiaryLabelColor
        for view in [label, chevron] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 4),
            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 1),
        ])
        toolTip = String(localized: "Choose model")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = 8
        layer?.backgroundColor = hovering ? Palette.hover.cgColor : NSColor.clear.cgColor
    }

    override func mouseDown(with event: NSEvent) { onClick?() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
}

/// Иконка-кнопка со скруглённой подсветкой при наведении.
final class HoverButton: NSButton {
    var onClick: (() -> Void)?
    var icon: Icon { didSet { show(icon) } }
    /// Цвет иконки во «включённом» состоянии, например во время записи голоса.
    var activeTint: NSColor? { didSet { updateHighlight() } }
    private let pointSize: CGFloat
    private var hovering = false { didSet { updateHighlight() } }

    init(icon: Icon, toolTip: String, pointSize: CGFloat = 16) {
        self.icon = icon
        self.pointSize = pointSize
        super.init(frame: .zero)
        isBordered = false
        setButtonType(.momentaryChange)
        self.toolTip = toolTip
        contentTintColor = Palette.secondaryText
        show(icon)
        target = self
        action = #selector(clicked)
        wantsLayer = true
        layer?.cornerRadius = 8
        let side = pointSize + 16
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: side + 2),
            heightAnchor.constraint(equalToConstant: side),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Галочка на полторы секунды после копирования.
    func flashCheckmark() {
        show(.check)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.show(self.icon)
        }
    }

    private func show(_ icon: Icon) {
        image = icon.image(size: pointSize + 1)
        image?.accessibilityDescription = toolTip
    }

    @objc private func clicked() { onClick?() }

    private func updateHighlight() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = hovering ? Palette.hover.cgColor : NSColor.clear.cgColor
        }
        contentTintColor = hovering ? Palette.text : (activeTint ?? Palette.secondaryText)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlight()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
}

/// Многострочный текст, который можно выделять. С autoWidth сам переносится по своей ширине.
final class WrappingLabel: NSTextField {
    private var autoWidth = true

    static func make(autoWidth: Bool = true) -> WrappingLabel {
        let label = WrappingLabel(wrappingLabelWithString: "")
        label.autoWidth = autoWidth
        label.isSelectable = true
        label.allowsEditingTextAttributes = true // иначе при выделении теряется форматирование
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    override func layout() {
        super.layout()
        if autoWidth, abs(preferredMaxLayoutWidth - bounds.width) > 0.5 {
            preferredMaxLayoutWidth = bounds.width
            invalidateIntrinsicContentSize()
        }
    }
}

/// Скруглённый фон, цвета обновляются при смене светлой/тёмной темы.
class BubbleView: NSView {
    var color: NSColor { didSet { needsDisplay = true } }
    private let radius: CGFloat
    var border: NSColor? { didSet { needsDisplay = true } }
    var hasShadow: Bool { didSet { needsDisplay = true } }

    init(color: NSColor, radius: CGFloat, border: NSColor? = nil, shadow: Bool = false) {
        self.color = color
        self.radius = radius
        self.border = border
        hasShadow = shadow
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        guard let layer else { return }
        layer.backgroundColor = color.cgColor
        layer.cornerRadius = radius
        layer.borderColor = border?.cgColor
        layer.borderWidth = border == nil ? 0 : 1
        if hasShadow {
            let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            layer.masksToBounds = false
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = dark ? 0 : 0.06
            layer.shadowRadius = 8
            layer.shadowOffset = CGSize(width: 0, height: -2)
        } else {
            layer.shadowOpacity = 0
        }
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
