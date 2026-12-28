import AppKit
import Foundation
import OmniBarCore
import ServiceManagement

@MainActor
final class MenuBarController: NSObject {
    static let toggleAutosaveName = "omnibar_toggle"
    static let separatorAutosaveName = "omnibar_separator"

    private var toggleItem: NSStatusItem?
    private var separatorItem: NSStatusItem?
    private var config: MenuBarConfig = MenuBarConfig()
    private(set) var isCollapsed: Bool = true
    private var autoHideTimer: Timer?

    private var isCommandHeldForDrag: Bool = false
    private var forceShowSeparatorForDrag: Bool = false
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?

    var onOpenLauncher: (() -> Void)?
    var onOpenClipboard: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onShowHUD: (() -> Void)?
    var onReimport: (() -> Void)?
    var onQuit: (() -> Void)?

    func apply(config: MenuBarConfig, forceApplyPreferredPositions: Bool = false) {
        self.config = config

        if !config.enabled {
            teardownItems()
            return
        }

        if forceApplyPreferredPositions {
            teardownItems()
        }

        let defaults = UserDefaults.standard
        if forceApplyPreferredPositions || defaults.object(forKey: "NSStatusItem Preferred Position \(Self.toggleAutosaveName)") == nil,
           let togglePos = config.togglePreferredPosition {
            defaults.set(togglePos, forKey: "NSStatusItem Preferred Position \(Self.toggleAutosaveName)")
        }
        if forceApplyPreferredPositions || defaults.object(forKey: "NSStatusItem Preferred Position \(Self.separatorAutosaveName)") == nil,
           let sepPos = config.separatorPreferredPosition {
            defaults.set(sepPos, forKey: "NSStatusItem Preferred Position \(Self.separatorAutosaveName)")
        }

        if toggleItem == nil || separatorItem == nil {
            setupItems(startCollapsed: config.startCollapsed)
        } else {
            updateExpandedSeparatorAppearance()
            scheduleAutoHideIfNeeded()
        }
    }

    func toggleCollapsed() {
        setCollapsed(!isCollapsed)
    }

    func setCollapsed(_ collapsed: Bool) {
        isCollapsed = collapsed
        autoHideTimer?.invalidate()
        autoHideTimer = nil

        guard let toggleItem, let separatorItem else { return }

        if collapsed {
            separatorItem.length = 10000
            separatorItem.button?.image = nil
            separatorItem.button?.title = ""
            toggleItem.button?.image = makeToggleChevronImage(
                systemName: "chevron.left",
                accessibilityDescription: "Expand hidden menu bar items"
            )
            toggleItem.button?.toolTip = "OmniBar: Expand menu bar (Right-click for menu)"
        } else {
            updateExpandedSeparatorAppearance()
            toggleItem.button?.image = makeToggleChevronImage(
                systemName: "chevron.right",
                accessibilityDescription: "Collapse menu bar items"
            )
            toggleItem.button?.toolTip = "OmniBar: Collapse menu bar (Hold ⌘ to reveal & drag separator)"
            scheduleAutoHideIfNeeded()
        }
    }

    private func makeToggleChevronImage(systemName: String, accessibilityDescription: String) -> NSImage? {
        let base = NSImage(
            systemSymbolName: systemName,
            accessibilityDescription: accessibilityDescription
        )
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        let image = base?.withSymbolConfiguration(symbolConfig)
        image?.isTemplate = true
        return image
    }

    private func updateExpandedSeparatorAppearance() {
        guard !isCollapsed, let separatorItem else { return }
        let shouldHide = config.hideSeparatorWhenExpanded && !isCommandHeldForDrag && !forceShowSeparatorForDrag
        if shouldHide {
            separatorItem.length = 0
            separatorItem.button?.image = nil
            separatorItem.button?.title = ""
        } else {
            separatorItem.length = 18
            let dotImage = NSImage(
                systemSymbolName: "circle.fill",
                accessibilityDescription: "Menu bar separator"
            )
            let symbolConfig = NSImage.SymbolConfiguration(pointSize: 5, weight: .regular)
            separatorItem.button?.image = dotImage?.withSymbolConfiguration(symbolConfig)
            separatorItem.button?.title = ""
        }
    }

    private func setupItems(startCollapsed: Bool) {
        teardownItems()

        let sep = NSStatusBar.system.statusItem(withLength: 18)
        sep.autosaveName = Self.separatorAutosaveName
        sep.button?.appearsDisabled = true

        let toggle = NSStatusBar.system.statusItem(withLength: 16)
        toggle.autosaveName = Self.toggleAutosaveName
        if let button = toggle.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(handleToggleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        self.separatorItem = sep
        self.toggleItem = toggle
        installCommandMonitor()
        setCollapsed(startCollapsed)

        let defaults = UserDefaults.standard
        let tPos = defaults.object(forKey: "NSStatusItem Preferred Position \(Self.toggleAutosaveName)") ?? "auto"
        let sPos = defaults.object(forKey: "NSStatusItem Preferred Position \(Self.separatorAutosaveName)") ?? "auto"
        AppLogger.shared.log(
            "MenuBarController: Initialized status items (togglePos=\(tPos), separatorPos=\(sPos), " +
            "collapsed=\(startCollapsed), hideSeparator=\(config.hideSeparatorWhenExpanded))"
        )
    }

    private func teardownItems() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        removeCommandMonitor()
        if let toggleItem {
            NSStatusBar.system.removeStatusItem(toggleItem)
            self.toggleItem = nil
        }
        if let separatorItem {
            NSStatusBar.system.removeStatusItem(separatorItem)
            self.separatorItem = nil
        }
    }

