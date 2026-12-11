import Foundation

public struct ClipboardConfig: Codable, Equatable, Sendable {
    public static var defaultIgnoredBundleIDs: [String] {
        [
            "com.1password.1password",
            "com.agilebits.onepassword7",
            "com.bitwarden.desktop",
            "com.apple.keychainaccess"
        ]
    }

    public var enabled: Bool
    public var toggleKeyCode: Int?
    public var toggleModifierFlags: Int?
    public var toggleKeyDisplay: String?
    public var maxItems: Int
    public var autoPaste: Bool
    public var ignoreConcealed: Bool
    public var ignoredBundleIDs: [String]

    public init(
        enabled: Bool = true,
        toggleKeyCode: Int? = 8,
        toggleModifierFlags: Int? = KeyCodeMap.nsCommandMask | KeyCodeMap.nsShiftMask,
        toggleKeyDisplay: String? = "C",
        maxItems: Int = 200,
        autoPaste: Bool = true,
        ignoreConcealed: Bool = true,
        ignoredBundleIDs: [String] = ClipboardConfig.defaultIgnoredBundleIDs
    ) {
        self.enabled = enabled
        self.toggleKeyCode = toggleKeyCode
        self.toggleModifierFlags = toggleModifierFlags
        self.toggleKeyDisplay = toggleKeyDisplay
        self.maxItems = max(10, maxItems)
        self.autoPaste = autoPaste
        self.ignoreConcealed = ignoreConcealed
        self.ignoredBundleIDs = ignoredBundleIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.toggleKeyCode = try container.decodeIfPresent(Int.self, forKey: .toggleKeyCode) ?? 8
        self.toggleModifierFlags = try container.decodeIfPresent(Int.self, forKey: .toggleModifierFlags)
            ?? (KeyCodeMap.nsCommandMask | KeyCodeMap.nsShiftMask)
        self.toggleKeyDisplay = try container.decodeIfPresent(String.self, forKey: .toggleKeyDisplay) ?? "C"
        self.maxItems = max(10, try container.decodeIfPresent(Int.self, forKey: .maxItems) ?? 200)
        self.autoPaste = try container.decodeIfPresent(Bool.self, forKey: .autoPaste) ?? true
        self.ignoreConcealed = try container.decodeIfPresent(Bool.self, forKey: .ignoreConcealed) ?? true
        self.ignoredBundleIDs = try container.decodeIfPresent([String].self, forKey: .ignoredBundleIDs)
            ?? ClipboardConfig.defaultIgnoredBundleIDs
    }

    public var formattedShortcut: String {
        KeyCodeMap.formatShortcut(
            keyCode: toggleKeyCode,
            modifierFlags: toggleModifierFlags,
            keyDisplay: toggleKeyDisplay
        )
    }
}
