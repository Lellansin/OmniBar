import Foundation

public struct KeyRemapMatch: Equatable, Sendable {
    public let rule: KeyRemapRule
    public let toKeyCode: UInt16
    public let outCGFlags: UInt64

    public init(rule: KeyRemapRule, toKeyCode: UInt16, outCGFlags: UInt64) {
        self.rule = rule
        self.toKeyCode = toKeyCode
        self.outCGFlags = outCGFlags
    }
}

public struct HIDMappingPair: Equatable, Sendable {
    public let src: UInt64
    public let dst: UInt64

    public init(src: UInt64, dst: UInt64) {
        self.src = src
        self.dst = dst
    }
}

public struct HIDDevicePayload: Equatable, Sendable {
    public let vendorID: Int
    public let productID: Int
    public let pairs: [HIDMappingPair]

    public init(vendorID: Int, productID: Int, pairs: [HIDMappingPair]) {
        self.vendorID = vendorID
        self.productID = productID
        self.pairs = pairs
    }
}

public struct HIDMappingPlan: Equatable, Sendable {
    public let global: [HIDMappingPair]
    public let perDevice: [HIDDevicePayload]

    public init(global: [HIDMappingPair], perDevice: [HIDDevicePayload]) {
        self.global = global
        self.perDevice = perDevice
    }
}

public enum KeyRemapperEngine {
    // CGEventFlags raw masks
    public static let maskAlphaShift: UInt64 = 0x0001_0000
    public static let maskShift: UInt64 = 0x0002_0000
    public static let maskControl: UInt64 = 0x0004_0000
    public static let maskAlternate: UInt64 = 0x0008_0000
    public static let maskCommand: UInt64 = 0x0010_0000
    public static let maskNumericPad: UInt64 = 0x0020_0000
    public static let maskSecondaryFn: UInt64 = 0x0080_0000

    // Device-dependent modifier masks (IOLLEvent.h)
    public static let deviceLeftControl: UInt64 = 0x0000_0001
    public static let deviceLeftShift: UInt64 = 0x0000_0002
    public static let deviceRightShift: UInt64 = 0x0000_0004
    public static let deviceLeftCommand: UInt64 = 0x0000_0008
    public static let deviceRightCommand: UInt64 = 0x0000_0010
    public static let deviceLeftOption: UInt64 = 0x0000_0020
    public static let deviceRightOption: UInt64 = 0x0000_0040
    public static let deviceRightControl: UInt64 = 0x0000_2000

    private static let allPrimaryModifierFamilies: UInt64 =
        maskShift | maskControl | maskAlternate | maskCommand
        | deviceLeftControl | deviceRightControl
        | deviceLeftShift | deviceRightShift
        | deviceLeftOption | deviceRightOption
        | deviceLeftCommand | deviceRightCommand

    public static func hidUsage(forKeyName name: String) -> UInt64? {
        hidUsageTable[normalizeKeyName(name)]
    }

    public static func virtualKeyCode(forKeyName name: String) -> UInt16? {
        virtualKeyCodeTable[normalizeKeyName(name)]
    }

    public static var supportedVirtualKeyNames: [String] {
        [
            "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m",
            "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z",
            "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
            "left_arrow", "right_arrow", "up_arrow", "down_arrow",
            "delete_or_backspace", "delete_forward", "return_or_enter", "tab", "spacebar", "escape",
            "home", "end", "page_up", "page_down",
            "hyphen", "equal_sign", "open_bracket", "close_bracket", "backslash",
            "semicolon", "quote", "grave_accent_and_tilde", "comma", "period", "slash",
            "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12"
        ]
    }

    public static var supportedHIDKeyNames: [String] {
        [
            "caps_lock",
            "left_control", "right_control",
            "left_option", "right_option",
            "left_command", "right_command",
            "left_shift", "right_shift",
            "escape", "grave_accent_and_tilde", "tab", "delete_or_backspace", "delete_forward",
            "return_or_enter", "spacebar",
            "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12",
            "volume_increment", "volume_decrement", "mute", "play_or_pause"
        ] + supportedVirtualKeyNames.filter {
            !["escape", "grave_accent_and_tilde", "tab", "delete_or_backspace", "delete_forward",
              "return_or_enter", "spacebar", "f1", "f2", "f3", "f4", "f5", "f6",
              "f7", "f8", "f9", "f10", "f11", "f12"].contains($0)
        }
    }

