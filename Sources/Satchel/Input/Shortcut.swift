import AppKit
import Carbon.HIToolbox

/// 一个全局快捷键：Carbon 虚拟键码 + Carbon 修饰键掩码，附带录制时的按键名用于显示。
struct Shortcut: Codable, Equatable {
    var keyCode: Int
    var modifiers: Int
    var key: String

    static let defaultEmptyTrash = Shortcut(keyCode: kVK_ANSI_T, modifiers: optionKey, key: "T")
    static let defaultSleepDisplays = Shortcut(keyCode: kVK_ANSI_W, modifiers: optionKey, key: "W")

    var displayString: String {
        var text = ""
        if modifiers & controlKey != 0 { text += "⌃" }
        if modifiers & optionKey != 0 { text += "⌥" }
        if modifiers & shiftKey != 0 { text += "⇧" }
        if modifiers & cmdKey != 0 { text += "⌘" }
        return text + key
    }

    /// 从录制到的按键生成快捷键。至少要带 ⌘、⌥、⌃ 之一（功能键除外），避免占用普通输入。
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon = 0
        if flags.contains(.command) { carbon |= cmdKey }
        if flags.contains(.option) { carbon |= optionKey }
        if flags.contains(.control) { carbon |= controlKey }
        if flags.contains(.shift) { carbon |= shiftKey }

        let code = Int(event.keyCode)
        let special = Self.specialKeyNames[code]
        let isFunctionKey = Self.functionKeyCodes.contains(code)
        guard carbon & (cmdKey | optionKey | controlKey) != 0 || isFunctionKey else { return nil }

        let name = special ?? Self.layoutKeyName(for: event)
        guard !name.isEmpty else { return nil }
        self.init(keyCode: code, modifiers: carbon, key: name)
    }

    init(keyCode: Int, modifiers: Int, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// 菜单项上显示用的按键与修饰键；特殊键返回 nil，菜单不显示快捷键。
    var menuKeyEquivalent: (key: String, mask: NSEvent.ModifierFlags)? {
        guard key.count == 1, Self.specialKeyNames[keyCode] == nil else { return nil }
        var mask: NSEvent.ModifierFlags = []
        if modifiers & controlKey != 0 { mask.insert(.control) }
        if modifiers & optionKey != 0 { mask.insert(.option) }
        if modifiers & shiftKey != 0 { mask.insert(.shift) }
        if modifiers & cmdKey != 0 { mask.insert(.command) }
        return (key.lowercased(), mask)
    }

    /// 按当前键盘布局取不含修饰键的字符，⌥ 组合产生的特殊字符（如 œ）不用于显示。
    private static func layoutKeyName(for event: NSEvent) -> String {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return event.charactersIgnoringModifiers?.uppercased() ?? ""
        }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return OSStatus(paramErr) }
            return UCKeyTranslate(layout, UInt16(event.keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return event.charactersIgnoringModifiers?.uppercased() ?? "" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }

    private static let functionKeyCodes: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19,
    ]

    private static let specialKeyNames: [Int: String] = {
        var names: [Int: String] = [
            kVK_Space: "空格", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
            kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        ]
        let fKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                     kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19]
        for (index, code) in fKeys.enumerated() { names[code] = "F\(index + 1)" }
        return names
    }()
}
