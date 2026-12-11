import Foundation
import XCTest
@testable import OmniBarCore

final class ClipboardTests: XCTestCase {
    func testLegacyConfigDecodesDefaultClipboardConfig() throws {
        let json = """
        {
          "version": 1,
          "shortcuts": []
        }
        """
        let data = try XCTUnwrap(json.data(using: .utf8))
        let config = try JSONDecoder().decode(OmniBarConfig.self, from: data)
        XCTAssertTrue(config.clipboard.enabled)
        XCTAssertEqual(config.clipboard.toggleKeyCode, 8)
        XCTAssertEqual(config.clipboard.toggleKeyDisplay, "C")
        XCTAssertEqual(config.clipboard.formattedShortcut, "⇧⌘C")
        XCTAssertEqual(config.clipboard.retentionMode, .count)
        XCTAssertEqual(config.clipboard.maxItems, 200)
        XCTAssertEqual(config.clipboard.retentionDays, 7)
        XCTAssertTrue(config.clipboard.autoPaste)
        XCTAssertTrue(config.clipboard.ignoreConcealed)
    }

    func testUpsertDeduplicatesAndPreservesPinAndEvictsOldestUnpinned() {
        var items: [ClipboardItem] = []
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        let pinnedText = "pinned-secret-note"
        let pinnedItem = ClipboardItem(
            kind: .text,
            text: pinnedText,
            contentHash: ClipboardStore.sha256Hex(Data(pinnedText.utf8)),
            sourceAppName: "Notes",
            copiedAt: baseDate,
            isPinned: true
        )
        ClipboardStore.upsert(pinnedItem, into: &items, maxItems: 10)

        for i in 1...11 {
            let text = "item-\(i)"
            let item = ClipboardItem(
                kind: .text,
                text: text,
                imageFilename: (i == 1) ? "old-image.png" : nil,
                contentHash: ClipboardStore.sha256Hex(Data(text.utf8)),
                sourceAppName: "Terminal",
                copiedAt: baseDate.addingTimeInterval(Double(i))
            )
            _ = ClipboardStore.upsert(item, into: &items, maxItems: 10)
        }

        // Max items clamped to 10; pinned item must survive even though it is oldest.
        XCTAssertEqual(items.count, 10)
        XCTAssertTrue(items.contains(where: { $0.id == pinnedItem.id && $0.isPinned }))
        XCTAssertEqual(items.first?.id, pinnedItem.id)
        XCTAssertFalse(items.contains(where: { $0.text == "item-1" }))

        // Re-copying pinned content bumps copiedAt while preserving pin state and not duplicating.
        let recopiedPinned = ClipboardItem(
            kind: .text,
            text: pinnedText,
            contentHash: ClipboardStore.sha256Hex(Data(pinnedText.utf8)),
            sourceAppName: "Safari",
            copiedAt: baseDate.addingTimeInterval(500),
            isPinned: false
        )
        ClipboardStore.upsert(recopiedPinned, into: &items, maxItems: 10)
        XCTAssertEqual(items.count, 10)
        XCTAssertEqual(items.filter { $0.contentHash == pinnedItem.contentHash }.count, 1)
        XCTAssertEqual(items.first?.isPinned, true)
        XCTAssertEqual(items.first?.sourceAppName, "Safari")
    }

    func testFilterTogglePinDeleteClearUnpinnedAndPersistenceRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnibar-clip-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ClipboardStore(baseDirectory: tempDir)
        let now = Date(timeIntervalSince1970: 1_700_000_100)

        var items: [ClipboardItem] = [
            ClipboardItem(
                kind: .text,
                text: "curl -s https://example.com/api",
                contentHash: "h1",
                sourceAppName: "iTerm",
                copiedAt: now
            ),
            ClipboardItem(
                kind: .file,
                filePaths: ["/tmp/report.pdf"],
                contentHash: "h2",
                sourceAppName: "Finder",
                copiedAt: now.addingTimeInterval(-10)
            ),
            ClipboardItem(
                kind: .image,
                imageFilename: "shot.png",
                imageWidth: 800,
                imageHeight: 600,
                imageByteSize: 12345,
                contentHash: "h3",
                sourceAppName: "Preview",
                copiedAt: now.addingTimeInterval(-20)
            )
        ]

