import Foundation

public struct ConfigStore: Sendable {
    public let configURL: URL

    public init(configURL: URL? = nil) {
        if let configURL {
            self.configURL = configURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.configURL = appSupport
                .appendingPathComponent("OmniBar", isDirectory: true)
                .appendingPathComponent("config.json")
        }
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: configURL.path)
    }

    public func load() throws -> OmniBarConfig {
        let data = try Data(contentsOf: configURL)
        return try JSONDecoder().decode(OmniBarConfig.self, from: data)
    }

    public func save(_ config: OmniBarConfig) throws {
        let directory = configURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: configURL, options: .atomic)
    }
}
