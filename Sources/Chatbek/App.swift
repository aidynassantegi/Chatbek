import AppKit

@main
struct ChatbekMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular) // обычное приложение: Dock, меню сверху, ⌘Tab
        app.run()
    }
}
