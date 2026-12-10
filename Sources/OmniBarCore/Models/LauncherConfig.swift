import Foundation

public enum CustomCommandKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case url
    case shell
    case openPath
    case scriptFilter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .url: return "Open URL"
        case .shell: return "Shell Command"
        case .openPath: return "Open File / Folder"
        case .scriptFilter: return "Script Filter"
        }
    }

    public var defaultIconName: String {
        switch self {
        case .url: return "globe"
        case .shell: return "terminal"
        case .openPath: return "folder"
        case .scriptFilter: return "sparkle.magnifyingglass"
        }
    }
}

public struct CustomCommand: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var keyword: String
    public var subtitle: String
    public var kind: CustomCommandKind
    public var payload: String
    public var actionURLTemplate: String?
    public var iconName: String
    public var copyOutputToClipboard: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        keyword: String,
        subtitle: String = "",
        kind: CustomCommandKind,
        payload: String,
        actionURLTemplate: String? = nil,
        iconName: String? = nil,
        copyOutputToClipboard: Bool = true
    ) {
        self.id = id
        self.title = title
        self.keyword = keyword
        self.subtitle = subtitle
        self.kind = kind
        self.payload = payload
        self.actionURLTemplate = actionURLTemplate
        self.iconName = iconName ?? kind.defaultIconName
        self.copyOutputToClipboard = copyOutputToClipboard
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try container.decode(String.self, forKey: .title)
        self.keyword = try container.decodeIfPresent(String.self, forKey: .keyword) ?? ""
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.kind = try container.decode(CustomCommandKind.self, forKey: .kind)
        self.payload = try container.decode(String.self, forKey: .payload)
        self.actionURLTemplate = try container.decodeIfPresent(String.self, forKey: .actionURLTemplate)
        self.iconName = try container.decodeIfPresent(String.self, forKey: .iconName) ?? kind.defaultIconName
        self.copyOutputToClipboard = try container.decodeIfPresent(Bool.self, forKey: .copyOutputToClipboard) ?? true
    }
}

public struct LauncherConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var toggleKeyCode: Int?
    public var toggleModifierFlags: Int?
    public var toggleKeyDisplay: String?
    public var maxResults: Int
    public var customCommands: [CustomCommand]

    public static var defaultCommands: [CustomCommand] {
        [
            CustomCommand(
                title: "Google Search",
                keyword: "g",
                subtitle: "Search Google in default browser",
                kind: .url,
                payload: "https://www.google.com/search?q={query}",
                iconName: "magnifyingglass",
                copyOutputToClipboard: false
            ),
            CustomCommand(
                title: "GitHub Search",
                keyword: "gh",
                subtitle: "Search repositories on GitHub",
                kind: .url,
                payload: "https://github.com/search?q={query}",
                iconName: "chevron.left.forwardslash.chevron.right",
                copyOutputToClipboard: false
            ),
            CustomCommand(
                title: "Copy Local IP",
                keyword: "ip",
                subtitle: "Copy active LAN IPv4 address",
                kind: .shell,
                payload: "ipconfig getifaddr en0 || ipconfig getifaddr en1",
                iconName: "network",
                copyOutputToClipboard: true
            ),
            CustomCommand(
                title: "Generate UUID",
                keyword: "uuid",
                subtitle: "Generate lowercase UUID and copy",
                kind: .shell,
                payload: "uuidgen | tr '[:upper:]' '[:lower:]'",
                iconName: "number",
                copyOutputToClipboard: true
            ),
            CustomCommand(
                title: "Open Downloads",
                keyword: "downloads",
                subtitle: "Reveal ~/Downloads in Finder",
                kind: .openPath,
                payload: "~/Downloads",
                iconName: "arrow.down.circle",
                copyOutputToClipboard: false
            )
        ]
    }

    public init(
        enabled: Bool = true,
        toggleKeyCode: Int? = 49,
        toggleModifierFlags: Int? = KeyCodeMap.nsCommandMask,
        toggleKeyDisplay: String? = "Space",
        maxResults: Int = 10,
        customCommands: [CustomCommand] = LauncherConfig.defaultCommands
    ) {
        self.enabled = enabled
        self.toggleKeyCode = toggleKeyCode
        self.toggleModifierFlags = toggleModifierFlags
        self.toggleKeyDisplay = toggleKeyDisplay
        self.maxResults = maxResults
        self.customCommands = customCommands
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.toggleKeyCode = try container.decodeIfPresent(Int.self, forKey: .toggleKeyCode) ?? 49
        self.toggleModifierFlags = try container.decodeIfPresent(Int.self, forKey: .toggleModifierFlags) ?? KeyCodeMap.nsCommandMask
        self.toggleKeyDisplay = try container.decodeIfPresent(String.self, forKey: .toggleKeyDisplay) ?? "Space"
        self.maxResults = try container.decodeIfPresent(Int.self, forKey: .maxResults) ?? 10
        self.customCommands = try container.decodeIfPresent([CustomCommand].self, forKey: .customCommands) ?? LauncherConfig.defaultCommands
    }

    public var formattedShortcut: String {
        KeyCodeMap.formatShortcut(keyCode: toggleKeyCode, modifierFlags: toggleModifierFlags, keyDisplay: toggleKeyDisplay)
    }
}
