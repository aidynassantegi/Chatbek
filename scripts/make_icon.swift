// Рисует иконку Chatbek и собирает Resources/AppIcon.icns.
// Запуск из корня проекта: swift scripts/make_icon.swift
import AppKit

// Бирюзово-голубой, как небо на флаге Казахстана, и белое облачко чата.
let skyTop = NSColor(srgbRed: 0.18, green: 0.78, blue: 0.86, alpha: 1)
let skyBottom = NSColor(srgbRed: 0.05, green: 0.45, blue: 0.75, alpha: 1)
let bubbleWhite = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
let dots = NSColor(srgbRed: 0.07, green: 0.52, blue: 0.78, alpha: 1)

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024 // всё задано в сетке 1024 × 1024, как в шаблоне Apple

    // Основа: скруглённый квадрат 824 × 824 с мягкой тенью.
    let body = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 24 * s
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.set()
    skyBottom.setFill()
    squircle.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: skyTop, ending: skyBottom)!.draw(in: squircle, angle: -90)

    // Облачко чата с хвостиком слева снизу.
    let bubbleRect = NSRect(x: 240 * s, y: 330 * s, width: 544 * s, height: 420 * s)
    let bubble = NSBezierPath(roundedRect: bubbleRect, xRadius: 150 * s, yRadius: 150 * s)
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: 300 * s, y: 400 * s))
    tail.curve(to: NSPoint(x: 250 * s, y: 255 * s),
               controlPoint1: NSPoint(x: 300 * s, y: 330 * s), controlPoint2: NSPoint(x: 285 * s, y: 285 * s))
    tail.curve(to: NSPoint(x: 430 * s, y: 345 * s),
               controlPoint1: NSPoint(x: 330 * s, y: 265 * s), controlPoint2: NSPoint(x: 395 * s, y: 300 * s))
    tail.close()
    // Облачко и хвостик в одном прозрачном слое, чтобы тень легла на них как на одну фигуру.
    NSGraphicsContext.saveGraphicsState()
    let bubbleShadow = NSShadow()
    bubbleShadow.shadowColor = NSColor(srgbRed: 0.02, green: 0.20, blue: 0.38, alpha: 0.35)
    bubbleShadow.shadowBlurRadius = 30 * s
    bubbleShadow.shadowOffset = NSSize(width: 0, height: -12 * s)
    bubbleShadow.set()
    let cg = NSGraphicsContext.current!.cgContext
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    bubbleWhite.setFill()
    bubble.fill()
    tail.fill()
    cg.endTransparencyLayer()
    NSGraphicsContext.restoreGraphicsState()

    // Три точки «печатает…» в центре облачка.
    dots.setFill()
    for i in -1...1 {
        let center = NSPoint(x: bubbleRect.midX + CGFloat(i) * 128 * s, y: bubbleRect.midY)
        NSBezierPath(ovalIn: NSRect(x: center.x - 46 * s, y: center.y - 46 * s, width: 92 * s, height: 92 * s)).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let png = drawIcon(size: CGFloat(base * scale)).representation(using: .png, properties: [:])!
        try! png.write(to: iconset.appendingPathComponent(name))
    }
}
try! drawIcon(size: 1024).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: "Resources/AppIcon-1024.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Готово: Resources/AppIcon.icns" : "iconutil завершился с ошибкой")
