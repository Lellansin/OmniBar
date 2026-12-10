import Foundation

public enum LauncherMatcher {
    public static func parseQuery(_ raw: String) -> (keyword: String, argument: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", "") }
        if let spaceIdx = trimmed.firstIndex(where: \.isWhitespace) {
            let keyword = String(trimmed[..<spaceIdx]).lowercased()
            let argument = trimmed[spaceIdx...].trimmingCharacters(in: .whitespacesAndNewlines)
            return (keyword, argument)
        }
        return (trimmed.lowercased(), "")
    }

    public static func fuzzyScore(query: String, target: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 0 }
        guard !t.isEmpty else { return nil }

        if t == q { return 1000 }
        if t.hasPrefix(q) { return 850 - min(t.count - q.count, 50) }

        let words = t.split { !$0.isLetter && !$0.isNumber }
        if words.contains(where: { $0.hasPrefix(q) }) {
            return 720 - min(t.count, 50)
        }

        let acronym = String(words.compactMap(\.first))
        if acronym.hasPrefix(q) {
            return 680 - min(t.count, 50)
        }

        if let range = t.range(of: q) {
            let offset = t.distance(from: t.startIndex, to: range.lowerBound)
            return 600 - min(offset * 4, 150)
        }

        var qIdx = q.startIndex
        var consecutive = 0
        var maxConsecutive = 0
        var lastMatchedOffset = -2

        for (offset, ch) in t.enumerated() {
            if ch == q[qIdx] {
                if offset == lastMatchedOffset + 1 {
                    consecutive += 1
                } else {
                    consecutive = 1
                }
                maxConsecutive = max(maxConsecutive, consecutive)
                lastMatchedOffset = offset
                qIdx = q.index(after: qIdx)
                if qIdx == q.endIndex {
                    return 300 + maxConsecutive * 20 - min(t.count, 80)
                }
            }
        }
        return nil
    }

    public static func substituteQuery(template: String, query: String, urlEncode: Bool) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacement: String
        if urlEncode {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&+=?")
            replacement = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed
        } else {
            replacement = trimmed
        }

        if template.contains("{query}") {
            return template.replacingOccurrences(of: "{query}", with: replacement)
        }
        if !trimmed.isEmpty && urlEncode {
            return template + replacement
        }
        return template
    }

    public static func evaluateMath(_ raw: String) -> String? {
        var expr = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expr.isEmpty else { return nil }

        let forced = expr.hasPrefix("=")
        if forced {
            expr = String(expr.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !expr.isEmpty else { return nil }

        let allowedChars = CharacterSet(charactersIn: "0123456789.+-*/()% ")
        guard expr.unicodeScalars.allSatisfy({ allowedChars.contains($0) }) else {
            return nil
        }

        let hasOperator = expr.contains(where: { "+-*/%".contains($0) })
        guard forced || hasOperator else { return nil }

        var parser = MathParser(expr)
        guard let value = parser.parseExpression(), parser.isAtEnd, value.isFinite else {
            return nil
        }

        if abs(value.rounded() - value) < 1e-10 && abs(value) < 1e15 {
            return String(Int64(value.rounded()))
        }
        let formatted = String(format: "%.6f", value)
        return formatted.replacingOccurrences(of: #"(\.\d*?[1-9])0+$|\.0+$"#, with: "$1", options: .regularExpression)
    }

    private struct MathParser {
        private let chars: [Character]
        private var index: Int = 0

        init(_ input: String) {
            self.chars = Array(input.filter { !$0.isWhitespace })
        }

        var isAtEnd: Bool { index >= chars.count }

        mutating func parseExpression() -> Double? {
            guard var lhs = parseTerm() else { return nil }
            while index < chars.count {
                let op = chars[index]
                if op == "+" || op == "-" {
                    index += 1
                    guard let rhs = parseTerm() else { return nil }
                    lhs = (op == "+") ? (lhs + rhs) : (lhs - rhs)
                } else {
                    break
                }
            }
            return lhs
        }

        private mutating func parseTerm() -> Double? {
            guard var lhs = parseFactor() else { return nil }
            while index < chars.count {
                let op = chars[index]
                if op == "*" || op == "/" || op == "%" {
                    index += 1
                    guard let rhs = parseFactor() else { return nil }
                    if op == "*" {
                        lhs *= rhs
                    } else if op == "/" {
                        guard rhs != 0 else { return nil }
                        lhs /= rhs
                    } else {
                        guard rhs != 0 else { return nil }
                        lhs = lhs.truncatingRemainder(dividingBy: rhs)
                    }
                } else {
                    break
                }
            }
            return lhs
        }

        private mutating func parseFactor() -> Double? {
            guard index < chars.count else { return nil }
            let ch = chars[index]
            if ch == "+" {
                index += 1
                return parseFactor()
            }
            if ch == "-" {
                index += 1
                guard let val = parseFactor() else { return nil }
                return -val
            }
            if ch == "(" {
                index += 1
                guard let val = parseExpression(), index < chars.count, chars[index] == ")" else {
                    return nil
                }
                index += 1
                return val
            }
            return parseNumber()
        }

        private mutating func parseNumber() -> Double? {
            let start = index
            var dotSeen = false
            while index < chars.count {
                let c = chars[index]
                if c.isNumber {
                    index += 1
                } else if c == "." && !dotSeen {
                    dotSeen = true
                    index += 1
                } else {
                    break
                }
            }
            guard index > start else { return nil }
            return Double(String(chars[start..<index]))
        }
    }
}
