import AppKit
import Carbon.HIToolbox

/// Горячие клавиши и «печать в поле ввода» — общие для главного и мини-окна.
@MainActor
enum KeyRouting {
    /// Шорткаты по физическим клавишам, чтобы работали и в русской/казахской раскладке.
    static func performKeyEquivalent(_ event: NSEvent, in window: NSWindow, close: () -> Void) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = Int(event.keyCode)
        if flags == .control && key == kVK_ANSI_C {
            return send(#selector(AppDelegate.stopGeneration), from: window)
        }
        // ⌃⌘F: в главном окне — полный экран macOS, в мини-окне — открыть чат в главном.
        if flags == [.control, .command] && key == kVK_ANSI_F {
            return send(#selector(AppDelegate.fullScreenShortcut), from: window)
        }
        guard flags.contains(.command) else { return false }
        let shift = flags.contains(.shift)

        var selector: Selector?
        switch key {
        case kVK_ANSI_X where !shift: selector = #selector(NSText.cut(_:))
        case kVK_ANSI_C where !shift: selector = #selector(NSText.copy(_:))
        case kVK_ANSI_V where !shift: selector = #selector(NSText.paste(_:))
        case kVK_ANSI_A where !shift: selector = #selector(NSResponder.selectAll(_:))
        case kVK_ANSI_Z: selector = shift ? Selector(("redo:")) : Selector(("undo:"))
        case kVK_ANSI_W where !shift: close(); return true
        case kVK_ANSI_M where !shift && !(window is NSPanel): window.performMiniaturize(nil); return true
        case kVK_ANSI_N where !shift: selector = #selector(AppDelegate.newChat)
        case kVK_ANSI_O where !shift: selector = #selector(AppDelegate.revealChat)
        case kVK_ANSI_Comma where !shift: selector = #selector(AppDelegate.showSettings)
        case kVK_ANSI_D where !shift: selector = #selector(AppDelegate.toggleDictation)
        case kVK_ANSI_Q where !shift: NSApp.terminate(nil); return true
        default: break
        }
        guard let selector else { return false }
        // Сначала тому, что в фокусе в этом окне (копировать, вставить), потом приложению (новый чат и т.п.).
        return window.firstResponder?.tryToPerform(selector, with: window) == true || send(selector, from: window)
    }

    private static func send(_ selector: Selector, from window: NSWindow) -> Bool {
        NSApp.sendAction(selector, to: NSApp.delegate, from: window)
    }

    /// Обычные символы, Enter и Backspace переводят фокус в поле ввода. Сочетания с ⌘/⌃,
    /// стрелки, Esc и Tab не трогаем: ⌘C должен копировать выделенное, Esc — прятать окно.
    static func shouldRedirectTyping(_ event: NSEvent, in window: NSWindow, to target: NSView?) -> Bool {
        guard let target, window.firstResponder !== target, window.attachedSheet == nil else { return false }
        if (window.firstResponder as? NSTextView)?.isEditable == true { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.isDisjoint(with: [.command, .control]),
              let scalar = event.characters?.unicodeScalars.first else { return false }
        let isFunctionKey = (0xF700...0xF8FF).contains(scalar.value) // стрелки, F1–F19, Home, End
        return !isFunctionKey && scalar.value != 0x1B && scalar.value != 0x09 && scalar.value != 0x19
    }
}

/// Главное окно: обычное окно macOS со списком чатов слева. Зелёная кнопка или ⌃⌘F — полный экран.
final class MainWindow: NSWindow {
    /// Поле ввода: печать всегда уходит сюда, даже если фокус в выделенном тексте ответа.
    weak var typingTarget: NSView?
    /// Esc, который никто не обработал: закрыть настройки.
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        title = "Chatbek"
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        backgroundColor = Palette.background
        isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenPrimary]
        minSize = NSSize(width: 720, height: 440)
        tabbingMode = .disallowed
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, KeyRouting.shouldRedirectTyping(event, in: self, to: typingTarget), let typingTarget {
            makeFirstResponder(typingTarget)
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        KeyRouting.performKeyEquivalent(event, in: self, close: { performClose(nil) })
            || super.performKeyEquivalent(with: event)
    }
}
