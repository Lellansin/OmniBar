import Foundation
import XCTest
@testable import OmniBarCore

final class ChromeProfileTests: XCTestCase {
    func testAppShortcutLegacyDecodesNilProfileAndRoundTripsProfileFields() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "Google Chrome",
          "bundleIdentifier": "com.google.Chrome",
          "appPath": "/Applications/Google Chrome.app",
          "keyCode": 12,
          "modifierFlags": 524288,
          "keyDisplay": "Q",
          "sortOrder": 1
        }
        """
        let legacy = try JSONDecoder().decode(AppShortcut.self, from: XCTUnwrap(legacyJSON.data(using: .utf8)))
        XCTAssertNil(legacy.profileDirectory)
        XCTAssertNil(legacy.profileDisplayName)

        let profileShortcut = AppShortcut(
            name: "Google Chrome (Work)",
            bundleIdentifier: "com.google.Chrome",
            appPath: "/Applications/Google Chrome.app",
            profileDirectory: "Profile 1",
            profileDisplayName: "Work",
            keyCode: 15,
            modifierFlags: KeyCodeMap.nsOptionMask,
            keyDisplay: "R",
            sortOrder: 2
        )
        let encoded = try JSONEncoder().encode(profileShortcut)
        let decoded = try JSONDecoder().decode(AppShortcut.self, from: encoded)
        XCTAssertEqual(decoded.profileDirectory, "Profile 1")
        XCTAssertEqual(decoded.profileDisplayName, "Work")
        XCTAssertEqual(decoded.formattedShortcut, "⌥R")
    }

    func testChromeProfileReaderParsesLocalStateAndBuildsMenuCandidates() throws {
        let localStateJSON = """
        {
          "profile": {
            "info_cache": {
              "Profile 1": {
                "name": "Work",
                "gaia_given_name": "Alex",
                "gaia_name": "Alex Doe"
              },
              "Default": {
                "name": "Personal",
                "gaia_given_name": "Personal",
                "gaia_name": "Personal Account"
              }
            }
          }
        }
        """
        let data = try XCTUnwrap(localStateJSON.data(using: .utf8))
        let profiles = ChromeProfileReader.parse(data: data)

        XCTAssertEqual(profiles.count, 2)
        XCTAssertEqual(profiles[0].directory, "Default")
        XCTAssertEqual(profiles[0].name, "Personal")
        XCTAssertEqual(profiles[0].menuCandidates, ["Personal", "Personal Account (Personal)"])

        XCTAssertEqual(profiles[1].directory, "Profile 1")
        XCTAssertEqual(profiles[1].name, "Work")
        XCTAssertEqual(profiles[1].menuCandidates, ["Alex (Work)", "Work", "Alex Doe (Work)"])

        XCTAssertTrue(ChromeProfileReader.isChrome(bundleIdentifier: "com.google.Chrome", appPath: "/Applications/Google Chrome.app"))
        XCTAssertFalse(ChromeProfileReader.isChrome(bundleIdentifier: "com.apple.Safari", appPath: "/Applications/Safari.app"))
    }
}
