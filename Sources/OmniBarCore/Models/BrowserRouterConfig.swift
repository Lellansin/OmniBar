import Foundation

public struct URLRewriteRule: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var hostPatterns: [String]
    public var pathPrefix: String?
    public var replaceScheme: String?
    public var replaceHost: String?

    public init(
        id: UUID = UUID(),
        name: String,
        enabled: Bool = true,
        hostPatterns: [String] = [],
        pathPrefix: String? = nil,
        replaceScheme: String? = nil,
        replaceHost: String? = nil
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.hostPatterns = hostPatterns
        self.pathPrefix = pathPrefix
        self.replaceScheme = replaceScheme
        self.replaceHost = replaceHost
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Rewrite Rule"
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.hostPatterns = try container.decodeIfPresent([String].self, forKey: .hostPatterns) ?? []
        self.pathPrefix = try container.decodeIfPresent(String.self, forKey: .pathPrefix)
        self.replaceScheme = try container.decodeIfPresent(String.self, forKey: .replaceScheme)
        self.replaceHost = try container.decodeIfPresent(String.self, forKey: .replaceHost)
    }
}

public struct BrowserRouteRule: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var enabled: Bool
    public var schemes: [String]
    public var hostPatterns: [String]
    public var browserName: String
    public var browserBundleID: String?
    public var browserPath: String?
    public var profileDirectory: String?
    public var profileDisplayName: String?

    public init(
        id: UUID = UUID(),
        name: String,
        enabled: Bool = true,
        schemes: [String] = [],
        hostPatterns: [String] = [],
        browserName: String,
        browserBundleID: String? = nil,
        browserPath: String? = nil,
        profileDirectory: String? = nil,
        profileDisplayName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.schemes = schemes
        self.hostPatterns = hostPatterns
        self.browserName = browserName
        self.browserBundleID = browserBundleID
        self.browserPath = browserPath
        self.profileDirectory = profileDirectory
        self.profileDisplayName = profileDisplayName
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Route Rule"
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.schemes = try container.decodeIfPresent([String].self, forKey: .schemes) ?? []
        self.hostPatterns = try container.decodeIfPresent([String].self, forKey: .hostPatterns) ?? []
        self.browserName = try container.decodeIfPresent(String.self, forKey: .browserName) ?? "Google Chrome"
        self.browserBundleID = try container.decodeIfPresent(String.self, forKey: .browserBundleID)
        self.browserPath = try container.decodeIfPresent(String.self, forKey: .browserPath)
        self.profileDirectory = try container.decodeIfPresent(String.self, forKey: .profileDirectory)
        self.profileDisplayName = try container.decodeIfPresent(String.self, forKey: .profileDisplayName)
    }
}

public struct BrowserRouterConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var defaultBrowserName: String
    public var defaultBrowserBundleID: String?
    public var defaultBrowserPath: String?
    public var defaultProfileDirectory: String?
    public var reuseExistingChromeTab: Bool
    public var rewrites: [URLRewriteRule]
    public var rules: [BrowserRouteRule]

    public init(
        enabled: Bool = true,
        defaultBrowserName: String = "Google Chrome",
        defaultBrowserBundleID: String? = "com.google.Chrome",
        defaultBrowserPath: String? = "/Applications/Google Chrome.app",
        defaultProfileDirectory: String? = nil,
        reuseExistingChromeTab: Bool = true,
        rewrites: [URLRewriteRule] = [],
        rules: [BrowserRouteRule] = []
    ) {
        self.enabled = enabled
        self.defaultBrowserName = defaultBrowserName
        self.defaultBrowserBundleID = defaultBrowserBundleID
        self.defaultBrowserPath = defaultBrowserPath
        self.defaultProfileDirectory = defaultProfileDirectory
        self.reuseExistingChromeTab = reuseExistingChromeTab
        self.rewrites = rewrites
        self.rules = rules
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.defaultBrowserName = try container.decodeIfPresent(String.self, forKey: .defaultBrowserName) ?? "Google Chrome"
        self.defaultBrowserBundleID = try container.decodeIfPresent(String.self, forKey: .defaultBrowserBundleID) ?? "com.google.Chrome"
        self.defaultBrowserPath = try container.decodeIfPresent(String.self, forKey: .defaultBrowserPath) ?? "/Applications/Google Chrome.app"
        self.defaultProfileDirectory = try container.decodeIfPresent(String.self, forKey: .defaultProfileDirectory)
        self.reuseExistingChromeTab = try container.decodeIfPresent(Bool.self, forKey: .reuseExistingChromeTab) ?? true
        self.rewrites = try container.decodeIfPresent([URLRewriteRule].self, forKey: .rewrites) ?? []
        self.rules = try container.decodeIfPresent([BrowserRouteRule].self, forKey: .rules) ?? []
    }
}
