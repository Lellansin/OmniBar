import Foundation

public enum KeyCodeMap {
    // NSEvent.ModifierFlags raw masks
    public static let nsShiftMask = 1 << 17      // 131072
    public static let nsControlMask = 1 << 18    // 262144
    public static let nsOptionMask = 1 << 19     // 524288
    public static let nsCommandMask = 1 << 20    // 1048576
    public static let nsRelevantMask = nsShiftMask | nsControlMask | nsOptionMask | nsCommandMask

    // Carbon modifier masks
    public static let carbonCmdKey: UInt32 = 1 << 8       // 256
    public static let carbonShiftKey: UInt32 = 1 << 9     // 512
    public static let carbonOptionKey: UInt32 = 1 << 11   // 2048
    public static let carbonControlKey: UInt32 = 1 << 12  // 4096

    public static func carbonModifiers(from nsFlags: Int) -> UInt32 {
        var carbon: UInt32 = 0
        if (nsFlags & nsCommandMask) != 0 { carbon |= carbonCmdKey }
        if (nsFlags & nsShiftMask) != 0 { carbon |= carbonShiftKey }
        if (nsFlags & nsOptionMask) != 0 { carbon |= carbonOptionKey }
        if (nsFlags & nsControlMask) != 0 { carbon |= carbonControlKey }
        return carbon
    }

    public static func modifierSymbols(from nsFlags: Int) -> String {
        var result = ""
        if (nsFlags & nsControlMask) != 0 { result += "⌃" }
        if (nsFlags & nsOptionMask) != 0 { result += "⌥" }
        if (nsFlags & nsShiftMask) != 0 { result += "⇧" }
        if (nsFlags & nsCommandMask) != 0 { result += "⌘" }
        return result
    }

    public static func label(for keyCode: Int, fallback: String? = nil) -> String {
        if let mapped = keyLabels[keyCode] {
            return mapped
        }
        if let fallback, !fallback.isEmpty {
            return fallback.uppercased()
        }
        return "Key(\(keyCode))"
    }

    public static func formatShortcut(keyCode: Int?, modifierFlags: Int?, keyDisplay: String? = nil) -> String {
        guard let keyCode, let modifierFlags else { return "" }
        let mods = modifierSymbols(from: modifierFlags)
        let key = label(for: keyCode, fallback: keyDisplay)
        return mods + key
    }

    public static func parseSpectacleBinding(_ binding: String) -> (keyCode: Int, modifierFlags: Int, keyDisplay: String)? {
        let parts = binding
            .lowercased()
            .split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let keyToken = parts.last else { return nil }

        var mods = 0
        for modToken in parts.dropLast() {
            switch modToken {
            case "alt", "option", "opt":
                mods |= nsOptionMask
            case "cmd", "command":
                mods |= nsCommandMask
            case "ctrl", "control":
                mods |= nsControlMask
            case "shift":
                mods |= nsShiftMask
            default:
                return nil
            }
        }
        guard mods != 0, let keyCode = spectacleKeyCodes[keyToken] else { return nil }
        let display = label(for: keyCode, fallback: keyToken)
        return (keyCode: keyCode, modifierFlags: mods, keyDisplay: display)
    }

    private static let spectacleKeyCodes: [String: Int] = {
        var map: [String: Int] = [
            "left": 123,
            "right": 124,
            "down": 125,
            "up": 126,
            "space": 49,
            "return": 36,
            "enter": 36,
            "tab": 48,
            "escape": 53,
            "esc": 53,
            "delete": 51,
            "backspace": 51,
            "grave": 50,
            "`": 50,
            "minus": 27,
            "-": 27,
            "equal": 24,
            "=": 24,
            "comma": 43,
            ",": 43,
            "period": 47,
            ".": 47,
            "slash": 44,
            "/": 44,
            "backslash": 42,
            "\\": 42,
            "semicolon": 41,
            ";": 41,
            "quote": 39,
            "'": 39,
            "leftbracket": 33,
            "[": 33,
            "rightbracket": 30,
            "]": 30
        ]
        for (code, label) in keyLabels {
            let lower = label.lowercased()
            if lower.count == 1 || lower.hasPrefix("f") {
                map[lower] = code
            }
        }
        return map
    }()

    private static let keyLabels: [Int: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
        23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "↩",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
        44: "/", 45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`",
        51: "⌫", 53: "⎋",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
        103: "F11", 109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]
}
