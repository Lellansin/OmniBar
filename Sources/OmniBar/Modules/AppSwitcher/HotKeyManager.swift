import AppKit
import Carbon
import Foundation
import OmniBarCore

final class HotKeyManager {
    private static let signature: OSType = 0x4F4D4E42 // OMNB

    private var eventHandlerRef: EventHandlerRef?
    private var registeredHotKeys: [UInt32: (ref: EventHotKeyRef, shortcut: AppShortcut)] = [:]
    private var nextId: UInt32 = 1

    private var shortcuts: [AppShortcut] = []
    private var hudEnabled = true
    private var hudHoldDelayMs = 180
    private var toggleHideIfFrontmost = true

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
        self.shortcuts = config.shortcuts
        self.hudEnabled = config.hudEnabled
        self.hudHoldDelayMs = config.hudHoldDelayMs
        self.toggleHideIfFrontmost = config.toggleHideIfFrontmost
        reregisterShortcuts()
    }

    func showHUDNow() {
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
        guard hudEnabled else {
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

    private func reregisterShortcuts() {
        unregisterAll()
        let bound = shortcuts.filter(\.isBound)
        var successCount = 0
        var failures: [String] = []

        for shortcut in bound {
            guard let keyCode = shortcut.keyCode, let modifierFlags = shortcut.modifierFlags else { continue }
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
                registeredHotKeys[id] = (ref, shortcut)
                successCount += 1
            } else {
                failures.append("\(shortcut.name) (\(shortcut.formattedShortcut)): OSStatus \(status)")
            }
        }

        if failures.isEmpty {
            AppLogger.shared.log("HotKeyManager: Registered \(successCount)/\(bound.count) shortcuts with no errors")
        } else {
            AppLogger.shared.log("HotKeyManager: Registered \(successCount)/\(bound.count) shortcuts; failures: \(failures.joined(separator: "; "))")
        }
    }

    private func handleHotKey(id: UInt32) {
        guard let entry = registeredHotKeys[id] else { return }
        AppLogger.shared.log("HotKeyManager: Triggered \(entry.shortcut.name) (\(entry.shortcut.formattedShortcut))")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.cancelHUDTimerAndDismiss()
            AppLauncher.activateOrLaunch(entry.shortcut, toggleHideIfFrontmost: self.toggleHideIfFrontmost)
        }
    }
}
