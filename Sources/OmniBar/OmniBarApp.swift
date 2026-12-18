import AppKit
import Foundation
import OmniBarCore
import ServiceManagement

@MainActor
final class OmniBarAppState: ObservableObject {
    @Published var config: OmniBarConfig
    @Published var migrationStatusMessage: String?
    @Published var configStatusMessage: String?
    @Published var menuBarStatusMessage: String?
    @Published var isAccessibilityTrusted: Bool = WindowManager.isAccessibilityTrusted
    @Published var isDefaultBrowser: Bool = BrowserRouter.isDefaultBrowser
    @Published var browserRouterStatusMessage: String?
    @Published var keyRemapperStatusMessage: String?
    @Published var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)
    @Published var workflows: [LoadedWorkflow] = []

    private let store = ConfigStore()
    private let launcherUsageStore = LauncherUsageStore()
    private let launcherUsageSaveQueue = DispatchQueue(label: "com.lellansin.omnibar.launcher.usage", qos: .utility)
    private var launcherUsageData = LauncherUsageData()
    private let workflowLoader = WorkflowLoader()
    private let hotKeyManager = HotKeyManager()
    private let menuBarController = MenuBarController()
    private let windowManager = WindowManager()
    let clipboardManager = ClipboardManager()
    let browserRouter = BrowserRouter()
    let keyRemapperManager = KeyRemapperManager()
    private let appIndex = AppIndex()
    private let launcherController = LauncherWindowController()
    private lazy var settingsController = SettingsWindowController(appState: self)
    private var shouldForceApplyImportedPositions = false

    var configFileURL: URL { store.configURL }

    init() {
        if store.exists, var loaded = try? store.load() {
            var updated = false
            if !loaded.importedFromSpectacle {
                do {
                    let spectacle = try SpectacleImporter().importConfiguration()
                    loaded.windowManager.shortcuts = spectacle.shortcuts
                    loaded.importedFromSpectacle = true
                    updated = true
                    AppLogger.shared.log(
                        "SpectacleImporter: Auto-migrated \(spectacle.boundCount) bound and \(spectacle.unboundCount) unbound window shortcuts"
                    )
                } catch {
                    AppLogger.shared.log("SpectacleImporter auto-migration skipped: \(error.localizedDescription)")
                }
            }
            self.config = loaded
            if updated {
                try? store.save(loaded)
            }
            AppLogger.shared.log(
                "Loaded existing config (\(loaded.shortcuts.filter(\.isBound).count) app, " +
                "\(loaded.windowManager.shortcuts.filter(\.isBound).count) window shortcuts)"
            )
        } else {
            let initial = Self.buildInitialMigratedConfig()
            self.config = initial
            self.shouldForceApplyImportedPositions = initial.importedFromVanilla
            do {
                try store.save(self.config)
                AppLogger.shared.log("Saved initial migrated config to \(store.configURL.path)")
            } catch {
                AppLogger.shared.log("Failed to save initial config: \(error.localizedDescription)")
            }
        }

        launcherController.configProvider = { [weak self] in
            self?.config ?? OmniBarConfig()
        }
        launcherController.appsProvider = { [weak self] in
            self?.appIndex.apps ?? []
        }
        launcherUsageData = launcherUsageStore.load()

        launcherController.workflowsProvider = { [weak self] in
            self?.workflows ?? []
        }
        launcherController.usageProvider = { [weak self] in
            self?.launcherUsageData ?? LauncherUsageData()
        }
        launcherController.onRecordUsage = { [weak self] itemID, query in
            self?.recordLauncherUsage(itemID: itemID, query: query)
        }
        launcherController.clipboardManagerProvider = { [weak self] in
            self?.clipboardManager
        }
        launcherController.onBuiltInAction = { [weak self] builtIn in
            guard let self else { return }
            switch builtIn {
            case .openClipboard:
                self.openClipboardInSharedPanel()
            case .openSettings:
                self.openSettings()
            case .toggleMenuBar:
                self.toggleMenuBar()
            case .showSwitcherHUD:
                self.showHUD()
            case .refreshAppIndex:
                self.appIndex.refresh()
            case .reloadWorkflows:
                self.reloadWorkflows()
            case .quitOmniBar:
                NSApp.terminate(nil)
            }
        }
        launcherController.onWindowAction = { [weak self] action in
            guard let self else { return }
            self.isAccessibilityTrusted = WindowManager.isAccessibilityTrusted
            self.windowManager.perform(action, config: self.config.windowManager)
        }

        hotKeyManager.onWindowAction = { [weak self] action in
            guard let self else { return }
            self.isAccessibilityTrusted = WindowManager.isAccessibilityTrusted
            self.windowManager.perform(action, config: self.config.windowManager)
        }
        hotKeyManager.onLauncherToggle = { [weak self] in
            self?.toggleLauncher()
        }
        hotKeyManager.onClipboardToggle = { [weak self] in
            self?.toggleClipboard()
        }

        menuBarController.onOpenLauncher = { [weak self] in
            self?.toggleLauncher()
        }
        menuBarController.onOpenClipboard = { [weak self] in
            self?.toggleClipboard()
        }
        menuBarController.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        menuBarController.onShowHUD = { [weak self] in
            self?.showHUD()
        }
        menuBarController.onReimport = { [weak self] in
            self?.reimportFromLocalApps()
        }
        menuBarController.onQuit = {
            NSApp.terminate(nil)
        }
    }

    func start() {
        isAccessibilityTrusted = WindowManager.isAccessibilityTrusted
        isDefaultBrowser = BrowserRouter.isDefaultBrowser
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        appIndex.refresh()
        reloadWorkflows()
        clipboardManager.start { [weak self] in
            self?.config.clipboard ?? ClipboardConfig()
        }
        hotKeyManager.apply(config: config)
        keyRemapperManager.apply(config: config.keyRemapper)
        let forcePositions = shouldForceApplyImportedPositions
        shouldForceApplyImportedPositions = false
        menuBarController.apply(
            config: config.menuBar,
            forceApplyPreferredPositions: forcePositions
        )
    }

    private func syncLiveMenuBarPositionsIntoConfig() {
        let defaults = UserDefaults.standard
        if let t = defaults.object(forKey: "NSStatusItem Preferred Position \(MenuBarController.toggleAutosaveName)") as? NSNumber {
            config.menuBar.togglePreferredPosition = t.doubleValue
        }
        if let sep = defaults.object(forKey: "NSStatusItem Preferred Position \(MenuBarController.separatorAutosaveName)") as? NSNumber {
            config.menuBar.separatorPreferredPosition = sep.doubleValue
        }
    }

    func saveAndApplyConfig() {
        syncLiveMenuBarPositionsIntoConfig()
        do {
            try store.save(config)
        } catch {
            AppLogger.shared.log("Config save failed: \(error.localizedDescription)")
        }
        hotKeyManager.apply(config: config)
        keyRemapperManager.apply(config: config.keyRemapper)
        menuBarController.apply(config: config.menuBar)
        clipboardManager.pruneIfNeeded()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            AppLogger.shared.log("Launch at Login update failed: \(error.localizedDescription)")
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func exportConfig(to url: URL) {
        syncLiveMenuBarPositionsIntoConfig()
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: url, options: .atomic)
            configStatusMessage = "Exported to \(url.lastPathComponent)"
            AppLogger.shared.log("Exported config to \(url.path)")
        } catch {
            configStatusMessage = "Export failed: \(error.localizedDescription)"
            AppLogger.shared.log("Export failed: \(error.localizedDescription)")
        }
    }

    func importConfig(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let imported = try JSONDecoder().decode(OmniBarConfig.self, from: data)
            self.config = imported
            try store.save(imported)
            hotKeyManager.apply(config: imported)
            keyRemapperManager.apply(config: imported.keyRemapper)
            menuBarController.apply(config: imported.menuBar, forceApplyPreferredPositions: true)
            configStatusMessage = "Imported config from \(url.lastPathComponent)"
            AppLogger.shared.log("Imported config from \(url.path)")
        } catch {
            configStatusMessage = "Import failed: \(error.localizedDescription)"
            AppLogger.shared.log("Import failed: \(error.localizedDescription)")
        }
    }

    func revealConfigInFinder() {
        if !store.exists {
            try? store.save(config)
        }
        NSWorkspace.shared.activateFileViewerSelecting([store.configURL])
    }

    func refreshAccessibilityStatus() {
        isAccessibilityTrusted = WindowManager.isAccessibilityTrusted
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        keyRemapperManager.apply(config: config.keyRemapper)
    }

    func requestAccessibilityPermission() {
        isAccessibilityTrusted = WindowManager.requestAccessibilityPermission()
    }

    func removeShortcut(id: UUID) {
        config.shortcuts.removeAll { $0.id == id }
        saveAndApplyConfig()
    }

    func showHUD() {
        hotKeyManager.showHUDNow()
    }

    private func recordLauncherUsage(itemID: String, query: String) {
        launcherUsageData.recordSelection(itemID: itemID, query: query)
        let snapshot = launcherUsageData
        let usageStore = self.launcherUsageStore
        launcherUsageSaveQueue.async {
            try? usageStore.save(snapshot)
        }
    }

    func toggleLauncher() {
        guard config.launcher.enabled else { return }
        if appIndex.apps.isEmpty {
            appIndex.refresh()
        }
        launcherController.toggle(mode: .launcher)
    }

    func toggleClipboard() {
        guard config.clipboard.enabled else { return }
        launcherController.toggle(mode: .clipboard)
    }

    func openClipboardInSharedPanel() {
        guard config.clipboard.enabled else { return }
        launcherController.switchToClipboardMode()
    }

    func clearUnpinnedClipboard() {
        clipboardManager.clearUnpinned()
    }

    func clearAllClipboard() {
        clipboardManager.clearAll()
    }

    func addCustomCommand(_ command: CustomCommand) {
        config.launcher.customCommands.append(command)
        saveAndApplyConfig()
    }

    func updateCustomCommand(_ command: CustomCommand) {
        if let idx = config.launcher.customCommands.firstIndex(where: { $0.id == command.id }) {
            config.launcher.customCommands[idx] = command
            saveAndApplyConfig()
        }
    }

    func removeCustomCommand(id: UUID) {
        config.launcher.customCommands.removeAll { $0.id == id }
        saveAndApplyConfig()
    }

    func reloadWorkflows() {
        try? workflowLoader.ensureDirectoryExists()
        workflows = workflowLoader.loadWorkflows()
        AppLogger.shared.log("WorkflowLoader: Loaded \(workflows.count) workflow(s)")
    }

    func setWorkflowEnabled(id: String, enabled: Bool) {
        guard let idx = workflows.firstIndex(where: { $0.id == id }) else { return }
        workflows[idx].manifest.enabled = enabled
        do {
            try workflowLoader.saveManifest(workflows[idx].manifest, in: workflows[idx].directoryURL)
        } catch {
            AppLogger.shared.log("Failed to save workflow \(id): \(error.localizedDescription)")
        }
    }

    func updateWorkflowEnv(id: String, key: String, value: String) {
        guard let idx = workflows.firstIndex(where: { $0.id == id }) else { return }
        workflows[idx].manifest.env[key] = value
        do {
            try workflowLoader.saveManifest(workflows[idx].manifest, in: workflows[idx].directoryURL)
        } catch {
            AppLogger.shared.log("Failed to save workflow env \(id): \(error.localizedDescription)")
        }
    }

    func openWorkflowsFolder() {
        try? workflowLoader.ensureDirectoryExists()
        NSWorkspace.shared.open(workflowLoader.workflowsDirectory)
    }

    func toggleMenuBar() {
        menuBarController.toggleCollapsed()
    }

    func applyMenuBarSpacing(_ preset: MenuBarSpacingPreset, refreshNow: Bool = true) {
        config.menuBar.spacingPreset = preset
        do {
            try store.save(config)
        } catch {
            AppLogger.shared.log("Config save failed: \(error.localizedDescription)")
        }
        MenuBarSpacingManager.apply(preset: preset, refreshMenuBar: refreshNow)
        if refreshNow {
            menuBarStatusMessage = "Applied \(preset.displayName) spacing and refreshed menu bar."
        } else {
            menuBarStatusMessage = "Applied \(preset.displayName) spacing."
        }
    }

    func handleIncomingURLs(_ urls: [URL]) {
        browserRouter.open(urls: urls, config: config.browserRouter)
    }

    func testRouteURL(_ url: URL) {
        browserRouter.open(urls: [url], config: config.browserRouter)
    }

    func refreshDefaultBrowserStatus() {
        isDefaultBrowser = BrowserRouter.isDefaultBrowser
    }

    func setAsDefaultBrowser() {
        BrowserRouter.requestSetAsDefaultBrowser { [weak self] isDefault in
            guard let self else { return }
            self.isDefaultBrowser = isDefault
            self.browserRouterStatusMessage = isDefault
                ? "OmniBar is now your default web browser."
                : "Confirm the prompt or select OmniBar in System Settings -> Desktop & Dock -> Default web browser."
        }
    }

    func importFromFinicky() {
        do {
            let result = try FinickyImporter.importConfiguration()
            config.browserRouter = result.config
            saveAndApplyConfig()
            browserRouterStatusMessage = "Imported \(result.rewriteCount) rewrite(s) & \(result.ruleCount) rule(s) from ~/.finicky.js"
            AppLogger.shared.log(
                "FinickyImporter: Imported \(result.rewriteCount) rewrite(s) and \(result.ruleCount) rule(s)"
            )
        } catch {
            browserRouterStatusMessage = error.localizedDescription
            AppLogger.shared.log("FinickyImporter failed: \(error.localizedDescription)")
        }
    }

    func importFromKarabiner() {
        do {
            let result = try KarabinerImporter.importConfiguration()
            var nextConfig = result.config
            keyRemapperManager.refreshKarabinerStatus { [weak self] karabinerRunning in
                guard let self else { return }
                nextConfig.enabled = !karabinerRunning
                self.config.keyRemapper = nextConfig
                self.config.importedFromKarabiner = true
                self.saveAndApplyConfig()
                if karabinerRunning {
                    self.keyRemapperStatusMessage = "Imported \(result.globalHIDCount) global HID, \(result.deviceHIDCount) device HID, & \(result.complexRuleCount) complex rules from '\(result.profileName)'. Quit Karabiner-Elements, then enable Key Remapper."
                } else {
                    self.keyRemapperStatusMessage = "Imported & enabled \(result.globalHIDCount) global HID, \(result.deviceHIDCount) device HID, & \(result.complexRuleCount) complex rules from '\(result.profileName)'."
                }
            }
            AppLogger.shared.log(
                "KarabinerImporter: Imported globalHID=\(result.globalHIDCount), deviceHID=\(result.deviceHIDCount), complex=\(result.complexRuleCount)"
            )
        } catch {
            keyRemapperStatusMessage = error.localizedDescription
            AppLogger.shared.log("KarabinerImporter failed: \(error.localizedDescription)")
        }
    }

    func moveBrowserRouteRule(from index: Int, offset: Int) {
        let target = index + offset
        guard config.browserRouter.rules.indices.contains(index),
              config.browserRouter.rules.indices.contains(target) else {
            return
        }
        config.browserRouter.rules.swapAt(index, target)
        saveAndApplyConfig()
    }

    func openSettings() {
        refreshAccessibilityStatus()
        settingsController.showWindowAndActivate()
    }

    func reimportFromLocalApps() {
        let migrated = Self.buildInitialMigratedConfig(existing: config)
        self.config = migrated
        do {
            try store.save(config)
        } catch {
            AppLogger.shared.log("Failed saving re-imported config: \(error.localizedDescription)")
        }
        hotKeyManager.apply(config: config)
        keyRemapperManager.apply(config: config.keyRemapper)
        menuBarController.apply(config: config.menuBar, forceApplyPreferredPositions: migrated.importedFromVanilla)
        let appBound = config.shortcuts.filter(\.isBound).count
        let winBound = config.windowManager.shortcuts.filter(\.isBound).count
        migrationStatusMessage = "Imported \(appBound) app & \(winBound) window shortcuts."
        AppLogger.shared.log(
            "Re-import complete: \(appBound) app shortcuts, \(winBound) window shortcuts, vanilla=\(migrated.importedFromVanilla)"
        )
    }

    static func buildInitialMigratedConfig(existing: OmniBarConfig? = nil) -> OmniBarConfig {
        var next = existing ?? OmniBarConfig()

        do {
            let manicoResult = try ManicoImporter().importConfiguration()
            next.shortcuts = manicoResult.shortcuts
            next.importedFromManico = true
            AppLogger.shared.log(
                "ManicoImporter: Imported profile \(manicoResult.profileName ?? manicoResult.profileId ?? "default") " +
                "with \(manicoResult.boundCount) bound and \(manicoResult.unboundCount) unbound apps"
            )
        } catch {
            AppLogger.shared.log("ManicoImporter skipped/failed: \(error.localizedDescription)")
        }

        do {
            let vanillaResult = try VanillaImporter().importConfiguration()
            if let togglePos = vanillaResult.togglePreferredPosition {
                next.menuBar.togglePreferredPosition = togglePos
            }
            if let sepPos = vanillaResult.separatorPreferredPosition {
                next.menuBar.separatorPreferredPosition = sepPos
            }
            next.importedFromVanilla = true
            AppLogger.shared.log(
                "VanillaImporter: Imported positions toggle=\(String(describing: vanillaResult.togglePreferredPosition)), " +
                "separator=\(String(describing: vanillaResult.separatorPreferredPosition))"
            )
        } catch {
            AppLogger.shared.log("VanillaImporter skipped/failed: \(error.localizedDescription)")
        }

        do {
            let spectacleResult = try SpectacleImporter().importConfiguration()
            next.windowManager.shortcuts = spectacleResult.shortcuts
            next.importedFromSpectacle = true
            AppLogger.shared.log(
                "SpectacleImporter: Imported \(spectacleResult.boundCount) bound and \(spectacleResult.unboundCount) unbound window shortcuts"
            )
        } catch {
            AppLogger.shared.log("SpectacleImporter skipped/failed: \(error.localizedDescription)")
        }

        return next
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: OmniBarAppState?
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        let state = OmniBarAppState()
        self.appState = state
        state.start()
        if !pendingURLs.isEmpty {
            let urls = pendingURLs
            pendingURLs.removeAll()
            state.handleIncomingURLs(urls)
        }
        AppLogger.shared.log("OmniBar started")
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let appState else {
            pendingURLs.append(contentsOf: urls)
            return
        }
        appState.handleIncomingURLs(urls)
    }

    func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        if userActivity.activityType == NSUserActivityTypeBrowsingWeb,
           let url = userActivity.webpageURL {
            self.application(application, open: [url])
            return true
        }
        return false
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit OmniBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppLogger.shared.log("OmniBar terminating")
    }
}
