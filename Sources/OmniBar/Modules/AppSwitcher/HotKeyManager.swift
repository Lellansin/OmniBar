import AppKit
import Carbon
import Foundation
import OmniBarCore

final class HotKeyManager {
    private static let signature: OSType = 0x4F4D4E42 // OMNB

    private enum RegisteredAction {
        case app(AppShortcut)
        case window(WindowAction)
        case launcherToggle
        case clipboardToggle
    }

    private var eventHandlerRef: EventHandlerRef?
    private var registeredHotKeys: [UInt32: (ref: EventHotKeyRef, action: RegisteredAction)] = [:]
    private var nextId: UInt32 = 1

    private var appSwitcherEnabled = true
    private var shortcuts: [AppShortcut] = []
    private var windowManagerConfig: WindowManagerConfig = WindowManagerConfig()
    private var launcherConfig: LauncherConfig = LauncherConfig()
    private var clipboardConfig: ClipboardConfig = ClipboardConfig()
    private var hudEnabled = true
    private var hudHoldDelayMs = 180
    private var toggleHideIfFrontmost = true

    var onWindowAction: ((WindowAction) -> Void)?
    var onLauncherToggle: (() -> Void)?
    var onClipboardToggle: (() -> Void)?

    private let hudWindow = SwitcherHUDWindow()
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
    private var hudTimer: Timer?

    init() {
        installCarbonHandler()
        installModifierMonitors()
    }

    deinit {
        unregisterAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
        if let monitor = globalFlagsMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = localFlagsMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func apply(config: OmniBarConfig) {
        self.appSwitcherEnabled = config.appSwitcherEnabled
        self.shortcuts = config.shortcuts
        self.windowManagerConfig = config.windowManager
        self.launcherConfig = config.launcher
        self.clipboardConfig = config.clipboard
        self.hudEnabled = config.hudEnabled
        self.hudHoldDelayMs = config.hudHoldDelayMs
        self.toggleHideIfFrontmost = config.toggleHideIfFrontmost
        if !appSwitcherEnabled || !hudEnabled {
            cancelHUDTimerAndDismiss()
        }
        reregisterShortcuts()
    }

    func showHUDNow() {
        guard appSwitcherEnabled else { return }
        hudWindow.show(shortcuts: shortcuts) { [weak self] shortcut in
            guard let self else { return }
            AppLauncher.activateOrLaunch(shortcut, toggleHideIfFrontmost: self.toggleHideIfFrontmost)
        }
    }

    private func installCarbonHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, eventRef, userData -> OSStatus in
                guard let userData, let eventRef else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr else { return err }
                manager.handleHotKey(id: hotKeyID.id)
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
        if status != noErr {
            AppLogger.shared.log("HotKeyManager: InstallEventHandler failed with status \(status)")
        }
    }

