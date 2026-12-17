import Foundation

public struct WorkflowTrigger: Codable, Identifiable, Equatable, Sendable {
    public var id: String { keyword }
    public var keyword: String
    public var title: String
    public var subtitle: String
    public var script: String
    public var icon: String?
    public var actionURLTemplate: String?
    public var requireSpace: Bool
    public var debounceMs: Int?
    public var preserveOrder: Bool

    public init(
        keyword: String,
        title: String,
        subtitle: String = "",
        script: String,
        icon: String? = nil,
        actionURLTemplate: String? = nil,
        requireSpace: Bool = false,
        debounceMs: Int? = nil,
        preserveOrder: Bool = false
    ) {
        self.keyword = keyword
        self.title = title
        self.subtitle = subtitle
        self.script = script
        self.icon = icon
        self.actionURLTemplate = actionURLTemplate
        self.requireSpace = requireSpace
        self.debounceMs = debounceMs
        self.preserveOrder = preserveOrder
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.keyword = try container.decode(String.self, forKey: .keyword)
        self.title = try container.decode(String.self, forKey: .title)
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.script = try container.decode(String.self, forKey: .script)
        self.icon = try container.decodeIfPresent(String.self, forKey: .icon)
        self.actionURLTemplate = try container.decodeIfPresent(String.self, forKey: .actionURLTemplate)
        self.requireSpace = try container.decodeIfPresent(Bool.self, forKey: .requireSpace) ?? false
        self.debounceMs = try container.decodeIfPresent(Int.self, forKey: .debounceMs)
        self.preserveOrder = try container.decodeIfPresent(Bool.self, forKey: .preserveOrder) ?? false
    }
}

public struct WorkflowManifest: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var version: String
    public var description: String
    public var icon: String
    public var enabled: Bool
    public var env: [String: String]
    public var triggers: [WorkflowTrigger]

    public init(
        id: String,
        name: String,
        version: String = "0.1.0",
        description: String = "",
        icon: String = "puzzlepiece.extension.fill",
        enabled: Bool = true,
        env: [String: String] = [:],
        triggers: [WorkflowTrigger] = []
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.description = description
        self.icon = icon
        self.enabled = enabled
        self.env = env
        self.triggers = triggers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.version = try container.decodeIfPresent(String.self, forKey: .version) ?? "0.1.0"
        self.description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        self.icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? "puzzlepiece.extension.fill"
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.env = try container.decodeIfPresent([String: String].self, forKey: .env) ?? [:]
        self.triggers = try container.decodeIfPresent([WorkflowTrigger].self, forKey: .triggers) ?? []
    }
}

public struct LoadedWorkflow: Identifiable, Equatable, Sendable {
    public var id: String { manifest.id }
    public var directoryURL: URL
    public var manifest: WorkflowManifest

    public init(directoryURL: URL, manifest: WorkflowManifest) {
        self.directoryURL = directoryURL
        self.manifest = manifest
    }
}
