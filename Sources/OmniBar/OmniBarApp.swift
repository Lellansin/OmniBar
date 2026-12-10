import AppKit
import Foundation
import OmniBarCore

@MainActor
final class OmniBarAppState: ObservableObject {
    @Published var config: OmniBarConfig
    @Published var migrationStatusMessage: String?

    private let store = ConfigStore()
    private let hotKeyManager = HotKeyManager()
    private let menuBarController = MenuBarController()
    private lazy var settingsController = SettingsWindowController(appState: self)

    init() {
        if store.exists, let loaded = try? store.load() {
            self.config = loaded
            AppLogger.shared.log("Loaded existing config (\(loaded.shortcuts.filter(\.isBound).count) bound shortcuts)")
        } else {
            self.config = Self.buildInitialMigratedConfig()
            do {
                try store.save(self.config)
                AppLogger.shared.log("Saved initial migrated config to \(store.configURL.path)")
            } catch {
                AppLogger.shared.log("Failed to save initial config: \(error.localizedDescription)")
            }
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
        hotKeyManager.apply(config: config)
        menuBarController.apply(
            config: config.menuBar,
            forceApplyPreferredPositions: config.importedFromVanilla
        )
    }

    func saveAndApplyConfig() {
        do {
            try store.save(config)
        } catch {
            AppLogger.shared.log("Config save failed: \(error.localizedDescription)")
        }
        hotKeyManager.apply(config: config)
        menuBarController.apply(config: config.menuBar)
    }

    func removeShortcut(id: UUID) {
        config.shortcuts.removeAll { $0.id == id }
        saveAndApplyConfig()
    }

    func showHUD() {
        hotKeyManager.showHUDNow()
    }

    func toggleMenuBar() {
        menuBarController.toggleCollapsed()
    }

    func openSettings() {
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
        menuBarController.apply(config: config.menuBar, forceApplyPreferredPositions: migrated.importedFromVanilla)
        let bound = config.shortcuts.filter(\.isBound).count
        migrationStatusMessage = "Imported \(bound) bound shortcuts (\(config.shortcuts.count) total)."
        AppLogger.shared.log("Re-import complete: \(bound) bound shortcuts, vanilla=\(migrated.importedFromVanilla)")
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

        return next
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: OmniBarAppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let state = OmniBarAppState()
        self.appState = state
        state.start()
        AppLogger.shared.log("OmniBar started")
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppLogger.shared.log("OmniBar terminating")
    }
}
