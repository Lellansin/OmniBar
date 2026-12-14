import Foundation

public struct LauncherUsageStat: Codable, Equatable, Sendable {
    public var count: Int
    public var lastUsedAt: Date

    public init(count: Int = 1, lastUsedAt: Date = Date()) {
        self.count = count
        self.lastUsedAt = lastUsedAt
    }
}

public struct LauncherUsageData: Codable, Equatable, Sendable {
    public var itemStats: [String: LauncherUsageStat]
    public var queryStats: [String: [String: LauncherUsageStat]]

    private static let ignoredPrefixes = [
        "calc-",
        "fallback-",
        "sf-loading-",
        "sf-empty",
        "sf-err"
    ]

    public init(
        itemStats: [String: LauncherUsageStat] = [:],
        queryStats: [String: [String: LauncherUsageStat]] = [:]
    ) {
        self.itemStats = itemStats
        self.queryStats = queryStats
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.itemStats = try container.decodeIfPresent([String: LauncherUsageStat].self, forKey: .itemStats) ?? [:]
        self.queryStats = try container.decodeIfPresent([String: [String: LauncherUsageStat]].self, forKey: .queryStats) ?? [:]
    }

    public mutating func recordSelection(itemID: String, query: String, now: Date = Date()) {
        let trimmedID = itemID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty,
              !Self.ignoredPrefixes.contains(where: { trimmedID.hasPrefix($0) }) else {
            return
        }

        var globalStat = itemStats[trimmedID] ?? LauncherUsageStat(count: 0, lastUsedAt: now)
        globalStat.count += 1
        globalStat.lastUsedAt = now
        itemStats[trimmedID] = globalStat

        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !normalizedQuery.isEmpty && normalizedQuery.count <= 64 {
            var perQuery = queryStats[normalizedQuery] ?? [:]
            var qStat = perQuery[trimmedID] ?? LauncherUsageStat(count: 0, lastUsedAt: now)
            qStat.count += 1
            qStat.lastUsedAt = now
            perQuery[trimmedID] = qStat
            queryStats[normalizedQuery] = perQuery
        }

        pruneIfNeeded()
    }

    public func boost(for itemID: String, query: String, now: Date = Date()) -> Int {
        var totalBoost = 0

        if let stat = itemStats[itemID] {
            let freqScore = min(stat.count * 15, 180)
            let age = max(0, now.timeIntervalSince(stat.lastUsedAt))
            let recencyScore: Int
            if age < 3600 {
                recencyScore = 70
            } else if age < 86_400 {
                recencyScore = 45
            } else if age < 7 * 86_400 {
                recencyScore = 20
            } else {
                recencyScore = 5
            }
            totalBoost += freqScore + recencyScore
        }

        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !normalizedQuery.isEmpty,
           let qStat = queryStats[normalizedQuery]?[itemID] {
            let qFreq = min(qStat.count * 40, 200)
            let qAge = max(0, now.timeIntervalSince(qStat.lastUsedAt))
            let qRecency: Int
            if qAge < 86_400 {
                qRecency = 60
            } else if qAge < 7 * 86_400 {
                qRecency = 30
            } else {
                qRecency = 0
            }
            totalBoost += 350 + qFreq + qRecency
        }

        return totalBoost
    }

    private mutating func pruneIfNeeded() {
        let maxItems = 500
        if itemStats.count > maxItems {
            let sorted = itemStats.sorted { $0.value.lastUsedAt > $1.value.lastUsedAt }
            itemStats = Dictionary(uniqueKeysWithValues: Array(sorted.prefix(maxItems)))
        }

        let maxQueries = 300
        if queryStats.count > maxQueries {
            let sortedQueries = queryStats.sorted { lhs, rhs in
                let lhsLatest = lhs.value.values.map(\.lastUsedAt).max() ?? .distantPast
                let rhsLatest = rhs.value.values.map(\.lastUsedAt).max() ?? .distantPast
                return lhsLatest > rhsLatest
            }
            queryStats = Dictionary(uniqueKeysWithValues: Array(sortedQueries.prefix(maxQueries)))
        }
    }
}

public final class LauncherUsageStore: @unchecked Sendable {
    public let fileURL: URL
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectory: URL? = nil) {
        let base = baseDirectory ?? fileManager
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OmniBar", isDirectory: true)
        self.fileURL = base.appendingPathComponent("launcher-usage.json", isDirectory: false)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func load() -> LauncherUsageData {
        guard fileManager.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? decoder.decode(LauncherUsageData.self, from: data) else {
            return LauncherUsageData()
        }
        return decoded
    }

    public func save(_ data: LauncherUsageData) throws {
        let dir = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoded = try encoder.encode(data)
        try encoded.write(to: fileURL, options: .atomic)
    }
}
