import Foundation

public struct VanillaImportResult: Sendable, Equatable {
    public let togglePreferredPosition: Double?
    public let separatorPreferredPosition: Double?
    public let visibleCC: Bool?

    public init(
        togglePreferredPosition: Double?,
        separatorPreferredPosition: Double?,
        visibleCC: Bool?
    ) {
        self.togglePreferredPosition = togglePreferredPosition
        self.separatorPreferredPosition = separatorPreferredPosition
        self.visibleCC = visibleCC
    }
}

public enum VanillaImporterError: Error, LocalizedError {
    case plistNotFound(String)
    case invalidPlist(String)

    public var errorDescription: String? {
        switch self {
        case .plistNotFound(let path):
            return "Vanilla preferences not found at \(path)"
        case .invalidPlist(let path):
            return "Invalid Vanilla preferences plist at \(path)"
        }
    }
}

public struct VanillaImporter: Sendable {
    public let plistURL: URL

    public init(
        plistURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/net.matthewpalmer.Vanilla.plist")
    ) {
        self.plistURL = plistURL
    }

    public func importConfiguration() throws -> VanillaImportResult {
        guard FileManager.default.fileExists(atPath: plistURL.path) else {
            throw VanillaImporterError.plistNotFound(plistURL.path)
        }
        let data = try Data(contentsOf: plistURL)
        guard let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw VanillaImporterError.invalidPlist(plistURL.path)
        }

        let togglePos = (dict["NSStatusItem Preferred Position vanilla_s1"] as? NSNumber)?.doubleValue
        let sepPos = (dict["NSStatusItem Preferred Position vanilla_s2"] as? NSNumber)?.doubleValue
        let visibleCC = (dict["NSStatusItem VisibleCC vanilla_s2"] as? NSNumber)?.boolValue

        return VanillaImportResult(
            togglePreferredPosition: togglePos,
            separatorPreferredPosition: sepPos,
            visibleCC: visibleCC
        )
    }
}
