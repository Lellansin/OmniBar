import XCTest
import SQLite3
@testable import OmniBarCore

final class ManicoImporterTests: XCTestCase {
    func testImportsActiveProfileAndDecodesShortcuts() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ManicoImporterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let plistURL = tempDir.appendingPathComponent("im.manico.Manico.plist")
        let profileId = "727E9E40-7EA1-4062-97F4-9CB5799FC027"
        let plistDict: [String: Any] = ["running-configuration-id": profileId]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .binary, options: 0)
        try plistData.write(to: plistURL)

        let dbURL = tempDir.appendingPathComponent("Manico.sqlite")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }

        let schemaSQL = """
        CREATE TABLE ZCONFIGURATION (Z_PK INTEGER PRIMARY KEY, Z_ENT INTEGER, Z_OPT INTEGER, ZMODE INTEGER, ZIDENTIFIER VARCHAR, ZNAME VARCHAR, ZSORTORDER INTEGER);
        CREATE TABLE ZACTION (Z_PK INTEGER PRIMARY KEY, Z_ENT INTEGER, Z_OPT INTEGER, ZSORTWEIGHT INTEGER, ZTYPE INTEGER, ZCONFIGURATION INTEGER, Z_FOK_CONFIGURATION INTEGER, ZBUNDLEID VARCHAR, ZNAME VARCHAR, ZTARGET VARCHAR, ZSHORTCUT BLOB, ZWEBAPPIDENTIFIER VARCHAR);
        INSERT INTO ZCONFIGURATION (Z_PK, ZMODE, ZIDENTIFIER, ZNAME, ZSORTORDER) VALUES (1, 0, 'DEFAULT', NULL, 0);
        INSERT INTO ZCONFIGURATION (Z_PK, ZMODE, ZIDENTIFIER, ZNAME, ZSORTORDER) VALUES (3, 2, '\(profileId)', 'Custom Profile 1', 2);
        """
        XCTAssertEqual(sqlite3_exec(db, schemaSQL, nil, nil, nil), SQLITE_OK)

        let shortcut1 = NSMutableDictionary(dictionary: [
            "modifierFlags": KeyCodeMap.nsOptionMask,
            "keyCode": 19,
            "charactersIgnoringModifiers": "2",
            "characters": "™"
        ])
        let archive1 = try NSKeyedArchiver.archivedData(withRootObject: shortcut1, requiringSecureCoding: false)

        let insertSQL = "INSERT INTO ZACTION (Z_PK, ZSORTWEIGHT, ZTYPE, ZCONFIGURATION, ZBUNDLEID, ZNAME, ZTARGET, ZSHORTCUT) VALUES (?, ?, 0, 3, ?, ?, ?, ?)"
        var stmt: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil), SQLITE_OK)

        // Row 1: bound shortcut
        sqlite3_bind_int(stmt, 1, 10)
        sqlite3_bind_int(stmt, 2, 0)
        sqlite3_bind_text(stmt, 3, "com.googlecode.iterm2", -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(stmt, 4, "iTerm", -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(stmt, 5, "/Applications/iTerm.app", -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        _ = archive1.withUnsafeBytes { bytes in
            sqlite3_bind_blob(stmt, 6, bytes.baseAddress, Int32(archive1.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
        sqlite3_reset(stmt)

        // Row 2: unbound app
        sqlite3_bind_int(stmt, 1, 11)
        sqlite3_bind_int(stmt, 2, 1)
        sqlite3_bind_null(stmt, 3)
        sqlite3_bind_text(stmt, 4, "WeChat", -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(stmt, 5, "/Applications/WeChat.app", -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_null(stmt, 6)
        XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
        sqlite3_finalize(stmt)

        let importer = ManicoImporter(plistURL: plistURL, databaseURL: dbURL)
        let result = try importer.importConfiguration()

        XCTAssertEqual(result.profileId, profileId)
        XCTAssertEqual(result.profileName, "Custom Profile 1")
        XCTAssertEqual(result.shortcuts.count, 2)
        XCTAssertEqual(result.boundCount, 1)
        XCTAssertEqual(result.unboundCount, 1)
        XCTAssertEqual(result.shortcuts[0].name, "iTerm")
        XCTAssertEqual(result.shortcuts[0].keyCode, 19)
        XCTAssertEqual(result.shortcuts[0].modifierFlags, KeyCodeMap.nsOptionMask)
        XCTAssertEqual(result.shortcuts[0].formattedShortcut, "⌥2")
        XCTAssertFalse(result.shortcuts[1].isBound)
    }
}
