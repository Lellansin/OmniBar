import Foundation

public struct FinickyImportResult: Equatable, Sendable {
    public let config: BrowserRouterConfig
    public let rewriteCount: Int
    public let ruleCount: Int
}

public enum FinickyImporterError: Error, LocalizedError {
    case fileNotFound(String)
    case emptyOrUnparseable

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return "Finicky config not found at \(path)"
        case .emptyOrUnparseable:
            return "Could not parse rules from Finicky config."
        }
    }
}

public enum FinickyImporter {
    public static var defaultConfigURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent(".finicky.js"),
            home.appendingPathComponent(".config/finicky/finicky.js")
        ]
        return candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) ?? candidates[0]
    }

    public static func knownAppMetadata(for name: String) -> (bundleID: String?, path: String?) {
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "google chrome", "chrome":
            return ("com.google.Chrome", "/Applications/Google Chrome.app")
        case "google chrome beta":
            return ("com.google.Chrome.beta", "/Applications/Google Chrome Beta.app")
        case "google chrome canary":
            return ("com.google.Chrome.canary", "/Applications/Google Chrome Canary.app")
        case "safari":
            return ("com.apple.Safari", "/System/Applications/Safari.app")
        case "lark", "feishu":
            return ("com.larksuite.larkApp", "/Applications/Lark.app")
        case "arc":
            return ("company.thebrowser.Browser", "/Applications/Arc.app")
        case "firefox":
            return ("org.mozilla.firefox", "/Applications/Firefox.app")
        case "brave browser", "brave":
            return ("com.brave.Browser", "/Applications/Brave Browser.app")
        case "microsoft edge", "edge":
            return ("com.microsoft.edgemac", "/Applications/Microsoft Edge.app")
        default:
            return (nil, "/Applications/\(name).app")
        }
    }

    public static func importConfiguration(from url: URL = defaultConfigURL) throws -> FinickyImportResult {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw FinickyImporterError.fileNotFound(url.path)
        }
        let content = try String(contentsOf: url, encoding: .utf8)
        let config = parse(content: content)
        return FinickyImportResult(
            config: config,
            rewriteCount: config.rewrites.count,
            ruleCount: config.rules.count
        )
    }

    public static func parse(content: String) -> BrowserRouterConfig {
        var config = BrowserRouterConfig()

        if let defaultBrowser = firstCapture(#"defaultBrowser\s*:\s*["']([^"']+)["']"#, in: content) {
            let meta = knownAppMetadata(for: defaultBrowser)
            config.defaultBrowserName = defaultBrowser
            config.defaultBrowserBundleID = meta.bundleID
            config.defaultBrowserPath = meta.path
        }

        if let rewriteSection = extractArrayBlock(afterKey: "rewrite", in: content) {
            let objects = extractTopLevelObjects(in: rewriteSection)
            for (idx, obj) in objects.enumerated() {
                if let rule = parseRewriteObject(obj, index: idx) {
                    config.rewrites.append(rule)
                }
            }
        }

        if let handlersSection = extractArrayBlock(afterKey: "handlers", in: content) {
            let objects = extractTopLevelObjects(in: handlersSection)
            for (idx, obj) in objects.enumerated() {
                if let rule = parseHandlerObject(obj, index: idx) {
                    config.rules.append(rule)
                }
            }
        }

        return config
    }

    private static func parseRewriteObject(_ body: String, index: Int) -> URLRewriteRule? {
        let targetMatch = firstCapture(#"url\s*:\s*[^`]*`([a-zA-Z0-9+.-]+://[^`]+)`"#, in: body)
        guard let targetTemplate = targetMatch,
              let schemeEnd = targetTemplate.range(of: "://") else {
            return nil
        }

        let replaceScheme = String(targetTemplate[..<schemeEnd.lowerBound])
        let afterScheme = String(targetTemplate[schemeEnd.upperBound...])
        let hostEnd = afterScheme.firstIndex(where: { $0 == "/" || $0 == "$" }) ?? afterScheme.endIndex
        let replaceHost = String(afterScheme[..<hostEnd])

        let pathPrefix = firstCapture(#"pathname\.startsWith\(\s*["']([^"']+)["']\s*\)"#, in: body)

        var hostPatterns = extractRegexLiterals(in: body)
        if let bracketContent = firstCapture(#"\[\s*((?:["'][^"']+["']\s*,?\s*)+)\]"#, in: body) {
            hostPatterns.append(contentsOf: extractQuotedStrings(in: bracketContent))
        }
        if let eqHost = firstCapture(#"hostname\s*===\s*["']([^"']+)["']"#, in: body) {
            hostPatterns.append(eqHost)
        }

        guard !hostPatterns.isEmpty else { return nil }

        return URLRewriteRule(
            name: "\(replaceScheme):// rewrite #\(index + 1)",
            enabled: true,
            hostPatterns: hostPatterns,
            pathPrefix: pathPrefix,
            replaceScheme: replaceScheme,
            replaceHost: replaceHost.isEmpty ? nil : replaceHost
        )
    }

    private static func parseHandlerObject(_ body: String, index: Int) -> BrowserRouteRule? {
        let browserName: String
        let profileDirectory: String?

        if let simpleBrowser = firstCapture(#"browser\s*:\s*["']([^"']+)["']"#, in: body) {
            browserName = simpleBrowser
            profileDirectory = nil
        } else if let browserObj = extractBraceBlock(afterKey: "browser", in: body),
                  let name = firstCapture(#"name\s*:\s*["']([^"']+)["']"#, in: browserObj) {
            browserName = name
            profileDirectory = firstCapture(#"profile\s*:\s*["']([^"']+)["']"#, in: browserObj)
        } else {
            return nil
        }

        var schemes: [String] = []
        if let proto = firstCapture(#"protocol\s*===\s*["']([a-zA-Z0-9+.-]+):["']"#, in: body) {
            schemes.append(proto.lowercased())
        }

        var hostPatterns = extractRegexLiterals(in: body)
        if let bracketContent = firstCapture(#"\[\s*((?:["'][^"']+["']\s*,?\s*)+)\]"#, in: body) {
            hostPatterns.append(contentsOf: extractQuotedStrings(in: bracketContent))
        }
        if let eqHost = firstCapture(#"hostname\s*===\s*["']([^"']+)["']"#, in: body) {
            hostPatterns.append(eqHost)
        }

        guard !schemes.isEmpty || !hostPatterns.isEmpty else { return nil }

        let meta = knownAppMetadata(for: browserName)
        let label: String
        if let profileDirectory {
            label = "\(browserName) (\(profileDirectory))"
        } else if !schemes.isEmpty {
            label = "\(browserName) (\(schemes.joined(separator: ", "))://)"
        } else {
            label = "\(browserName) Rule #\(index + 1)"
        }

        return BrowserRouteRule(
            name: label,
            enabled: true,
            schemes: schemes,
            hostPatterns: hostPatterns,
            browserName: browserName,
            browserBundleID: meta.bundleID,
            browserPath: meta.path,
            profileDirectory: profileDirectory
        )
    }

    private static func stripStringLiterals(in text: String) -> String {
        var result = ""
        var idx = text.startIndex
        var quote: Character?
        var prev: Character = "\0"

        while idx < text.endIndex {
            let ch = text[idx]
            let escaped = (prev == "\\")
            if let q = quote {
                if !escaped && ch == q {
                    quote = nil
                }
                result.append(" ")
            } else if ch == "\"" || ch == "'" || ch == "`" {
                quote = ch
                result.append(" ")
            } else {
                result.append(ch)
            }
            prev = (ch == "\\" && escaped) ? "\0" : ch
            idx = text.index(after: idx)
        }
        return result
    }

    private static func extractRegexLiterals(in text: String) -> [String] {
        // Strip quoted strings first so paths like "/client/" are never mistaken for regex literals.
        let unquoted = stripStringLiterals(in: text)
        guard let regex = try? NSRegularExpression(pattern: #"(?<![:/\\])/(?!/)((?:\\.|[^/\\\n\r])+)/(?:[gimsuy]*)"#) else {
            return []
        }
        let nsRange = NSRange(unquoted.startIndex..<unquoted.endIndex, in: unquoted)
        return regex.matches(in: unquoted, range: nsRange).compactMap { match in
            guard let r = Range(match.range(at: 1), in: unquoted) else { return nil }
            let body = String(unquoted[r])
            return "/\(body)/"
        }
    }

    private static func extractQuotedStrings(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"["']([^"']+)["']"#) else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: nsRange).compactMap { match in
            guard let r = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[r])
        }
    }

    private static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              match.numberOfRanges > 1,
              let r = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
    }

    private static func extractArrayBlock(afterKey key: String, in text: String) -> String? {
        extractDelimitedBlock(afterKey: key, open: "[", close: "]", in: text)
    }

    private static func extractBraceBlock(afterKey key: String, in text: String) -> String? {
        extractDelimitedBlock(afterKey: key, open: "{", close: "}", in: text)
    }

    private static func extractDelimitedBlock(
        afterKey key: String,
        open: Character,
        close: Character,
        in text: String
    ) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "\\b\(key)\\s*:") else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: nsRange),
              let matchEnd = Range(match.range, in: text)?.upperBound else {
            return nil
        }

        var idx = matchEnd
        while idx < text.endIndex && text[idx] != open {
            idx = text.index(after: idx)
        }
        guard idx < text.endIndex else { return nil }

        let start = idx
        var depth = 0
        var inSingle = false
        var inDouble = false
        var inTick = false
        var prevChar: Character = "\0"

        while idx < text.endIndex {
            let ch = text[idx]
            let escaped = (prevChar == "\\")
            if !escaped {
                if ch == "'" && !inDouble && !inTick { inSingle.toggle() }
                else if ch == "\"" && !inSingle && !inTick { inDouble.toggle() }
                else if ch == "`" && !inSingle && !inDouble { inTick.toggle() }
                else if !inSingle && !inDouble && !inTick {
                    if ch == open { depth += 1 }
                    else if ch == close {
                        depth -= 1
                        if depth == 0 {
                            return String(text[start...idx])
                        }
                    }
                }
            }
            prevChar = (ch == "\\" && escaped) ? "\0" : ch
            idx = text.index(after: idx)
        }
        return nil
    }

    private static func extractTopLevelObjects(in arrayText: String) -> [String] {
        var objects: [String] = []
        var idx = arrayText.startIndex
        var depth = 0
        var objStart: String.Index?
        var inSingle = false
        var inDouble = false
        var inTick = false
        var prevChar: Character = "\0"

        while idx < arrayText.endIndex {
            let ch = arrayText[idx]
            let escaped = (prevChar == "\\")
            if !escaped {
                if ch == "'" && !inDouble && !inTick { inSingle.toggle() }
                else if ch == "\"" && !inSingle && !inTick { inDouble.toggle() }
                else if ch == "`" && !inSingle && !inDouble { inTick.toggle() }
                else if !inSingle && !inDouble && !inTick {
                    if ch == "{" {
                        if depth == 0 {
                            objStart = idx
                        }
                        depth += 1
                    } else if ch == "}" {
                        depth -= 1
                        if depth == 0, let start = objStart {
                            objects.append(String(arrayText[start...idx]))
                            objStart = nil
                        }
                    }
                }
            }
            prevChar = (ch == "\\" && escaped) ? "\0" : ch
            idx = arrayText.index(after: idx)
        }
        return objects
    }
}
