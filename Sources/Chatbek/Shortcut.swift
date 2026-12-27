import AppKit
import Carbon.HIToolbox

/// Сочетание клавиш для глобального хоткея: код клавиши и модификаторы в формате Carbon.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let standard = Shortcut(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))

    private static let keyCodeKey = "hotKeyCode"
    private static let modifiersKey = "hotKeyModifiers"

    static func load() -> Shortcut {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: keyCodeKey) != nil else { return .standard }
        return Shortcut(keyCode: UInt32(defaults.integer(forKey: keyCodeKey)),
                        modifiers: UInt32(defaults.integer(forKey: modifiersKey)))
    }

    func save() {
        UserDefaults.standard.set(Int(keyCode), forKey: Self.keyCodeKey)
        UserDefaults.standard.set(Int(modifiers), forKey: Self.modifiersKey)
    }

    /// Из нажатия клавиши. Нужен хотя бы ⌘, ⌥ или ⌃ (функциональные клавиши можно и без них).
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        let keyCode = UInt32(event.keyCode)
        let isFunctionKey = Self.functionKeys.contains(Int(keyCode))
        guard Self.keyNames[Int(keyCode)] != nil,
              isFunctionKey || modifiers & UInt32(cmdKey | optionKey | controlKey) != 0 else { return nil }
        self.init(keyCode: keyCode, modifiers: modifiers)
    }

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Например «⌥Space» или «⌃⇧K». Имена клавиш по физическим кодам, поэтому не зависят от раскладки.
    var label: String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + (Self.keyNames[Int(keyCode)] ?? "?")
    }

    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19,
    ]

    private static let keyNames: [Int: String] = {
        var names: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
            kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
            kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\", kVK_ANSI_Grave: "`",
        ]
        let letters: [(Int, String)] = [
            (kVK_ANSI_A, "A"), (kVK_ANSI_B, "B"), (kVK_ANSI_C, "C"), (kVK_ANSI_D, "D"), (kVK_ANSI_E, "E"),
            (kVK_ANSI_F, "F"), (kVK_ANSI_G, "G"), (kVK_ANSI_H, "H"), (kVK_ANSI_I, "I"), (kVK_ANSI_J, "J"),
            (kVK_ANSI_K, "K"), (kVK_ANSI_L, "L"), (kVK_ANSI_M, "M"), (kVK_ANSI_N, "N"), (kVK_ANSI_O, "O"),
            (kVK_ANSI_P, "P"), (kVK_ANSI_Q, "Q"), (kVK_ANSI_R, "R"), (kVK_ANSI_S, "S"), (kVK_ANSI_T, "T"),
            (kVK_ANSI_U, "U"), (kVK_ANSI_V, "V"), (kVK_ANSI_W, "W"), (kVK_ANSI_X, "X"), (kVK_ANSI_Y, "Y"),
            (kVK_ANSI_Z, "Z"), (kVK_ANSI_0, "0"), (kVK_ANSI_1, "1"), (kVK_ANSI_2, "2"), (kVK_ANSI_3, "3"),
            (kVK_ANSI_4, "4"), (kVK_ANSI_5, "5"), (kVK_ANSI_6, "6"), (kVK_ANSI_7, "7"), (kVK_ANSI_8, "8"),
            (kVK_ANSI_9, "9"),
        ]
        for (code, name) in letters { names[code] = name }
        for (index, code) in [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                              kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18,
                              kVK_F19].enumerated() {
            names[code] = "F\(index + 1)"
        }
        return names
    }()
}

/// Кнопка-поле: клик — запись, следующее сочетание становится хоткеем. Esc отменяет.
final class ShortcutRecorder: NSButton {
    var shortcut: Shortcut? { didSet { updateTitle() } }
    var onChange: ((Shortcut) -> Void)?
    /// Пока идёт запись, старый хоткей отключают, иначе он спрячет окно.
    var onRecordingChange: ((Bool) -> Void)?

    private var monitor: Any?
    private var recording = false { didSet { updateTitle(); onRecordingChange?(recording) } }

    init(shortcut: Shortcut?) {
        self.shortcut = shortcut
        super.init(frame: .zero)
        bezelStyle = .push
        target = self
        action = #selector(toggleRecording)
        widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func toggleRecording() {
        recording ? stop() : start()
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                self.stop()
            } else if let shortcut = Shortcut(event: event) {
                self.shortcut = shortcut
                self.stop()
                self.onChange?(shortcut)
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { recording = false }
    }

    private func updateTitle() {
        title = recording ? String(localized: "Press shortcut…") : shortcut?.label ?? String(localized: "Set shortcut")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() }
    }
}

/// Настройки: хоткей, «поверх всех окон», запуск при входе, папка с чатами.
final class SettingsView: NSView {
    let recorder: ShortcutRecorder
    let onTopCheckbox = NSButton(checkboxWithTitle: String(localized: "Always on top"), target: nil, action: nil)
    let loginCheckbox = NSButton(checkboxWithTitle: String(localized: "Launch at login"), target: nil, action: nil)
    let hideFromCaptureCheckbox = NSButton(checkboxWithTitle: String(localized: "Hide from screen sharing and recording"),
                                           target: nil, action: nil)
    let autoTitleCheckbox = NSButton(checkboxWithTitle: String(localized: "Name chats automatically"),
                                     target: nil, action: nil)
    let folderButton = NSButton(title: String(localized: "Change…"), target: nil, action: nil)
    private let folderLabel = NSTextField(labelWithString: "")
    private let warningLabel = NSTextField(labelWithString: String(localized: "This shortcut is used by another app"))

    init(shortcut: Shortcut) {
        recorder = ShortcutRecorder(shortcut: shortcut)
        super.init(frame: NSRect(x: 0, y: 0, width: SettingsPane.pageWidth, height: 10))

        let hotKeyLabel = NSTextField(labelWithString: String(localized: "Show / hide window"))
        let hotKeyRow = NSStackView(views: [hotKeyLabel, NSView(), recorder])
        hotKeyRow.distribution = .fill

        warningLabel.font = .app(ofSize: 12.5)
        warningLabel.textColor = .systemRed
        warningLabel.isHidden = true

        folderLabel.textColor = Palette.secondaryText
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let folderRow = NSStackView(views: [NSTextField(labelWithString: String(localized: "Chats folder")), folderLabel,
                                            NSView(), folderButton])

        let stack = NSStackView(views: [hotKeyRow, warningLabel, onTopCheckbox, loginCheckbox, hideFromCaptureCheckbox,
                                        autoTitleCheckbox,
                                        folderRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(12, after: hotKeyRow)
        stack.setCustomSpacing(16, after: autoTitleCheckbox)
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 22, bottom: 22, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: SettingsPane.pageWidth),
        ])
        for row in [hotKeyRow, folderRow] {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setFolder(_ url: URL) {
        folderLabel.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
    }

    func setHotKeyAvailable(_ available: Bool) {
        warningLabel.isHidden = available
    }
}
