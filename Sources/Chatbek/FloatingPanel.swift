import AppKit
import Carbon.HIToolbox

/// Мини-окно: плавающая панель поверх всех окон, вызывается хоткеем.
/// Не активирует приложение (как Spotlight): главное окно Chatbek не выскакивает вперёд,
/// а приложение, в котором вы работали, остаётся активным.
final class FloatingPanel: NSPanel {
    var onHide: (() -> Void)?
    /// Поле ввода: печать всегда уходит сюда, даже если фокус в выделенном тексте ответа.
    weak var typingTarget: NSView?

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        title = "Chatbek"
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        isExcludedFromWindowsMenu = true
        minSize = NSSize(width: 340, height: 300)
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        standardWindowButton(.closeButton)?.isHidden = true
        // Системный заголовок прячем: шапку с названием и кнопками рисует ChatView.
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        backgroundColor = Palette.background
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // MARK: - Перетаскивание с привязкой к центру экрана, как в Raycast

    private var drag: (mouse: NSPoint, origin: NSPoint)?
    private lazy var guides = GuideWindow()

    /// Направляющие при перетаскивании скрываются от записи экрана вместе с окном.
    override var sharingType: NSWindow.SharingType {
        didSet { guides.sharingType = sharingType }
    }

    /// Окно двигаем сами, а не системой: так можно «прилипать» к центру и показывать направляющие.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown where isInTitlebar(event):
            if !isKeyWindow { makeKeyAndOrderFront(nil) }
            drag = (NSEvent.mouseLocation, frame.origin)
            return
        case .leftMouseDragged where drag != nil:
            moveWithSnapping()
            return
        case .leftMouseUp where drag != nil:
            drag = nil
            guides.orderOut(nil)
            saveFrame(usingName: frameAutosaveName)
            return
        case .keyDown where KeyRouting.shouldRedirectTyping(event, in: self, to: typingTarget):
            if let typingTarget { makeFirstResponder(typingTarget) }
            super.sendEvent(event)
        default:
            super.sendEvent(event)
        }
    }

    private func isInTitlebar(_ event: NSEvent) -> Bool {
        guard event.locationInWindow.y >= frame.height - ChatView.headerHeight else { return false }
        // Кнопки в шапке должны нажиматься, а не таскать окно.
        return !(contentView?.hitTest(event.locationInWindow) is NSButton)
    }

    private func moveWithSnapping() {
        guard let drag else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? self.screen
        guard let area = screen?.visibleFrame else { return }

        var origin = NSPoint(x: drag.origin.x + mouse.x - drag.mouse.x,
                             y: drag.origin.y + mouse.y - drag.mouse.y)
        let threshold: CGFloat = 14
        let snapX = abs(origin.x + frame.width / 2 - area.midX) < threshold
        let snapY = abs(origin.y + frame.height / 2 - area.midY) < threshold
        if snapX { origin.x = area.midX - frame.width / 2 }
        if snapY { origin.y = area.midY - frame.height / 2 }
        origin.y = min(origin.y, area.maxY - frame.height) // заголовок не уходит под menu bar

        setFrameOrigin(origin)
        guides.show(in: area, vertical: snapX, horizontal: snapY, below: self)
    }

    // ⌘W и Esc только прячут окно, переписка остаётся.
    override func close() { onHide?() }
    override func cancelOperation(_ sender: Any?) { onHide?() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        KeyRouting.performKeyEquivalent(event, in: self, close: { onHide?() })
            || super.performKeyEquivalent(with: event)
    }
}

/// Прозрачное окно на весь экран с линиями через центр. Видно только, пока окно «прилипло».
private final class GuideWindow: NSPanel {
    private let guideView = GuideView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        contentView = guideView
    }

    func show(in area: NSRect, vertical: Bool, horizontal: Bool, below window: NSWindow) {
        guard vertical || horizontal else { orderOut(nil); return }
        if frame != area { setFrame(area, display: false) }
        guideView.vertical = vertical
        guideView.horizontal = horizontal
        guideView.needsDisplay = true
        level = window.level
        order(.below, relativeTo: window.windowNumber)
    }
}

private final class GuideView: NSView {
    var vertical = false
    var horizontal = false

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.85).setFill()
        if vertical { NSRect(x: bounds.midX - 0.5, y: 0, width: 1, height: bounds.height).fill() }
        if horizontal { NSRect(x: 0, y: bounds.midY - 0.5, width: bounds.width, height: 1).fill() }
    }
}
