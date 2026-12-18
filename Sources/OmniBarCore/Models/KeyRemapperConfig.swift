import Foundation

public enum KeyModifierToken: String, Codable, Hashable, CaseIterable, Sendable {
    case command
    case leftCommand = "left_command"
    case rightCommand = "right_command"
    case option
    case leftOption = "left_option"
    case rightOption = "right_option"
    case control
    case leftControl = "left_control"
    case rightControl = "right_control"
    case shift
    case leftShift = "left_shift"
    case rightShift = "right_shift"
    case capsLock = "caps_lock"
    case fn

    public var displayLabel: String {
        switch self {
        case .command: return "⌘"
        case .leftCommand: return "L⌘"
        case .rightCommand: return "R⌘"
        case .option: return "⌥"
        case .leftOption: return "L⌥"
        case .rightOption: return "R⌥"
        case .control: return "⌃"
        case .leftControl: return "L⌃"
        case .rightControl: return "R⌃"
        case .shift: return "⇧"
        case .leftShift: return "L⇧"
        case .rightShift: return "R⇧"
        case .capsLock: return "⇪"
        case .fn: return "fn"
        }
    }

    public init?(karabinerName: String) {
        let normalized = karabinerName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch normalized {
        case "command", "gui": self = .command
        case "left_command", "left_gui": self = .leftCommand
        case "right_command", "right_gui": self = .rightCommand
        case "option", "alt": self = .option
        case "left_option", "left_alt": self = .leftOption
        case "right_option", "right_alt": self = .rightOption
        case "control", "ctrl": self = .control
        case "left_control", "left_ctrl": self = .leftControl
        case "right_control", "right_ctrl": self = .rightControl
        case "shift": self = .shift
        case "left_shift": self = .leftShift
        case "right_shift": self = .rightShift
        case "caps_lock": self = .capsLock
        case "fn": self = .fn
        default: return nil
        }
    }
}

public struct HIDKeyMapping: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var enabled: Bool
    public var fromKey: String
    public var toKey: String
    public var vendorID: Int?
    public var productID: Int?
    public var deviceLabel: String?

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        fromKey: String,
        toKey: String,
        vendorID: Int? = nil,
        productID: Int? = nil,
        deviceLabel: String? = nil
    ) {
        self.id = id
        self.enabled = enabled
        self.fromKey = fromKey
        self.toKey = toKey
        self.vendorID = vendorID
        self.productID = productID
        self.deviceLabel = deviceLabel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.fromKey = try container.decode(String.self, forKey: .fromKey)
        self.toKey = try container.decode(String.self, forKey: .toKey)
        self.vendorID = try container.decodeIfPresent(Int.self, forKey: .vendorID)
        self.productID = try container.decodeIfPresent(Int.self, forKey: .productID)
        self.deviceLabel = try container.decodeIfPresent(String.self, forKey: .deviceLabel)
    }
}

public struct KeyRemapRule: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var enabled: Bool
    public var name: String
    public var fromKey: String
    public var mandatoryModifiers: [KeyModifierToken]
    public var optionalAnyModifier: Bool
    public var toKey: String
    public var toModifiers: [KeyModifierToken]
    public var bundleIDPatterns: [String]
    public var negateBundleIDPatterns: Bool

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        name: String,
        fromKey: String,
        mandatoryModifiers: [KeyModifierToken] = [],
        optionalAnyModifier: Bool = true,
        toKey: String,
        toModifiers: [KeyModifierToken] = [],
        bundleIDPatterns: [String] = [],
        negateBundleIDPatterns: Bool = false
    ) {
        self.id = id
        self.enabled = enabled
        self.name = name
        self.fromKey = fromKey
        self.mandatoryModifiers = mandatoryModifiers
        self.optionalAnyModifier = optionalAnyModifier
        self.toKey = toKey
        self.toModifiers = toModifiers
        self.bundleIDPatterns = bundleIDPatterns
        self.negateBundleIDPatterns = negateBundleIDPatterns
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.fromKey = try container.decode(String.self, forKey: .fromKey)
        self.mandatoryModifiers = try container.decodeIfPresent([KeyModifierToken].self, forKey: .mandatoryModifiers) ?? []
        self.optionalAnyModifier = try container.decodeIfPresent(Bool.self, forKey: .optionalAnyModifier) ?? true
        self.toKey = try container.decode(String.self, forKey: .toKey)
        self.toModifiers = try container.decodeIfPresent([KeyModifierToken].self, forKey: .toModifiers) ?? []
        self.bundleIDPatterns = try container.decodeIfPresent([String].self, forKey: .bundleIDPatterns) ?? []
        self.negateBundleIDPatterns = try container.decodeIfPresent(Bool.self, forKey: .negateBundleIDPatterns) ?? false
    }
}

public struct KeyRemapperConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var hidMappings: [HIDKeyMapping]
    public var complexRules: [KeyRemapRule]

    public init(
        enabled: Bool = false,
        hidMappings: [HIDKeyMapping] = [],
        complexRules: [KeyRemapRule] = []
    ) {
        self.enabled = enabled
        self.hidMappings = hidMappings
        self.complexRules = complexRules
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        self.hidMappings = try container.decodeIfPresent([HIDKeyMapping].self, forKey: .hidMappings) ?? []
        self.complexRules = try container.decodeIfPresent([KeyRemapRule].self, forKey: .complexRules) ?? []
    }
}