    private func installCommandMonitor() {
        removeCommandMonitor()
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let commandDown = event.modifierFlags.contains(.command)
            Task { @MainActor [weak self] in
                self?.handleCommandStateChanged(commandDown)
            }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let commandDown = event.modifierFlags.contains(.command)
            Task { @MainActor [weak self] in
                self?.handleCommandStateChanged(commandDown)
            }
            return event
        }
    }

    private func removeCommandMonitor() {
        if let monitor = globalFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            globalFlagsMonitor = nil
        }
        if let monitor = localFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            localFlagsMonitor = nil
        }
        isCommandHeldForDrag = false
    }

    private func handleCommandStateChanged(_ commandDown: Bool) {
        guard isCommandHeldForDrag != commandDown else { return }
        isCommandHeldForDrag = commandDown
        guard !isCollapsed else { return }
        updateExpandedSeparatorAppearance()
        if commandDown {
            autoHideTimer?.invalidate()
            autoHideTimer = nil
        } else {
            scheduleAutoHideIfNeeded()
        }
    }

    private func scheduleAutoHideIfNeeded() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        guard !isCollapsed, !isCommandHeldForDrag, !forceShowSeparatorForDrag,
              config.autoHide, config.autoHideDelay > 0 else { return }
        autoHideTimer = Timer.scheduledTimer(withTimeInterval: config.autoHideDelay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.setCollapsed(true)
            }
        }
    }

    @objc private func handleToggleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleCollapsed()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu(from: sender)
        } else {
            toggleCollapsed()
        }
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()

        let launcherItem = NSMenuItem(title: "Open Launcher", action: #selector(menuOpenLauncherAction), keyEquivalent: "")
        launcherItem.target = self
        menu.addItem(launcherItem)

        let clipboardItem = NSMenuItem(title: "Clipboard History", action: #selector(menuOpenClipboardAction), keyEquivalent: "")
        clipboardItem.target = self
        menu.addItem(clipboardItem)

        let toggleTitle = isCollapsed ? "Expand Menu Bar Items" : "Collapse Menu Bar Items"
        let toggleMenuItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggleAction), keyEquivalent: "")
        toggleMenuItem.target = self
        menu.addItem(toggleMenuItem)

        let dragDotItem = NSMenuItem(
            title: "Show Separator Dot (for ⌘-Drag)",
            action: #selector(menuToggleSeparatorDot),
            keyEquivalent: ""
        )
        dragDotItem.target = self
        dragDotItem.state = forceShowSeparatorForDrag ? .on : .off
        menu.addItem(dragDotItem)

        let hudItem = NSMenuItem(title: "Show App Switcher HUD", action: #selector(menuShowHUDAction), keyEquivalent: "")
        hudItem.target = self
        menu.addItem(hudItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(menuSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let reimportItem = NSMenuItem(title: "Re-import Local App Configs", action: #selector(menuReimportAction), keyEquivalent: "")
        reimportItem.target = self
        menu.addItem(reimportItem)

        let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: #selector(menuToggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem.target = self
        launchAtLoginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        menu.addItem(launchAtLoginItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit OmniBar", action: #selector(menuQuitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        toggleItem?.menu = menu
        button.performClick(nil)
        toggleItem?.menu = nil
    }

    @objc private func menuOpenLauncherAction() { onOpenLauncher?() }
    @objc private func menuOpenClipboardAction() { onOpenClipboard?() }
    @objc private func menuToggleAction() { toggleCollapsed() }
    @objc private func menuShowHUDAction() { onShowHUD?() }
    @objc private func menuSettingsAction() { onOpenSettings?() }
    @objc private func menuReimportAction() { onReimport?() }
    @objc private func menuQuitAction() { onQuit?() }

    @objc private func menuToggleSeparatorDot() {
        forceShowSeparatorForDrag.toggle()
        if forceShowSeparatorForDrag && isCollapsed {
            setCollapsed(false)
        } else {
            updateExpandedSeparatorAppearance()
            scheduleAutoHideIfNeeded()
        }
    }

    @objc private func menuToggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
                AppLogger.shared.log("MenuBarController: Disabled Launch at Login")
            } else {
                try SMAppService.mainApp.register()
                AppLogger.shared.log("MenuBarController: Enabled Launch at Login")
            }
        } catch {
            AppLogger.shared.log("MenuBarController: Launch at Login toggle failed: \(error.localizedDescription)")
        }
    }
}
