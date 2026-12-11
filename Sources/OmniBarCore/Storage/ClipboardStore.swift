import CryptoKit
import Foundation

public enum ClipboardItemKind: String, Codable, CaseIterable, Equatable, Sendable {
    case text
    case image
    case file

    public var displayName: String {
        switch self {
        case .text: return "Text"
        case .image: return "Image"
        case .file: return "File"
        }
    }

    public var symbolName: String {
        switch self {
        case .text: return "doc.text"
        case .image: return "photo"
        case .file: return "doc"
        }
    }
}

public struct ClipboardItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var kind: ClipboardItemKind
    public var text: String?
    public var filePaths: [String]?
    public var imageFilename: String?
    public var imageWidth: Int?
    public var imageHeight: Int?
    public var imageByteSize: Int?
    public var contentHash: String
    public var sourceAppName: String?
    public var sourceAppBundleID: String?
    public var sourceAppPath: String?
    public var copiedAt: Date
    public var isPinned: Bool

    public init(
        id: UUID = UUID(),
        kind: ClipboardItemKind,
        text: String? = nil,
        filePaths: [String]? = nil,
        imageFilename: String? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        imageByteSize: Int? = nil,
        contentHash: String,
        sourceAppName: String? = nil,
        sourceAppBundleID: String? = nil,
        sourceAppPath: String? = nil,
        copiedAt: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.filePaths = filePaths
        self.imageFilename = imageFilename
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.imageByteSize = imageByteSize
        self.contentHash = contentHash
        self.sourceAppName = sourceAppName
        self.sourceAppBundleID = sourceAppBundleID
        self.sourceAppPath = sourceAppPath
        self.copiedAt = copiedAt
        self.isPinned = isPinned
    }

    public var displayTitle: String {
        switch kind {
        case .text:
            let raw = text ?? ""
            let firstLine = raw
                .split(omittingEmptySubsequences: true, whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let collapsed = firstLine
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            if collapsed.isEmpty {
                return "(Whitespace)"
            }
            if collapsed.count > 120 {
                return String(collapsed.prefix(120)) + "…"
            }
            return collapsed

        case .image:
            if let w = imageWidth, let h = imageHeight, w > 0, h > 0 {
                return "Image (\(w)×\(h))"
            }
            return "Image"

        case .file:
            let paths = filePaths ?? []
            guard let first = paths.first else { return "File" }
            let name = URL(fileURLWithPath: first).lastPathComponent
            if paths.count == 1 {
                return name.isEmpty ? first : name
            }
            return "\(paths.count) files: \(name)"
        }
    }

    public var searchableText: String {
        var parts: [String] = [displayTitle]
        if let text, !text.isEmpty {
            parts.append(text)
        }
        if let filePaths, !filePaths.isEmpty {
            parts.append(filePaths.joined(separator: " "))
        }
        if let sourceAppName, !sourceAppName.isEmpty {
            parts.append(sourceAppName)
        }
        return parts.joined(separator: "\n").lowercased()
    }
}