    public static func displayKeyName(_ keyName: String) -> String {
        switch normalizeKeyName(keyName) {
        case "left_arrow": return "←"
        case "right_arrow": return "→"
        case "up_arrow": return "↑"
        case "down_arrow": return "↓"
        case "delete_forward": return "⌦"
        case "delete_or_backspace": return "⌫"
        case "return_or_enter": return "↩"
        case "tab": return "⇥"
        case "spacebar": return "Space"
        case "escape": return "Esc"
        case "caps_lock": return "Caps Lock"
        case "left_control": return "Left Ctrl"
        case "right_control": return "Right Ctrl"
        case "left_command": return "Left ⌘"
        case "right_command": return "Right ⌘"
        case "left_option": return "Left ⌥"
        case "right_option": return "Right ⌥"
        case "left_shift": return "Left ⇧"
        case "right_shift": return "Right ⇧"
        case "grave_accent_and_tilde": return "`"
        case "hyphen": return "-"
        case "equal_sign": return "="
        case "open_bracket": return "["
        case "close_bracket": return "]"
        case "backslash": return "\\"
        case "semicolon": return ";"
        case "quote": return "'"
        case "comma": return ","
        case "period": return "."
        case "slash": return "/"
        case "home": return "Home"
        case "end": return "End"
        case "page_up": return "PgUp"
        case "page_down": return "PgDn"
        case "volume_increment": return "Vol +"
        case "volume_decrement": return "Vol -"
        case "mute": return "Mute"
        case "play_or_pause": return "Play/Pause"
        default:
            let trimmed = keyName.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.count == 1 ? trimmed.uppercased() : trimmed
        }
    }

    public static func buildHIDPlan(from mappings: [HIDKeyMapping]) -> HIDMappingPlan {
        var globalBySrc: [UInt64: UInt64] = [:]
        var globalOrder: [UInt64] = []

        struct DeviceKey: Hashable {
            let vendorID: Int
            let productID: Int
        }
        var deviceMaps: [DeviceKey: ([UInt64: UInt64], [UInt64])] = [:]

        for mapping in mappings where mapping.enabled {
            let fromNorm = normalizeKeyName(mapping.fromKey)
            let toNorm = normalizeKeyName(mapping.toKey)
            guard !fromNorm.isEmpty, fromNorm != toNorm,
                  let src = hidUsage(forKeyName: fromNorm),
                  let dst = hidUsage(forKeyName: toNorm)
            else {
                continue
            }

            if let vid = mapping.vendorID, let pid = mapping.productID {
                let key = DeviceKey(vendorID: vid, productID: pid)
                var (dict, order) = deviceMaps[key] ?? ([:], [])
                if dict[src] == nil {
                    order.append(src)
                }
                dict[src] = dst
                deviceMaps[key] = (dict, order)
            } else {
                if globalBySrc[src] == nil {
                    globalOrder.append(src)
                }
                globalBySrc[src] = dst
            }
        }

        let globalPairs = globalOrder.compactMap { src in
            globalBySrc[src].map { HIDMappingPair(src: src, dst: $0) }
        }

        let sortedDeviceKeys = deviceMaps.keys.sorted { lhs, rhs in
            if lhs.vendorID != rhs.vendorID { return lhs.vendorID < rhs.vendorID }
            return lhs.productID < rhs.productID
        }

        var devicePayloads: [HIDDevicePayload] = []
        for devKey in sortedDeviceKeys {
            guard let (devDict, devOrder) = deviceMaps[devKey] else { continue }
            var mergedDict = globalBySrc
            var mergedOrder = globalOrder
            for src in devOrder {
                if mergedDict[src] == nil {
                    mergedOrder.append(src)
                }
                mergedDict[src] = devDict[src]
            }
            let pairs = mergedOrder.compactMap { src in
                mergedDict[src].map { HIDMappingPair(src: src, dst: $0) }
            }
            if !pairs.isEmpty {
                devicePayloads.append(
                    HIDDevicePayload(
                        vendorID: devKey.vendorID,
                        productID: devKey.productID,
                        pairs: pairs
                    )
                )
            }
        }

        return HIDMappingPlan(global: globalPairs, perDevice: devicePayloads)
    }

