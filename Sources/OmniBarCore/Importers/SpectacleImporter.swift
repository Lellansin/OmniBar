import Foundation

public struct SpectacleImportResult: Sendable, Equatable {
    public let shortcuts: [WindowShortcut]
    public let boundCount: Int
    public let unboundCount: Int

    public init(shortcuts: [WindowShortcut], boundCount: Int, unboundCount: Int) {
        self.shortcuts = shortcuts
        self.boundCount = boundCount
        self.unboundCount = unboundCount
    }
}

public enum SpectacleImporterError: Error, LocalizedError {
    case fileNotFound(String)
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return "Spectacle shortcuts file not found at \(path)"
        case .invalidJSON(let path):
            return "Invalid Spectacle shortcuts JSON at \(path)"
        }
    }
}

public struct SpectacleImporter: Sendable {
    private struct RawSpectacleShortcut: Decodable {
        let shortcut_name: String
        let shortcut_key_binding: String?
    }

    public let shortcutsURL: URL

    public init(
        shortcutsURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Spectacle/Shortcuts.json")
    ) {
        self.shortcutsURL = shortcutsURL
    }

    public func importConfiguration() throws -> SpectacleImportResult {
        guard FileManager.default.fileExists(atPath: shortcutsURL.path) else {
            throw SpectacleImporterError.fileNotFound(shortcutsURL.path)
        }

        let data = try Data(contentsOf: shortcutsURL)
        let rawEntries: [RawSpectacleShortcut]
        do {
            rawEntries = try JSONDecoder().decode([RawSpectacleShortcut].self, from: data)
        } catch {
            throw SpectacleImporterError.invalidJSON(shortcutsURL.path)
        }

        var byAction: [WindowAction: WindowShortcut] = [:]
        for entry in rawEntries {
            guard let action = WindowAction(rawValue: entry.shortcut_name) else { continue }
            if let binding = entry.shortcut_key_binding,
               let parsed = KeyCodeMap.parseSpectacleBinding(binding) {
                byAction[action] = WindowShortcut(
                    action: action,
                    keyCode: parsed.keyCode,
                    modifierFlags: parsed.modifierFlags,
                    keyDisplay: parsed.keyDisplay
                )
            } else {
                byAction[action] = WindowShortcut(action: action)
            }
        }

        let ordered = WindowAction.allCases.map { action in
            byAction[action] ?? WindowShortcut(action: action)
        }
        let boundCount = ordered.filter(\.isBound).count
        let unboundCount = ordered.count - boundCount

        return SpectacleImportResult(
            shortcuts: ordered,
            boundCount: boundCount,
            unboundCount: unboundCount
        )
    }
}
