// Рисует иконку Chatbek и собирает Resources/AppIcon.icns.
// Запуск из корня проекта: swift scripts/make_icon.swift
import AppKit

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// Облачко чата с хвостиком снизу: tailLeft — слева, иначе справа. Сетка 1024 × 1024.
func bubble(_ rect: NSRect, radius: CGFloat, tailLeft: Bool) -> NSBezierPath {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    // Хвостик — маленькая капля у нижнего угла, заливается вместе с облачком.
    let x = tailLeft ? rect.minX : rect.maxX, d: CGFloat = tailLeft ? 1 : -1
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: x, y: rect.minY + radius))
    tail.curve(to: NSPoint(x: x - 14 * d, y: rect.minY - 26),
               controlPoint1: NSPoint(x: x, y: rect.minY + 30), controlPoint2: NSPoint(x: x + 4 * d, y: rect.minY - 4))
    tail.curve(to: NSPoint(x: x + radius * d, y: rect.minY),
               controlPoint1: NSPoint(x: x + 40 * d, y: rect.minY - 24), controlPoint2: NSPoint(x: x + 70 * d, y: rect.minY))
    tail.line(to: NSPoint(x: x + radius * d, y: rect.minY + radius))
    tail.close()
    path.append(tailLeft ? tail : tail.reversed)
    return path
}

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let cg = NSGraphicsContext.current!.cgContext
    let s = size / 1024 // всё задано в сетке 1024 × 1024, как в шаблоне Apple; тени масштабируем сами
    cg.scaleBy(x: s, y: s)

    // Основа: скруглённый квадрат 824 × 824 с мягкой тенью, спокойная «лагуна».
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 24 * s, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    rgb(0x5E93A2).setFill()
    squircle.fill()
    cg.restoreGState()
    NSGradient(starting: rgb(0x9CC6CF), ending: rgb(0x4B8395))!.draw(in: squircle, angle: -90)

    // Два облачка — разговор: дальнее полупрозрачное, ближнее светлое со строками текста.
    let back = bubble(NSRect(x: 420, y: 520, width: 330, height: 236), radius: 104, tailLeft: false)
    cg.saveGState()
    cg.setAlpha(0.42)
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    rgb(0xFFFFFF).setFill()
    back.fill()
    cg.endTransparencyLayer()
    cg.restoreGState()

    let rect = NSRect(x: 258, y: 306, width: 420, height: 312)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -12 * s), blur: 36 * s, color: rgb(0x1F4654, 0.32).cgColor)
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    rgb(0xFBFDFD).setFill()
    bubble(rect, radius: 116, tailLeft: true).fill()
    cg.endTransparencyLayer()
    cg.restoreGState()

    for (y, width, color) in [(488, 230, 0x4F8798), (394, 146, 0x9CC2CC)] as [(CGFloat, CGFloat, Int)] {
        rgb(color).setFill()
        NSBezierPath(roundedRect: NSRect(x: rect.minX + 95, y: y, width: width, height: 44), xRadius: 22, yRadius: 22).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func png(_ size: CGFloat) -> Data { drawIcon(size: size).representation(using: .png, properties: [:])! }

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! png(CGFloat(base * scale)).write(to: iconset.appendingPathComponent(name))
    }
}
try! png(1024).write(to: URL(fileURLWithPath: "Resources/AppIcon-1024.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Готово: Resources/AppIcon.icns" : "iconutil завершился с ошибкой")
