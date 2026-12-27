import AppKit

/// Подложка главного окна: матовое стекло macOS, окрашенное в цвета иконки. На ней лежат список чатов и карточка чата.
final class LagunaBackdrop: NSVisualEffectView {
    private let tint = GradientView(colors: Palette.backdrop, start: CGPoint(x: 0.3, y: 1), end: CGPoint(x: 0.7, y: 0))

    init() {
        super.init(frame: .zero)
        material = .sidebar
        blendingMode = .behindWindow
        state = .active
        tint.pin(to: self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Градиент, который меняет цвета вместе со светлой/тёмной темой. Мышь пропускает насквозь.
final class GradientView: NSView {
    private let colors: [NSColor]
    private let gradient = CAGradientLayer()

    init(colors: [NSColor], start: CGPoint, end: CGPoint, type: CAGradientLayerType = .axial) {
        self.colors = colors
        gradient.startPoint = start
        gradient.endPoint = end
        gradient.type = type
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func makeBackingLayer() -> CALayer { gradient }
    // Для своего слоя AppKit не вызывает updateLayer, поэтому цвета темы обновляем сами.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance { gradient.colors = colors.map(\.cgColor) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Короткие анимации. При «Уменьшить движение» в Универсальном доступе не проигрываются.
@MainActor
enum Motion {
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Новое сообщение проявляется.
    static func appear(_ view: NSView) {
        guard !isReduced else { return }
        view.wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.28
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        view.layer?.add(fade, forKey: "appear")
    }

    /// Вид уже стоит на новом месте, показываем, как он приехал со старого.
    static func slide(_ view: NSView, fromOffset offset: CGFloat) {
        guard !isReduced, offset != 0 else { return }
        view.wantsLayer = true
        let move = CABasicAnimation(keyPath: "transform.translation.y")
        move.fromValue = offset
        move.toValue = 0
        move.duration = 0.38
        move.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
        view.layer?.add(move, forKey: "slide")
    }
}

extension NSView {
    /// Растянуть на весь родительский вид с отступом.
    func pin(to parent: NSView, inset: CGFloat = 0) {
        translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset),
        ])
    }
}

extension NSFont {
    /// Golos Text из Resources/Fonts — весь текст приложения. Код остаётся моноширинным системным.
    static func app(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let name = weight >= .bold ? "Bold" : weight >= .semibold ? "SemiBold" : weight >= .medium ? "Medium" : "Regular"
        return NSFont(name: "GolosText-\(name)", size: size) ?? .systemFont(ofSize: size, weight: weight)
    }

    private var isApp: Bool { fontName.hasPrefix("GolosText") }

    var emboldened: NSFont {
        isApp ? .app(ofSize: pointSize, weight: .semibold) : NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask)
    }

    /// Курсива в Golos Text нет: наклоняем прямое начертание.
    var slanted: NSFont {
        guard isApp else { return NSFontManager.shared.convert(self, toHaveTrait: .italicFontMask) }
        let slant = AffineTransform(m11: pointSize, m12: 0, m21: pointSize * 0.18, m22: pointSize, tX: 0, tY: 0)
        return NSFont(descriptor: fontDescriptor.withMatrix(slant), textTransform: slant) ?? self
    }
}

extension NSView {
    /// Подписи и поля, которым шрифт не задавали, стоят в системном: переводим их на шрифт приложения.
    /// Обычные кнопки macOS не трогаем: их высота рассчитана на системный шрифт.
    func useAppFont() {
        let isSystemButton = self is NSPopUpButton || (self as? NSButton)?.imagePosition == .noImage
        if !isSystemButton, let control = self as? NSControl, let font = control.font, font.fontName.hasPrefix(".") {
            control.font = .app(ofSize: font.pointSize + 1)
        }
        subviews.forEach { $0.useAppFont() }
    }
}

extension NSFont.Weight {
    static func >= (a: NSFont.Weight, b: NSFont.Weight) -> Bool { a.rawValue >= b.rawValue }
}
