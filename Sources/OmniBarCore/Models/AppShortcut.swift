import Foundation

public struct AppShortcut: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var bundleIdentifier: String?
    public var appPath: String
    public var profileDirectory: String?
    public var profileDisplayName: String?
    public var keyCode: Int?
    public var modifierFlags: Int?
    public var keyDisplay: String?
    public var sortOrder: Int

    public init(
        id: UUID = UUID(),
        name: String,
        bundleIdentifier: String? = nil,
        appPath: String,
        profileDirectory: String? = nil,
        profileDisplayName: String? = nil,
        keyCode: Int? = nil,
        modifierFlags: Int? = nil,
        keyDisplay: String? = nil,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.appPath = appPath
        self.profileDirectory = profileDirectory
        self.profileDisplayName = profileDisplayName
        self.keyCode = keyCode
        self.modifierFlags = modifierFlags
        self.keyDisplay = keyDisplay
        self.sortOrder = sortOrder
    }

    public var isBound: Bool {
        keyCode != nil && modifierFlags != nil
    }

    public var formattedShortcut: String {
        KeyCodeMap.formatShortcut(keyCode: keyCode, modifierFlags: modifierFlags, keyDisplay: keyDisplay)
    }
}
