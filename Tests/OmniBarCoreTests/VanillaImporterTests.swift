import XCTest
@testable import OmniBarCore

final class VanillaImporterTests: XCTestCase {
    func testImportsVanillaPositions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VanillaImporterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let plistURL = tempDir.appendingPathComponent("net.matthewpalmer.Vanilla.plist")
        let dict: [String: Any] = [
            "NSStatusItem Preferred Position vanilla_s1": 383,
            "NSStatusItem Preferred Position vanilla_s2": 703,
            "NSStatusItem VisibleCC vanilla_s2": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        try data.write(to: plistURL)

        let result = try VanillaImporter(plistURL: plistURL).importConfiguration()
        XCTAssertEqual(result.togglePreferredPosition, 383)
        XCTAssertEqual(result.separatorPreferredPosition, 703)
        XCTAssertEqual(result.visibleCC, true)
    }
}