    private func installModifierMonitors() {
        globalFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            DispatchQueue.main.async {
                self?.handleFlagsChanged(event)
            }
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(event)
            return event
        }
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        guard appSwitcherEnabled && hudEnabled else {
            cancelHUDTimerAndDismiss()
            return
        }
        let relevant = event.modifierFlags.intersection([.option, .command, .control, .shift])
        if relevant == [.option] {
            if hudTimer == nil && !hudWindow.isVisible {
                let delay = max(0.05, Double(hudHoldDelayMs) / 1000.0)
                hudTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                    self?.showHUDNow()
                }
            }
        } else {
            cancelHUDTimerAndDismiss()
        }
    }

    private func cancelHUDTimerAndDismiss() {
        hudTimer?.invalidate()
        hudTimer = nil
        if hudWindow.isVisible {
            hudWindow.dismiss()
        }
    }

    private func unregisterAll() {
        for (_, entry) in registeredHotKeys {
            UnregisterEventHotKey(entry.ref)
        }
        registeredHotKeys.removeAll()
    }

    private func registerOne(keyCode: Int, modifierFlags: Int, action: RegisteredAction) -> OSStatus {
        let id = nextId
        nextId &+= 1
        if nextId == 0 { nextId = 1 }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let carbonMods = KeyCodeMap.carbonModifiers(from: modifierFlags)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode),
            carbonMods,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            registeredHotKeys[id] = (ref, action)
        }
        return status
    }

    private func reregisterShortcuts() {
        unregisterAll()
        let boundApps = appSwitcherEnabled ? shortcuts.filter(\.isBound) : []
        let boundWindows = windowManagerConfig.enabled ? windowManagerConfig.shortcuts.filter(\.isBound) : []

        var appSuccess = 0
        var windowSuccess = 0
        var launcherStatus = "disabled"
        var clipboardStatus = "disabled"
        var failures: [String] = []

        if launcherConfig.enabled,
           let lCode = launcherConfig.toggleKeyCode,
           let lMods = launcherConfig.toggleModifierFlags {
            let status = registerOne(keyCode: lCode, modifierFlags: lMods, action: .launcherToggle)
            if status == noErr {
                launcherStatus = "ok(\(launcherConfig.formattedShortcut))"
            } else {
                launcherStatus = "err(\(status))"
                failures.append("Launcher (\(launcherConfig.formattedShortcut)): OSStatus \(status)")
            }
        }

        if clipboardConfig.enabled,
           let cCode = clipboardConfig.toggleKeyCode,
           let cMods = clipboardConfig.toggleModifierFlags {
            let status = registerOne(keyCode: cCode, modifierFlags: cMods, action: .clipboardToggle)
            if status == noErr {
                clipboardStatus = "ok(\(clipboardConfig.formattedShortcut))"
            } else {
                clipboardStatus = "err(\(status))"
                failures.append("Clipboard (\(clipboardConfig.formattedShortcut)): OSStatus \(status)")
            }
        }

        for shortcut in boundApps {
            guard let keyCode = shortcut.keyCode, let modifierFlags = shortcut.modifierFlags else { continue }
            let status = registerOne(keyCode: keyCode, modifierFlags: modifierFlags, action: .app(shortcut))
            if status == noErr {
                appSuccess += 1
            } else {
                failures.append("\(shortcut.name) (\(shortcut.formattedShortcut)): OSStatus \(status)")
            }
        }

        for shortcut in boundWindows {
            guard let keyCode = shortcut.keyCode, let modifierFlags = shortcut.modifierFlags else { continue }
            let status = registerOne(keyCode: keyCode, modifierFlags: modifierFlags, action: .window(shortcut.action))
            if status == noErr {
                windowSuccess += 1
            } else {
                failures.append("\(shortcut.action.rawValue) (\(shortcut.formattedShortcut)): OSStatus \(status)")
            }
        }

        if failures.isEmpty {
            AppLogger.shared.log(
                "HotKeyManager: Registered launcher=\(launcherStatus), clipboard=\(clipboardStatus), \(appSuccess)/\(boundApps.count) app shortcuts, " +
                "\(windowSuccess)/\(boundWindows.count) window shortcuts with no errors"
            )
        } else {
            AppLogger.shared.log(
                "HotKeyManager: Registered launcher=\(launcherStatus), clipboard=\(clipboardStatus), \(appSuccess)/\(boundApps.count) app shortcuts, " +
                "\(windowSuccess)/\(boundWindows.count) window shortcuts; failures: \(failures.joined(separator: "; "))"
            )
        }
    }

    private func handleHotKey(id: UInt32) {
        guard let entry = registeredHotKeys[id] else { return }
        switch entry.action {
        case .app(let shortcut):
            AppLogger.shared.log("HotKeyManager: Triggered \(shortcut.name) (\(shortcut.formattedShortcut))")
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.cancelHUDTimerAndDismiss()
                AppLauncher.activateOrLaunch(shortcut, toggleHideIfFrontmost: self.toggleHideIfFrontmost)
            }
        case .window(let action):
            AppLogger.shared.log("HotKeyManager: Triggered window action \(action.rawValue)")
            DispatchQueue.main.async { [weak self] in
                self?.onWindowAction?(action)
            }
        case .launcherToggle:
            AppLogger.shared.log("HotKeyManager: Triggered Launcher toggle")
            DispatchQueue.main.async { [weak self] in
                self?.onLauncherToggle?()
            }
        case .clipboardToggle:
            AppLogger.shared.log("HotKeyManager: Triggered Clipboard toggle")
            DispatchQueue.main.async { [weak self] in
                self?.onClipboardToggle?()
            }
        }
    }
}
