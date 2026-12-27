import AppKit

/// Иконки Lucide (lucide.dev) из Resources/Icons: один набор с одинаковой толщиной линий на всё приложение.
enum Icon: String {
    case settings, copy, check, list, mic, ellipsis, search, cpu
    case trash = "trash-2"
    case miniWindow = "picture-in-picture-2"
    case expand = "maximize-2"
    case hidden = "eye-off"
    case newChat = "square-pen"
    case stop = "square"
    case send = "arrow-up"
    case chevronDown = "chevron-down"
    case wand = "wand-sparkles"
    case back = "arrow-left"

    /// Без цвета — шаблон: его красит contentTintColor. filled — залить фигуру, а не только обвести.
    func image(size: CGFloat, color: String? = nil, lineWidth: CGFloat = 1.75, filled: Bool = false) -> NSImage {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "svg", subdirectory: "Icons"),
              var svg = try? String(contentsOf: url, encoding: .utf8) else { return NSImage() }
        let ink = color ?? "#000000"
        svg = svg.replacingOccurrences(of: "currentColor", with: ink)
            .replacingOccurrences(of: "stroke-width=\"2\"", with: "stroke-width=\"\(lineWidth)\"")
        if filled { svg = svg.replacingOccurrences(of: "fill=\"none\"", with: "fill=\"\(ink)\"") }
        guard let image = NSImage(data: Data(svg.utf8)) else { return NSImage() }
        image.size = NSSize(width: size, height: size)
        image.isTemplate = color == nil
        return image
    }
}
