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

    public static func urlsMatchForTabReuse(_ targetURL: URL, openTabURL: String) -> Bool {
        let trimmedOpen = openTabURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedOpen.isEmpty,
              let target = URLComponents(url: targetURL, resolvingAgainstBaseURL: false),
              let open = URLComponents(string: trimmedOpen)
        else {
            return false
        }

        let targetScheme = (target.scheme ?? "").lowercased()
        let openScheme = (open.scheme ?? "").lowercased()
        guard !targetScheme.isEmpty, targetScheme == openScheme else {
            return false
        }

        let targetHost = (target.host ?? "").lowercased()
        let openHost = (open.host ?? "").lowercased()
        guard targetHost == openHost else {
            return false
        }

        let effectivePort: (URLComponents, String) -> Int? = { comp, scheme in
            if let port = comp.port {
                if (scheme == "http" && port == 80) || (scheme == "https" && port == 443) {
                    return nil
                }
                return port
            }
            return nil
        }
        guard effectivePort(target, targetScheme) == effectivePort(open, openScheme) else {
            return false
        }

        let normalizePath: (String) -> String = { raw in
            var p = raw
            while p.count > 1 && p.hasSuffix("/") {
                p.removeLast()
            }
            return p.isEmpty ? "/" : p
        }
        guard normalizePath(target.path) == normalizePath(open.path) else {
            return false
        }

        let normalizeQuery: (URLComponents) -> [(String, String)] = { comp in
            (comp.queryItems ?? [])
                .map { ($0.name, $0.value ?? "") }
                .sorted { lhs, rhs in
                    if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
                    return lhs.1 < rhs.1
                }
        }
        let targetQuery = normalizeQuery(target)
        let openQuery = normalizeQuery(open)
        guard targetQuery.count == openQuery.count,
              zip(targetQuery, openQuery).allSatisfy({ $0.0 == $1.0 && $0.1 == $1.1 })
        else {
            return false
        }

        let targetFragment = target.fragment ?? ""
        let openFragment = open.fragment ?? ""
        let isSPARoute: (String) -> Bool = { frag in
            frag.hasPrefix("/") || frag.hasPrefix("!/")
        }
        if isSPARoute(targetFragment) || isSPARoute(openFragment) {
            return targetFragment == openFragment
        }
        return true
    }

    public static func windowTitleMatchesProfile(_ windowTitle: String, candidates: [String]) -> Bool {
        let cleanedTitle = stripFormatScalars(windowTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !cleanedTitle.isEmpty else { return false }

        for candidate in candidates {
            let cleanedCandidate = stripFormatScalars(candidate)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard !cleanedCandidate.isEmpty else { continue }
            if cleanedTitle.hasSuffix(" - google chrome - \(cleanedCandidate)") {
                return true
            }
        }
        return false
    }

    private static func stripFormatScalars(_ value: String) -> String {
        String(value.unicodeScalars.filter { $0.properties.generalCategory != .format })
    }
}
