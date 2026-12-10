import Foundation
import SQLite3

public struct ManicoImportResult: Sendable, Equatable {
    public let profileId: String?
    public let profileName: String?
    public let shortcuts: [AppShortcut]
    public let boundCount: Int
    public let unboundCount: Int

    public init(
        profileId: String?,
        profileName: String?,
        shortcuts: [AppShortcut],
        boundCount: Int,
        unboundCount: Int
    ) {
        self.profileId = profileId
        self.profileName = profileName
        self.shortcuts = shortcuts
        self.boundCount = boundCount
        self.unboundCount = unboundCount
    }
}

public enum ManicoImporterError: Error, LocalizedError {
    case databaseNotFound(String)
    case databaseOpenFailed(String)
    case queryFailed(String)
    case noConfigurationFound

    public var errorDescription: String? {
        switch self {
        case .databaseNotFound(let path):
            return "Manico database not found at \(path)"
        case .databaseOpenFailed(let message):
            return "Failed to open Manico database: \(message)"
        case .queryFailed(let message):
            return "Manico SQLite query failed: \(message)"
        case .noConfigurationFound:
            return "No configuration profile found in Manico database"
        }
    }
}

public struct ManicoImporter: Sendable {
    public let plistURL: URL
    public let databaseURL: URL

    public init(
        plistURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/im.manico.Manico.plist"),
        databaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/im.manico.Manico/Manico.sqlite")
    ) {
        self.plistURL = plistURL
        self.databaseURL = databaseURL
    }

    public func importConfiguration() throws -> ManicoImportResult {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            throw ManicoImporterError.databaseNotFound(databaseURL.path)
        }

        let runningConfigId = readRunningConfigurationId()

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniBar-ManicoImport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempDB = tempDir.appendingPathComponent("Manico.sqlite")
        try FileManager.default.copyItem(at: databaseURL, to: tempDB)
        for suffix in ["-wal", "-shm"] {
            let sidecar = URL(fileURLWithPath: databaseURL.path + suffix)
            if FileManager.default.fileExists(atPath: sidecar.path) {
                let dest = URL(fileURLWithPath: tempDB.path + suffix)
                try? FileManager.default.copyItem(at: sidecar, to: dest)
            }
        }

        var db: OpaquePointer?
        let openResult = sqlite3_open_v2(tempDB.path, &db, SQLITE_OPEN_READONLY, nil)
        guard openResult == SQLITE_OK, let db else {
            let errMsg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "code \(openResult)"
            if let db { sqlite3_close(db) }
            throw ManicoImporterError.databaseOpenFailed(errMsg)
        }
        defer { sqlite3_close(db) }

        let config = try selectConfiguration(db: db, preferredId: runningConfigId)
        let shortcuts = try loadActions(db: db, configPK: config.pk)

        let boundCount = shortcuts.filter(\.isBound).count
        let unboundCount = shortcuts.count - boundCount

        return ManicoImportResult(
            profileId: config.identifier,
            profileName: config.name,
            shortcuts: shortcuts,
            boundCount: boundCount,
            unboundCount: unboundCount
        )
    }

    private func readRunningConfigurationId() -> String? {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return plist["running-configuration-id"] as? String
    }

    private struct ConfigRow {
        let pk: Int64
        let mode: Int
        let identifier: String?
        let name: String?
    }

    private func selectConfiguration(db: OpaquePointer, preferredId: String?) throws -> ConfigRow {
        let sql = "SELECT Z_PK, ZMODE, ZIDENTIFIER, ZNAME FROM ZCONFIGURATION ORDER BY ZSORTORDER ASC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ManicoImporterError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        var rows: [ConfigRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pk = sqlite3_column_int64(stmt, 0)
            let mode = Int(sqlite3_column_int(stmt, 1))
            let identifier = columnString(stmt, index: 2)
            let name = columnString(stmt, index: 3)
            rows.append(ConfigRow(pk: pk, mode: mode, identifier: identifier, name: name))
        }

        if let preferredId, let matched = rows.first(where: { $0.identifier == preferredId }) {
            return matched
        }
        if let highestMode = rows.max(by: { $0.mode < $1.mode }) {
            return highestMode
        }
        throw ManicoImporterError.noConfigurationFound
    }

    private func loadActions(db: OpaquePointer, configPK: Int64) throws -> [AppShortcut] {
        let sql = """
        SELECT ZSORTWEIGHT, ZTYPE, ZBUNDLEID, ZNAME, ZTARGET, ZSHORTCUT
        FROM ZACTION
        WHERE ZCONFIGURATION = ?
        ORDER BY ZSORTWEIGHT ASC, Z_PK ASC
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw ManicoImporterError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_int64(stmt, 1, configPK)

        var results: [AppShortcut] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let sortWeight = Int(sqlite3_column_int(stmt, 0))
            var bundleId = columnString(stmt, index: 2)
            let rawName = columnString(stmt, index: 3)
            let target = columnString(stmt, index: 4) ?? ""
            let shortcutData = columnData(stmt, index: 5)

            if (bundleId == nil || bundleId?.isEmpty == true), !target.isEmpty {
                bundleId = Bundle(path: target)?.bundleIdentifier
            }

            let name: String
            if let rawName, !rawName.isEmpty {
                name = rawName
            } else if !target.isEmpty {
                name = URL(fileURLWithPath: target).deletingPathExtension().lastPathComponent
            } else {
                name = bundleId ?? "Unknown"
            }

            let decoded = shortcutData.flatMap(Self.decodeShortcutArchive)

            results.append(AppShortcut(
                name: name,
                bundleIdentifier: bundleId,
                appPath: target,
                keyCode: decoded?.keyCode,
                modifierFlags: decoded?.modifierFlags,
                keyDisplay: decoded?.charactersIgnoringModifiers,
                sortOrder: sortWeight
            ))
        }
        return results
    }

    private func columnString(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: ptr)
    }

    private func columnData(_ stmt: OpaquePointer, index: Int32) -> Data? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let bytes = sqlite3_column_blob(stmt, index) else {
            return nil
        }
        let count = Int(sqlite3_column_bytes(stmt, index))
        guard count > 0 else { return nil }
        return Data(bytes: bytes, count: count)
    }

    public struct DecodedShortcut: Equatable {
        public let modifierFlags: Int
        public let keyCode: Int
        public let charactersIgnoringModifiers: String?
    }

    public static func decodeShortcutArchive(_ data: Data) -> DecodedShortcut? {
        let classes: [AnyClass] = [
            NSDictionary.self,
            NSMutableDictionary.self,
            NSString.self,
            NSNumber.self
        ]
        guard let object = try? NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: data),
              let dict = object as? [String: Any] else {
            return nil
        }
        guard let keyCode = (dict["keyCode"] as? NSNumber)?.intValue,
              let rawModifiers = (dict["modifierFlags"] as? NSNumber)?.intValue else {
            return nil
        }
        let modifiers = rawModifiers & KeyCodeMap.nsRelevantMask
        guard modifiers != 0 else { return nil }
        let chars = dict["charactersIgnoringModifiers"] as? String
        return DecodedShortcut(
            modifierFlags: modifiers,
            keyCode: keyCode,
            charactersIgnoringModifiers: chars
        )
    }
}
