import Foundation

public struct ChromeProfile: Codable, Identifiable, Equatable, Sendable {
    public var id: String { directory }
    public let directory: String
    public let name: String
    public let gaiaGivenName: String?
    public let gaiaName: String?

    public init(
        directory: String,
        name: String,
        gaiaGivenName: String? = nil,
        gaiaName: String? = nil
    ) {
        self.directory = directory
        self.name = name
        self.gaiaGivenName = gaiaGivenName
        self.gaiaName = gaiaName
    }

    /// Ordered menu titles matching Chromium's macOS "Profiles" menu items.
    public var menuCandidates: [String] {
        var candidates: [String] = []

        func appendUnique(_ value: String?) {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty else {
                return
            }
            if !candidates.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                candidates.append(trimmed)
            }
        }

        if let given = gaiaGivenName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !given.isEmpty,
           given.caseInsensitiveCompare(name) != .orderedSame {
            appendUnique("\(given) (\(name))")
        }

        appendUnique(name)

        if let full = gaiaName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !full.isEmpty,
           full.caseInsensitiveCompare(name) != .orderedSame {
            appendUnique("\(full) (\(name))")
        }

        return candidates
    }
}

public enum ChromeProfileReader {
    public static var defaultLocalStateURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/Local State", isDirectory: false)
    }

    public static func isChrome(bundleIdentifier: String?, appPath: String) -> Bool {
        if let bid = bundleIdentifier?.lowercased(),
           bid == "com.google.chrome" || bid == "com.google.chrome.beta" || bid == "com.google.chrome.canary" {
            return true
        }
        let lowerPath = appPath.lowercased()
        return lowerPath.hasSuffix("/google chrome.app")
            || lowerPath.hasSuffix("/google chrome beta.app")
            || lowerPath.hasSuffix("/google chrome canary.app")
    }

    public static func loadProfiles(localStateURL: URL = defaultLocalStateURL) -> [ChromeProfile] {
        guard FileManager.default.fileExists(atPath: localStateURL.path),
              let data = try? Data(contentsOf: localStateURL) else {
            return []
        }
        return parse(data: data)
    }

    public static func parse(data: Data) -> [ChromeProfile] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profileObj = root["profile"] as? [String: Any],
              let infoCache = profileObj["info_cache"] as? [String: Any] else {
            return []
        }

        var profiles: [ChromeProfile] = []
        for (directory, value) in infoCache {
            guard let dict = value as? [String: Any] else { continue }
            let rawName = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let displayName = rawName.isEmpty ? directory : rawName
            let given = (dict["gaia_given_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let full = (dict["gaia_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            profiles.append(
                ChromeProfile(
                    directory: directory,
                    name: displayName,
                    gaiaGivenName: (given?.isEmpty == false) ? given : nil,
                    gaiaName: (full?.isEmpty == false) ? full : nil
                )
            )
        }

        return profiles.sorted { lhs, rhs in
            if lhs.directory == "Default", rhs.directory != "Default" { return true }
            if rhs.directory == "Default", lhs.directory != "Default" { return false }
            let cmp = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if cmp != .orderedSame { return cmp == .orderedAscending }
            return lhs.directory.localizedCaseInsensitiveCompare(rhs.directory) == .orderedAscending
        }
    }
}