    public static func matchComplexRule(
        keyCode: UInt16,
        rawCGFlags: UInt64,
        frontmostBundleID: String?,
        rules: [KeyRemapRule]
    ) -> KeyRemapMatch? {
        for rule in rules where rule.enabled {
            guard let expectedFrom = virtualKeyCode(forKeyName: rule.fromKey),
                  expectedFrom == keyCode,
                  let targetTo = virtualKeyCode(forKeyName: rule.toKey)
            else {
                continue
            }

            if !matchesBundleCondition(
                frontmostBundleID: frontmostBundleID,
                patterns: rule.bundleIDPatterns,
                negate: rule.negateBundleIDPatterns
            ) {
                continue
            }

            guard matchesMandatoryModifiers(rawCGFlags: rawCGFlags, mandatory: rule.mandatoryModifiers) else {
                continue
            }

            if !rule.optionalAnyModifier && hasUnexpectedExtraModifiers(rawCGFlags: rawCGFlags, mandatory: rule.mandatoryModifiers) {
                continue
            }

            let outFlags = computeOutputFlags(
                rawCGFlags: rawCGFlags,
                rule: rule,
                toKeyCode: targetTo
            )
            return KeyRemapMatch(rule: rule, toKeyCode: targetTo, outCGFlags: outFlags)
        }
        return nil
    }