public final class ClipboardStore: @unchecked Sendable {
    public let baseDirectory: URL
    public let historyURL: URL
    public let imagesDirectory: URL

    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectory: URL? = nil) {
        let base = baseDirectory ?? fileManager
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OmniBar", isDirectory: true)
        self.baseDirectory = base
        self.historyURL = base.appendingPathComponent("clipboard-history.json", isDirectory: false)
        self.imagesDirectory = base.appendingPathComponent("clipboard-images", isDirectory: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func load() -> [ClipboardItem] {
        guard fileManager.fileExists(atPath: historyURL.path),
              let data = try? Data(contentsOf: historyURL),
              let items = try? decoder.decode([ClipboardItem].self, from: data) else {
            return []
        }
        return Self.sorted(items)
    }

    public func save(_ items: [ClipboardItem]) throws {
        try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let data = try encoder.encode(items)
        try data.write(to: historyURL, options: .atomic)
    }

    public func imageURL(for filename: String) -> URL {
        imagesDirectory.appendingPathComponent(filename, isDirectory: false)
    }

    public func saveImageData(_ pngData: Data, filename: String) throws {
        try fileManager.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try pngData.write(to: imageURL(for: filename), options: .atomic)
    }

    public func deleteImage(filename: String) {
        let url = imageURL(for: filename)
        try? fileManager.removeItem(at: url)
    }

    public static func sorted(_ items: [ClipboardItem]) -> [ClipboardItem] {
        items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.copiedAt > rhs.copiedAt
        }
    }

    @discardableResult
    public static func upsert(
        _ newItem: ClipboardItem,
        into items: inout [ClipboardItem],
        maxItems: Int
    ) -> [String] {
        let config = ClipboardConfig(retentionMode: .count, maxItems: maxItems)
        return upsert(newItem, into: &items, config: config, now: newItem.copiedAt)
    }

    @discardableResult
    public static func upsert(
        _ newItem: ClipboardItem,
        into items: inout [ClipboardItem],
        config: ClipboardConfig,
        now: Date = Date()
    ) -> [String] {
        var evictedImageFilenames: [String] = []

        if let existingIdx = items.firstIndex(where: { $0.contentHash == newItem.contentHash && $0.kind == newItem.kind }) {
            var existing = items[existingIdx]
            existing.copiedAt = newItem.copiedAt
            if let name = newItem.sourceAppName { existing.sourceAppName = name }
            if let bid = newItem.sourceAppBundleID { existing.sourceAppBundleID = bid }
            if let path = newItem.sourceAppPath { existing.sourceAppPath = path }
            // Keep existing imageFilename if already saved on disk; discard redundant new filename if different.
            if let newImg = newItem.imageFilename, let oldImg = existing.imageFilename, newImg != oldImg {
                evictedImageFilenames.append(newImg)
            }
            items[existingIdx] = existing
        } else {
            items.append(newItem)
        }

        items = sorted(items)
        evictedImageFilenames.append(contentsOf: prune(items: &items, config: config, now: now))
        return evictedImageFilenames
    }

    @discardableResult
    public static func prune(
        items: inout [ClipboardItem],
        config: ClipboardConfig,
        now: Date = Date()
    ) -> [String] {
        var evictedImageFilenames: [String] = []

        switch config.retentionMode {
        case .count:
            let limit = max(10, config.maxItems)
            while items.count > limit {
                if let unpinnedIdx = items.lastIndex(where: { !$0.isPinned }) {
                    let removed = items.remove(at: unpinnedIdx)
                    if let img = removed.imageFilename {
                        evictedImageFilenames.append(img)
                    }
                } else {
                    let removed = items.removeLast()
                    if let img = removed.imageFilename {
                        evictedImageFilenames.append(img)
                    }
                }
            }

        case .days:
            let days = max(1, config.retentionDays)
            let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
            items.removeAll { item in
                guard !item.isPinned, item.copiedAt < cutoff else {
                    return false
                }
                if let img = item.imageFilename {
                    evictedImageFilenames.append(img)
                }
                return true
            }
        }

        return evictedImageFilenames
    }

    public static func filter(
        _ items: [ClipboardItem],
        query: String,
        kindFilter: ClipboardItemKind? = nil
    ) -> [ClipboardItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)

        return items.filter { item in
            if let kindFilter, item.kind != kindFilter {
                return false
            }
            if tokens.isEmpty {
                return true
            }
            let haystack = item.searchableText
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    public static func togglePin(id: UUID, in items: inout [ClipboardItem]) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].isPinned.toggle()
        items = sorted(items)
    }

    @discardableResult
    public static func delete(id: UUID, from items: inout [ClipboardItem]) -> String? {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = items.remove(at: idx)
        return removed.imageFilename
    }

    @discardableResult
    public static func clearUnpinned(from items: inout [ClipboardItem]) -> [String] {
        var removedImages: [String] = []
        items.removeAll { item in
            if !item.isPinned {
                if let img = item.imageFilename {
                    removedImages.append(img)
                }
                return true
            }
            return false
        }
        return removedImages
    }
}
