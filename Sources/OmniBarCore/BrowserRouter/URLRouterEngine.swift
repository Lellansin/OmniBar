import Foundation

public struct URLRouteResolution: Equatable, Sendable {
    public let originalURL: URL
    public let finalURL: URL
    public let matchedRewriteName: String?
    public let matchedRuleName: String?
    public let browserName: String?
    public let browserBundleID: String?
    public let browserPath: String?
    public let profileDirectory: String?

    public init(
        originalURL: URL,
        finalURL: URL,
        matchedRewriteName: String? = nil,
        matchedRuleName: String? = nil,
        browserName: String? = nil,
        browserBundleID: String? = nil,
        browserPath: String? = nil,
        profileDirectory: String? = nil
    ) {
        self.originalURL = originalURL
        self.finalURL = finalURL
        self.matchedRewriteName = matchedRewriteName
        self.matchedRuleName = matchedRuleName
        self.browserName = browserName
        self.browserBundleID = browserBundleID
        self.browserPath = browserPath
        self.profileDirectory = profileDirectory
    }
}

public enum URLRouterEngine {
    public static func matchHost(_ host: String, pattern: String) -> Bool {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty, !trimmedPattern.isEmpty else { return false }

        // 1. Regex literal: /pattern/ or /pattern/i
        if trimmedPattern.hasPrefix("/"), let lastSlash = trimmedPattern.lastIndex(of: "/"),
           lastSlash > trimmedPattern.startIndex {
            let start = trimmedPattern.index(after: trimmedPattern.startIndex)
            let body = String(trimmedPattern[start..<lastSlash])
            guard !body.isEmpty,
                  let regex = try? NSRegularExpression(pattern: body, options: [.caseInsensitive]) else {
                return false
            }
            let range = NSRange(trimmedHost.startIndex..<trimmedHost.endIndex, in: trimmedHost)
            return regex.firstMatch(in: trimmedHost, options: [], range: range) != nil
        }

        let lowerPattern = trimmedPattern.lowercased()

        // 2. Subdomain wildcard: *.example.com
        if lowerPattern.hasPrefix("*.") {
            let suffix = String(lowerPattern.dropFirst(2))
            guard !suffix.isEmpty else { return false }
            return trimmedHost == suffix || trimmedHost.hasSuffix("." + suffix)
        }

        // 3. Generic glob with *
        if lowerPattern.contains("*") {
            let escaped = NSRegularExpression.escapedPattern(for: lowerPattern)
                .replacingOccurrences(of: "\\*", with: ".*")
            if let regex = try? NSRegularExpression(pattern: "^\(escaped)$", options: [.caseInsensitive]) {
                let range = NSRange(trimmedHost.startIndex..<trimmedHost.endIndex, in: trimmedHost)
                return regex.firstMatch(in: trimmedHost, options: [], range: range) != nil
            }
        }

        // 4. Exact host match
        return trimmedHost == lowerPattern
    }

    public static func applyRewrites(_ url: URL, rewrites: [URLRewriteRule]) -> (url: URL, matchedName: String?) {
        var current = url
        var matchedNames: [String] = []

        for rule in rewrites where rule.enabled {
            let host = current.host ?? ""
            if !rule.hostPatterns.isEmpty {
                let hostMatches = rule.hostPatterns.contains { matchHost(host, pattern: $0) }
                guard hostMatches else { continue }
            }

            if let prefix = rule.pathPrefix?.trimmingCharacters(in: .whitespacesAndNewlines), !prefix.isEmpty {
                guard current.path.hasPrefix(prefix) else { continue }
            }

            guard var components = URLComponents(url: current, resolvingAgainstBaseURL: false) else {
                continue
            }

            var changed = false
            if let newScheme = rule.replaceScheme?.trimmingCharacters(in: .whitespacesAndNewlines), !newScheme.isEmpty {
                components.scheme = newScheme.replacingOccurrences(of: ":", with: "")
                changed = true
            }
            if let newHost = rule.replaceHost?.trimmingCharacters(in: .whitespacesAndNewlines), !newHost.isEmpty {
                components.host = newHost
                changed = true
            }

            if changed, let updated = components.url {
                current = updated
                matchedNames.append(rule.name)
            }
        }

        return (current, matchedNames.isEmpty ? nil : matchedNames.joined(separator: ", "))
    }

    public static func resolve(_ url: URL, config: BrowserRouterConfig) -> URLRouteResolution {
        guard config.enabled else {
            return URLRouteResolution(
                originalURL: url,
                finalURL: url,
                browserName: config.defaultBrowserName,
                browserBundleID: config.defaultBrowserBundleID,
                browserPath: config.defaultBrowserPath,
                profileDirectory: config.defaultProfileDirectory
            )
        }

        let rewritten = applyRewrites(url, rewrites: config.rewrites)
        let finalURL = rewritten.url
        let scheme = finalURL.scheme?.lowercased() ?? ""
        let host = finalURL.host ?? ""

        for rule in config.rules where rule.enabled {
            let normalizedSchemes = rule.schemes
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: ":", with: "") }
                .filter { !$0.isEmpty }
            let nonEmptyHosts = rule.hostPatterns
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            guard !normalizedSchemes.isEmpty || !nonEmptyHosts.isEmpty else {
                continue
            }

            if !normalizedSchemes.isEmpty && !normalizedSchemes.contains(scheme) {
                continue
            }
            if !nonEmptyHosts.isEmpty && !nonEmptyHosts.contains(where: { matchHost(host, pattern: $0) }) {
                continue
            }

            return URLRouteResolution(
                originalURL: url,
                finalURL: finalURL,
                matchedRewriteName: rewritten.matchedName,
                matchedRuleName: rule.name,
                browserName: rule.browserName,
                browserBundleID: rule.browserBundleID,
                browserPath: rule.browserPath,
                profileDirectory: rule.profileDirectory
            )
        }

        if scheme == "http" || scheme == "https" || scheme.isEmpty {
            return URLRouteResolution(
                originalURL: url,
                finalURL: finalURL,
                matchedRewriteName: rewritten.matchedName,
                matchedRuleName: nil,
                browserName: config.defaultBrowserName,
                browserBundleID: config.defaultBrowserBundleID,
                browserPath: config.defaultBrowserPath,
                profileDirectory: config.defaultProfileDirectory
            )
        }

        return URLRouteResolution(
            originalURL: url,
            finalURL: finalURL,
            matchedRewriteName: rewritten.matchedName,
            matchedRuleName: nil,
            browserName: nil,
            browserBundleID: nil,
            browserPath: nil,
            profileDirectory: nil
        )
    }
}
