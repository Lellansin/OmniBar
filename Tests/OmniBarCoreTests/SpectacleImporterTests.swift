import XCTest
@testable import OmniBarCore

final class SpectacleImporterTests: XCTestCase {
    func testImportsAllSpectacleActions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpectacleImporterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let json = """
        [
          { "shortcut_key_binding": "alt+shift+cmd+z", "shortcut_name": "RedoLastMove" },
          { "shortcut_key_binding": "ctrl+alt+shift+left", "shortcut_name": "MakeSmaller" },
          { "shortcut_key_binding": null, "shortcut_name": "MoveToUpperLeft" },
          { "shortcut_key_binding": null, "shortcut_name": "MoveToUpperRight" },
          { "shortcut_key_binding": "alt+cmd+down", "shortcut_name": "MoveToBottomHalf" },
          { "shortcut_key_binding": "ctrl+alt+cmd+right", "shortcut_name": "MoveToNextDisplay" },
          { "shortcut_key_binding": "alt+cmd+up", "shortcut_name": "MoveToTopHalf" },
          { "shortcut_key_binding": "ctrl+shift+cmd+left", "shortcut_name": "MoveToLowerLeft" },
          { "shortcut_key_binding": "ctrl+alt+shift+right", "shortcut_name": "MakeLarger" },
          { "shortcut_key_binding": "alt+cmd+z", "shortcut_name": "UndoLastMove" },
          { "shortcut_key_binding": "ctrl+alt+cmd+left", "shortcut_name": "MoveToPreviousDisplay" },
          { "shortcut_key_binding": "alt+cmd+f", "shortcut_name": "MoveToFullscreen" },
          { "shortcut_key_binding": "ctrl+alt+right", "shortcut_name": "MoveToNextThird" },
          { "shortcut_key_binding": "alt+cmd+left", "shortcut_name": "MoveToLeftHalf" },
          { "shortcut_key_binding": "ctrl+shift+c", "shortcut_name": "MoveToCenter" },
          { "shortcut_key_binding": "alt+cmd+right", "shortcut_name": "MoveToRightHalf" },
          { "shortcut_key_binding": "ctrl+alt+left", "shortcut_name": "MoveToPreviousThird" },
          { "shortcut_key_binding": "ctrl+shift+cmd+right", "shortcut_name": "MoveToLowerRight" }
        ]
        """
        let url = tempDir.appendingPathComponent("Shortcuts.json")
        try XCTUnwrap(json.data(using: .utf8)).write(to: url)

        let result = try SpectacleImporter(shortcutsURL: url).importConfiguration()
        XCTAssertEqual(result.shortcuts.count, 18)
        XCTAssertEqual(result.boundCount, 16)
        XCTAssertEqual(result.unboundCount, 2)

        let leftHalf = result.shortcuts.first { $0.action == .moveToLeftHalf }
        XCTAssertEqual(leftHalf?.keyCode, 123)
        XCTAssertEqual(leftHalf?.modifierFlags, KeyCodeMap.nsOptionMask | KeyCodeMap.nsCommandMask)
        XCTAssertEqual(leftHalf?.formattedShortcut, "⌥⌘←")

        let rightHalf = result.shortcuts.first { $0.action == .moveToRightHalf }
        XCTAssertEqual(rightHalf?.keyCode, 124)
        XCTAssertEqual(rightHalf?.formattedShortcut, "⌥⌘→")

        let center = result.shortcuts.first { $0.action == .moveToCenter }
        XCTAssertEqual(center?.keyCode, 8)
        XCTAssertEqual(center?.formattedShortcut, "⌃⇧C")

        let upperLeft = result.shortcuts.first { $0.action == .moveToUpperLeft }
        XCTAssertEqual(upperLeft?.isBound, false)
    }

    func testLegacyOmniBarConfigDecodesWithDefaults() throws {
        let legacyJSON = """
        {
          "version": 1,
          "shortcuts": [],
          "menuBar": { "enabled": true, "startCollapsed": true, "autoHide": true, "autoHideDelay": 8 },
          "hudEnabled": true,
          "hudHoldDelayMs": 180,
          "toggleHideIfFrontmost": true,
          "importedFromManico": true,
          "importedFromVanilla": true
        }
        """
        let decoded = try JSONDecoder().decode(OmniBarConfig.self, from: XCTUnwrap(legacyJSON.data(using: .utf8)))
        XCTAssertTrue(decoded.importedFromManico)
        XCTAssertTrue(decoded.importedFromVanilla)
        XCTAssertFalse(decoded.importedFromSpectacle)
        XCTAssertTrue(decoded.windowManager.enabled)
        XCTAssertEqual(decoded.windowManager.shortcuts.count, 18)
    }
}
