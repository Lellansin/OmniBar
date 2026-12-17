import Foundation

public struct ScriptFilterItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let value: String
    public let url: String?
    public let action: String?
    public let runCommand: String?
    public let icon: String?
    public let cmdArg: String?
    public let cmdSubtitle: String?
    public let cmdAction: String?
    public let dismissImmediately: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        value: String,
        url: String? = nil,
        action: String? = nil,
        runCommand: String? = nil,
        icon: String? = nil,
        cmdArg: String? = nil,
        cmdSubtitle: String? = nil,
        cmdAction: String? = nil,
        dismissImmediately: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.url = url
        self.action = action
        self.runCommand = runCommand
        self.icon = icon
        self.cmdArg = cmdArg
        self.cmdSubtitle = cmdSubtitle
        self.cmdAction = cmdAction
        self.dismissImmediately = dismissImmediately
    }
}

public enum ScriptFilterParser {
    public static func parse(output: String) -> [ScriptFilterItem] {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if let data = trimmed.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) {
            if let array = json as? [[String: Any]] {
                return mapDictionaries(array)
            }
            if let dict = json as? [String: Any],
               let items = dict["items"] as? [[String: Any]] {
                return mapDictionaries(items)
            }
        }

        return trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { index, line in
                ScriptFilterItem(
                    id: "line-\(index)-\(line)",
                    title: line,
                    subtitle: line,
                    value: line
                )
            }
    }

    public static func rank(_ items: [ScriptFilterItem], query: String) -> [ScriptFilterItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return items }

        let scored = items.enumerated().map { index, item in
            let s = max(matchScore(query: q, target: item.value), matchScore(query: q, target: item.title))
            return (index: index, score: s, item: item)
        }

        return scored.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.index < b.index
        }.map(\.item)
    }

    private static func matchScore(query q: String, target rawTarget: String) -> Int {
        let t = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return 0 }

        if t == q { return 10_000 }
        if t.hasPrefix(q) { return 8_000 - min(t.count - q.count, 500) }

        let tokens = t.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if tokens.contains(q) {
            return 6_000 - min(t.count, 500)
        }
        if tokens.contains(where: { $0.hasPrefix(q) }) {
            return 5_000 - min(t.count, 500)
        }

        return LauncherMatcher.fuzzyScore(query: q, target: t) ?? 0
    }

    public static func resolveActionURL(template: String, value: String) -> String {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        let encoded = trimmedValue.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmedValue

        if template.contains("{item}") || template.contains("{query}") {
            return template
                .replacingOccurrences(of: "{item}", with: encoded)
                .replacingOccurrences(of: "{query}", with: encoded)
        }
        return template + encoded
    }

    private static func mapDictionaries(_ dicts: [[String: Any]]) -> [ScriptFilterItem] {
        var results: [ScriptFilterItem] = []
        for (index, dict) in dicts.enumerated() {
            let title = stringValue(dict["title"])
                ?? stringValue(dict["name"])
                ?? stringValue(dict["id"])
            guard let title, !title.isEmpty else { continue }

            let value = stringValue(dict["arg"])
                ?? stringValue(dict["value"])
                ?? stringValue(dict["name"])
                ?? title

            let subtitle: String
            if let explicitSub = stringValue(dict["subtitle"]) ?? stringValue(dict["description"]),
               !explicitSub.isEmpty {
                subtitle = explicitSub
            } else {
                let meta = ["kind", "domain", "owner"]
                    .compactMap { stringValue(dict[$0]) }
                    .filter { !$0.isEmpty }
                subtitle = meta.isEmpty ? value : meta.joined(separator: " • ")
            }

            let url = stringValue(dict["url"])
            let action = stringValue(dict["action"])
            let runCommand = stringValue(dict["runCommand"])
            let icon = stringValue(dict["icon"])
            let dismissImmediately = (dict["dismissImmediately"] as? Bool) ?? false

            var cmdArg: String?
            var cmdSubtitle: String?
            var cmdAction: String?
            if let mods = dict["mods"] as? [String: Any],
               let cmdMod = mods["cmd"] as? [String: Any] {
                cmdArg = stringValue(cmdMod["arg"])
                cmdSubtitle = stringValue(cmdMod["subtitle"])
                cmdAction = stringValue(cmdMod["action"])
            }

            results.append(ScriptFilterItem(
                id: "json-\(index)-\(value)",
                title: title,
                subtitle: subtitle,
                value: value,
                url: url,
                action: action,
                runCommand: runCommand,
                icon: icon,
                cmdArg: cmdArg,
                cmdSubtitle: cmdSubtitle,
                cmdAction: cmdAction,
                dismissImmediately: dismissImmediately
            ))
        }
        return results
    }

    private static func stringValue(_ raw: Any?) -> String? {
        if let str = raw as? String { return str }
        if let num = raw as? NSNumber { return num.stringValue }
        return nil
    }
}