        XCTAssertEqual(ClipboardStore.filter(items, query: "example api").count, 1)
        XCTAssertEqual(ClipboardStore.filter(items, query: "report", kindFilter: .file).count, 1)
        XCTAssertEqual(ClipboardStore.filter(items, query: "report", kindFilter: .text).count, 0)
        XCTAssertEqual(ClipboardStore.filter(items, query: "Preview").count, 1)

        // Toggle pin on image item (index 2) moves it to front
        let imageId = items[2].id
        ClipboardStore.togglePin(id: imageId, in: &items)
        XCTAssertEqual(items.first?.id, imageId)
        XCTAssertTrue(items.first?.isPinned == true)

        try store.save(items)
        let loaded = store.load()
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(loaded.first?.imageFilename, "shot.png")
        XCTAssertEqual(loaded.first?.isPinned, true)

        // Clear unpinned preserves pinned image item
        var mutableLoaded = loaded
        let clearedImages = ClipboardStore.clearUnpinned(from: &mutableLoaded)
        XCTAssertEqual(clearedImages, [])
        XCTAssertEqual(mutableLoaded.count, 1)
        XCTAssertEqual(mutableLoaded.first?.id, imageId)

        // Delete pinned image item returns its image filename for cleanup
        let deletedImg = ClipboardStore.delete(id: imageId, from: &mutableLoaded)
        XCTAssertEqual(deletedImg, "shot.png")
        XCTAssertTrue(mutableLoaded.isEmpty)
    }

    func testTimeBasedRetentionPrunesExpiredUnpinnedAndKeepsPinned() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let day: TimeInterval = 86_400

        let oldPinned = ClipboardItem(
            kind: .text,
            text: "old-pinned",
            contentHash: "p1",
            copiedAt: now.addingTimeInterval(-45 * day),
            isPinned: true
        )
        let expiredImage = ClipboardItem(
            kind: .image,
            imageFilename: "expired-10d.png",
            contentHash: "img10",
            copiedAt: now.addingTimeInterval(-10 * day)
        )
        let expired2d = ClipboardItem(
            kind: .text,
            text: "expired-2d",
            contentHash: "t2",
            copiedAt: now.addingTimeInterval(-2 * day)
        )
        let recent12h = ClipboardItem(
            kind: .text,
            text: "recent-12h",
            contentHash: "t12h",
            copiedAt: now.addingTimeInterval(-12 * 3600)
        )

        // 14-day retention keeps 10d & 2d & 12h & pinned
        var items14 = [oldPinned, recent12h, expired2d, expiredImage]
        let evicted14 = ClipboardStore.prune(
            items: &items14,
            config: ClipboardConfig(retentionMode: .days, retentionDays: 14),
            now: now
        )
        XCTAssertEqual(evicted14, [])
        XCTAssertEqual(items14.count, 4)

        // 7-day retention evicts 10d image while keeping 2d, 12h, and old pinned
        var items7 = [oldPinned, recent12h, expired2d, expiredImage]
        let evicted7 = ClipboardStore.prune(
            items: &items7,
            config: ClipboardConfig(retentionMode: .days, retentionDays: 7),
            now: now
        )
        XCTAssertEqual(evicted7, ["expired-10d.png"])
        XCTAssertEqual(Set(items7.map(\.contentHash)), ["p1", "t2", "t12h"])

        // 1-day retention evicts 10d image and 2d text, keeping 12h and old pinned
        var items1 = [oldPinned, recent12h, expired2d, expiredImage]
        let evicted1 = ClipboardStore.prune(
            items: &items1,
            config: ClipboardConfig(retentionMode: .days, retentionDays: 1),
            now: now
        )
        XCTAssertEqual(evicted1, ["expired-10d.png"])
        XCTAssertEqual(Set(items1.map(\.contentHash)), ["p1", "t12h"])
    }
}
