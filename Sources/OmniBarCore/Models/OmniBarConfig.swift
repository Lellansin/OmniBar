import Foundation

public struct OmniBarConfig: Codable, Equatable, Sendable {
    public var version: Int
    public var appSwitcherEnabled: Bool
    public var shortcuts: [AppShortcut]
    public var menuBar: MenuBarConfig
    public var windowManager: WindowManagerConfig
    public var launcher: LauncherConfig
    public var clipboard: ClipboardConfig
    public var browserRouter: BrowserRouterConfig
    public var keyRemapper: KeyRemapperConfig
    public var hudEnabled: Bool
    public var hudHoldDelayMs: Int
    public var toggleHideIfFrontmost: Bool
    public var importedFromManico: Bool
    public var importedFromVanilla: Bool
    public var importedFromSpectacle: Bool
    public var importedFromKarabiner: Bool

    public init(
        version: Int = 1,
        appSwitcherEnabled: Bool = true,
        shortcuts: [AppShortcut] = [],
        menuBar: MenuBarConfig = MenuBarConfig(),
        windowManager: WindowManagerConfig = WindowManagerConfig(),
        launcher: LauncherConfig = LauncherConfig(),
        clipboard: ClipboardConfig = ClipboardConfig(),
        browserRouter: BrowserRouterConfig = BrowserRouterConfig(),
        keyRemapper: KeyRemapperConfig = KeyRemapperConfig(),
        hudEnabled: Bool = true,
        hudHoldDelayMs: Int = 180,
        toggleHideIfFrontmost: Bool = true,
        importedFromManico: Bool = false,
        importedFromVanilla: Bool = false,
        importedFromSpectacle: Bool = false,
        importedFromKarabiner: Bool = false
    ) {
        self.version = version
        self.appSwitcherEnabled = appSwitcherEnabled
        self.shortcuts = shortcuts
        self.menuBar = menuBar
        self.windowManager = windowManager
        self.launcher = launcher
        self.clipboard = clipboard
        self.browserRouter = browserRouter
        self.keyRemapper = keyRemapper
        self.hudEnabled = hudEnabled
        self.hudHoldDelayMs = hudHoldDelayMs
        self.toggleHideIfFrontmost = toggleHideIfFrontmost
        self.importedFromManico = importedFromManico
        self.importedFromVanilla = importedFromVanilla
        self.importedFromSpectacle = importedFromSpectacle
        self.importedFromKarabiner = importedFromKarabiner
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        self.appSwitcherEnabled = try container.decodeIfPresent(Bool.self, forKey: .appSwitcherEnabled) ?? true
        self.shortcuts = try container.decodeIfPresent([AppShortcut].self, forKey: .shortcuts) ?? []
        self.menuBar = try container.decodeIfPresent(MenuBarConfig.self, forKey: .menuBar) ?? MenuBarConfig()
        self.windowManager = try container.decodeIfPresent(WindowManagerConfig.self, forKey: .windowManager) ?? WindowManagerConfig()
        self.launcher = try container.decodeIfPresent(LauncherConfig.self, forKey: .launcher) ?? LauncherConfig()
        self.clipboard = try container.decodeIfPresent(ClipboardConfig.self, forKey: .clipboard) ?? ClipboardConfig()
        self.browserRouter = try container.decodeIfPresent(BrowserRouterConfig.self, forKey: .browserRouter) ?? BrowserRouterConfig()
        self.keyRemapper = try container.decodeIfPresent(KeyRemapperConfig.self, forKey: .keyRemapper) ?? KeyRemapperConfig()
        self.hudEnabled = try container.decodeIfPresent(Bool.self, forKey: .hudEnabled) ?? true
        self.hudHoldDelayMs = try container.decodeIfPresent(Int.self, forKey: .hudHoldDelayMs) ?? 180
        self.toggleHideIfFrontmost = try container.decodeIfPresent(Bool.self, forKey: .toggleHideIfFrontmost) ?? true
        self.importedFromManico = try container.decodeIfPresent(Bool.self, forKey: .importedFromManico) ?? false
        self.importedFromVanilla = try container.decodeIfPresent(Bool.self, forKey: .importedFromVanilla) ?? false
        self.importedFromSpectacle = try container.decodeIfPresent(Bool.self, forKey: .importedFromSpectacle) ?? false
        self.importedFromKarabiner = try container.decodeIfPresent(Bool.self, forKey: .importedFromKarabiner) ?? false
    }
}
