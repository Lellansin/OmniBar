import XCTest
@testable import OmniBarCore

final class ConfigStoreTests: XCTestCase {
    func testRoundTripSaveAndLoad() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConfigStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ConfigStore(configURL: tempDir.appendingPathComponent("OmniBar/config.json"))
        XCTAssertFalse(store.exists)

        let config = OmniBarConfig(
            appSwitcherEnabled: false,
            shortcuts: [
                AppShortcut(
                    name: "iTerm",
                    bundleIdentifier: "com.googlecode.iterm2",
                    appPath: "/Applications/iTerm.app",
                    keyCode: 19,
                    modifierFlags: KeyCodeMap.nsOptionMask,
                    keyDisplay: "2",
                    sortOrder: 0
                )
            ],
            menuBar: MenuBarConfig(
                enabled: true,
                startCollapsed: true,
                autoHide: true,
                autoHideDelay: 8.0,
                togglePreferredPosition: 383,
                separatorPreferredPosition: 703
            ),
            importedFromManico: true,
            importedFromVanilla: true
        )

        try store.save(config)
        XCTAssertTrue(store.exists)

        let loaded = try store.load()
        XCTAssertEqual(loaded, config)
        XCTAssertFalse(loaded.appSwitcherEnabled)
    }

    func testLegacyConfigDefaultsAppSwitcherEnabledToTrue() throws {
        let legacyJSON = """
        {
          "version": 1,
          "shortcuts": [],
          "menuBar": { "enabled": true, "startCollapsed": true, "autoHide": true, "autoHideDelay": 8 }
        }
        """
        let decoded = try JSONDecoder().decode(OmniBarConfig.self, from: XCTUnwrap(legacyJSON.data(using: .utf8)))
        XCTAssertTrue(decoded.appSwitcherEnabled)
        XCTAssertTrue(decoded.menuBar.hideSeparatorWhenExpanded)
        XCTAssertEqual(decoded.menuBar.spacingPreset, .systemDefault)
    }
}