    private static func matchesBundleCondition(
        frontmostBundleID: String?,
        patterns: [String],
        negate: Bool
    ) -> Bool {
        let nonEmpty = patterns
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else {
            return true
        }

        let target = frontmostBundleID ?? ""
        let matched = nonEmpty.contains { pattern in
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(target.startIndex..<target.endIndex, in: target)
                return regex.firstMatch(in: target, options: [], range: range) != nil
            }
            return target.caseInsensitiveCompare(pattern) == .orderedSame
        }
        return negate ? !matched : matched
    }

    private static func matchesMandatoryModifiers(
        rawCGFlags: UInt64,
        mandatory: [KeyModifierToken]
    ) -> Bool {
        for mod in mandatory {
            switch mod {
            case .command:
                if (rawCGFlags & maskCommand) == 0 { return false }
            case .leftCommand:
                if (rawCGFlags & maskCommand) == 0 || (rawCGFlags & deviceLeftCommand) == 0 { return false }
            case .rightCommand:
                if (rawCGFlags & maskCommand) == 0 || (rawCGFlags & deviceRightCommand) == 0 { return false }
            case .option:
                if (rawCGFlags & maskAlternate) == 0 { return false }
            case .leftOption:
                if (rawCGFlags & maskAlternate) == 0 || (rawCGFlags & deviceLeftOption) == 0 { return false }
            case .rightOption:
                if (rawCGFlags & maskAlternate) == 0 || (rawCGFlags & deviceRightOption) == 0 { return false }
            case .control:
                if (rawCGFlags & maskControl) == 0 { return false }
            case .leftControl:
                if (rawCGFlags & maskControl) == 0 || (rawCGFlags & deviceLeftControl) == 0 { return false }
            case .rightControl:
                if (rawCGFlags & maskControl) == 0 || (rawCGFlags & deviceRightControl) == 0 { return false }
            case .shift:
                if (rawCGFlags & maskShift) == 0 { return false }
            case .leftShift:
                if (rawCGFlags & maskShift) == 0 || (rawCGFlags & deviceLeftShift) == 0 { return false }
            case .rightShift:
                if (rawCGFlags & maskShift) == 0 || (rawCGFlags & deviceRightShift) == 0 { return false }
            case .capsLock:
                if (rawCGFlags & maskAlphaShift) == 0 { return false }
            case .fn:
                if (rawCGFlags & maskSecondaryFn) == 0 { return false }
            }
        }
        return true
    }

    private static func hasUnexpectedExtraModifiers(
        rawCGFlags: UInt64,
        mandatory: [KeyModifierToken]
    ) -> Bool {
        var allowedFamilies: UInt64 = 0
        for mod in mandatory {
            switch mod {
            case .command, .leftCommand, .rightCommand: allowedFamilies |= maskCommand
            case .option, .leftOption, .rightOption: allowedFamilies |= maskAlternate
            case .control, .leftControl, .rightControl: allowedFamilies |= maskControl
            case .shift, .leftShift, .rightShift: allowedFamilies |= maskShift
            case .capsLock, .fn: break
            }
        }
        let activeFamilies = rawCGFlags & (maskCommand | maskAlternate | maskControl | maskShift)
        return (activeFamilies & ~allowedFamilies) != 0
    }

    private static func computeOutputFlags(
        rawCGFlags: UInt64,
        rule: KeyRemapRule,
        toKeyCode: UInt16
    ) -> UInt64 {
        var outFlags: UInt64
        if !rule.optionalAnyModifier {
            outFlags = rawCGFlags & ~allPrimaryModifierFamilies
        } else {
            outFlags = rawCGFlags
            for mod in rule.mandatoryModifiers {
                stripModifier(mod, from: &outFlags)
            }
        }

        for mod in rule.toModifiers {
            applyModifier(mod, to: &outFlags)
        }

        let arrowKeyCodes: Set<UInt16> = [123, 124, 125, 126]
        if arrowKeyCodes.contains(toKeyCode) {
            outFlags |= (maskNumericPad | maskSecondaryFn)
        } else if toKeyCode == 117 {
            outFlags |= maskSecondaryFn
            outFlags &= ~maskNumericPad
        } else {
            outFlags &= ~maskNumericPad
            if !rule.toModifiers.contains(.fn) {
                outFlags &= ~maskSecondaryFn
            }
        }

        return outFlags
    }

    private static func stripModifier(_ mod: KeyModifierToken, from flags: inout UInt64) {
        switch mod {
        case .command:
            flags &= ~(maskCommand | deviceLeftCommand | deviceRightCommand)
        case .leftCommand:
            flags &= ~deviceLeftCommand
            if (flags & deviceRightCommand) == 0 {
                flags &= ~maskCommand
            }
        case .rightCommand:
            flags &= ~deviceRightCommand
            if (flags & deviceLeftCommand) == 0 {
                flags &= ~maskCommand
            }
        case .option:
            flags &= ~(maskAlternate | deviceLeftOption | deviceRightOption)
        case .leftOption:
            flags &= ~deviceLeftOption
            if (flags & deviceRightOption) == 0 {
                flags &= ~maskAlternate
            }
        case .rightOption:
            flags &= ~deviceRightOption
            if (flags & deviceLeftOption) == 0 {
                flags &= ~maskAlternate
            }
        case .control:
            flags &= ~(maskControl | deviceLeftControl | deviceRightControl)
        case .leftControl:
            flags &= ~deviceLeftControl
            if (flags & deviceRightControl) == 0 {
                flags &= ~maskControl
            }
        case .rightControl:
            flags &= ~deviceRightControl
            if (flags & deviceLeftControl) == 0 {
                flags &= ~maskControl
            }
        case .shift:
            flags &= ~(maskShift | deviceLeftShift | deviceRightShift)
        case .leftShift:
            flags &= ~deviceLeftShift
            if (flags & deviceRightShift) == 0 {
                flags &= ~maskShift
            }
        case .rightShift:
            flags &= ~deviceRightShift
            if (flags & deviceLeftShift) == 0 {
                flags &= ~maskShift
            }
        case .capsLock:
            flags &= ~maskAlphaShift
        case .fn:
            flags &= ~maskSecondaryFn
        }
    }

    private static func applyModifier(_ mod: KeyModifierToken, to flags: inout UInt64) {
        switch mod {
        case .command, .leftCommand:
            flags |= (maskCommand | deviceLeftCommand)
        case .rightCommand:
            flags |= (maskCommand | deviceRightCommand)
        case .option, .leftOption:
            flags |= (maskAlternate | deviceLeftOption)
        case .rightOption:
            flags |= (maskAlternate | deviceRightOption)
        case .control, .leftControl:
            flags |= (maskControl | deviceLeftControl)
        case .rightControl:
            flags |= (maskControl | deviceRightControl)
        case .shift, .leftShift:
            flags |= (maskShift | deviceLeftShift)
        case .rightShift:
            flags |= (maskShift | deviceRightShift)
        case .capsLock:
            flags |= maskAlphaShift
        case .fn:
            flags |= maskSecondaryFn
        }
    }

    private static func normalizeKeyName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch trimmed {
        case "return": return "return_or_enter"
        case "enter": return "return_or_enter"
        case "esc": return "escape"
        case "backspace", "delete": return "delete_or_backspace"
        case "space": return "spacebar"
        case "left": return "left_arrow"
        case "right": return "right_arrow"
        case "up": return "up_arrow"
        case "down": return "down_arrow"
        default: return trimmed
        }
    }

    private static let virtualKeyCodeTable: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "equal_sign": 24,
        "9": 25, "7": 26, "hyphen": 27, "8": 28, "0": 29, "close_bracket": 30,
        "o": 31, "u": 32, "open_bracket": 33, "i": 34, "p": 35,
        "return_or_enter": 36, "l": 37, "j": 38, "quote": 39, "k": 40,
        "semicolon": 41, "backslash": 42, "comma": 43, "slash": 44, "n": 45, "m": 46,
        "period": 47, "tab": 48, "spacebar": 49, "grave_accent_and_tilde": 50,
        "delete_or_backspace": 51, "escape": 53,
        "right_command": 54, "left_command": 55, "left_shift": 56, "caps_lock": 57,
        "left_option": 58, "left_control": 59, "right_shift": 60, "right_option": 61,
        "right_control": 62, "fn": 63,
        "f17": 64, "f18": 79, "f19": 80, "f20": 90,
        "f5": 96, "f6": 97, "f7": 98, "f3": 99, "f8": 100, "f9": 101,
        "f11": 103, "f13": 105, "f16": 106, "f14": 107, "f10": 109, "f12": 111, "f15": 113,
        "home": 115, "page_up": 116, "delete_forward": 117, "f4": 118, "end": 119, "f2": 120,
        "page_down": 121, "f1": 122,
        "left_arrow": 123, "right_arrow": 124, "down_arrow": 125, "up_arrow": 126
    ]

    private static let hidUsageTable: [String: UInt64] = [
        // Keyboard/Keypad Page (0x07)
        "a": 0x700000004, "b": 0x700000005, "c": 0x700000006, "d": 0x700000007,
        "e": 0x700000008, "f": 0x700000009, "g": 0x70000000A, "h": 0x70000000B,
        "i": 0x70000000C, "j": 0x70000000D, "k": 0x70000000E, "l": 0x70000000F,
        "m": 0x700000010, "n": 0x700000011, "o": 0x700000012, "p": 0x700000013,
        "q": 0x700000014, "r": 0x700000015, "s": 0x700000016, "t": 0x700000017,
        "u": 0x700000018, "v": 0x700000019, "w": 0x70000001A, "x": 0x70000001B,
        "y": 0x70000001C, "z": 0x70000001D,
        "1": 0x70000001E, "2": 0x70000001F, "3": 0x700000020, "4": 0x700000021,
        "5": 0x700000022, "6": 0x700000023, "7": 0x700000024, "8": 0x700000025,
        "9": 0x700000026, "0": 0x700000027,
        "return_or_enter": 0x700000028, "escape": 0x700000029,
        "delete_or_backspace": 0x70000002A, "tab": 0x70000002B, "spacebar": 0x70000002C,
        "hyphen": 0x70000002D, "equal_sign": 0x70000002E,
        "open_bracket": 0x70000002F, "close_bracket": 0x700000030, "backslash": 0x700000031,
        "semicolon": 0x700000033, "quote": 0x700000034, "grave_accent_and_tilde": 0x700000035,
        "comma": 0x700000036, "period": 0x700000037, "slash": 0x700000038,
        "caps_lock": 0x700000039,
        "f1": 0x70000003A, "f2": 0x70000003B, "f3": 0x70000003C, "f4": 0x70000003D,
        "f5": 0x70000003E, "f6": 0x70000003F, "f7": 0x700000040, "f8": 0x700000041,
        "f9": 0x700000042, "f10": 0x700000043, "f11": 0x700000044, "f12": 0x700000045,
        "home": 0x70000004A, "page_up": 0x70000004B, "delete_forward": 0x70000004C,
        "end": 0x70000004D, "page_down": 0x70000004E,
        "right_arrow": 0x70000004F, "left_arrow": 0x700000050,
        "down_arrow": 0x700000051, "up_arrow": 0x700000052,
        "f13": 0x700000068, "f14": 0x700000069, "f15": 0x70000006A, "f16": 0x70000006B,
        "f17": 0x70000006C, "f18": 0x70000006D, "f19": 0x70000006E, "f20": 0x70000006F,
        "left_control": 0x7000000E0, "left_shift": 0x7000000E1,
        "left_option": 0x7000000E2, "left_command": 0x7000000E3,
        "right_control": 0x7000000E4, "right_shift": 0x7000000E5,
        "right_option": 0x7000000E6, "right_command": 0x7000000E7,
        // Consumer Page (0x0C)
        "play_or_pause": 0xC000000CD,
        "mute": 0xC000000E2,
        "volume_increment": 0xC000000E9,
        "volume_decrement": 0xC000000EA
    ]
}
