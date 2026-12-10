import Foundation

public struct OmniBarConfig: Codable, Equatable, Sendable {
    public var version: Int
    public var shortcuts: [AppShortcut]
    public var menuBar: MenuBarConfig
    public var hudEnabled: Bool
    public var hudHoldDelayMs: Int
    public var toggleHideIfFrontmost: Bool
    public var importedFromManico: Bool
    public var importedFromVanilla: Bool

    public init(
        version: Int = 1,
        shortcuts: [AppShortcut] = [],
        menuBar: MenuBarConfig = MenuBarConfig(),
        hudEnabled: Bool = true,
        hudHoldDelayMs: Int = 180,
        toggleHideIfFrontmost: Bool = true,
        importedFromManico: Bool = false,
        importedFromVanilla: Bool = false
    ) {
        self.version = version
        self.shortcuts = shortcuts
        self.menuBar = menuBar
        self.hudEnabled = hudEnabled
        self.hudHoldDelayMs = hudHoldDelayMs
        self.toggleHideIfFrontmost = toggleHideIfFrontmost
        self.importedFromManico = importedFromManico
        self.importedFromVanilla = importedFromVanilla
    }
}
