import AppKit
import ApplicationServices
import Foundation
import IOKit.hid
import OmniBarCore
import os

private final class TapSharedState: @unchecked Sendable {
    struct State {
        var rules: [KeyRemapRule] = []
        var frontmostBundleID: String?
        var activeRemaps: [UInt16: (toKeyCode: UInt16, toFlags: UInt64)] = [:]
        var tapPort: CFMachPort?
    }

    let syntheticMarker: Int64 = 0x4F4D4E49
    private let lock = OSAllocatedUnfairLock(initialState: State())

    func updateRules(_ rules: [KeyRemapRule]) {
        lock.withLock { state in
            state.rules = rules
            state.activeRemaps.removeAll()
        }
    }

    func updateFrontmostBundleID(_ bundleID: String?) {
        lock.withLock { state in
            state.frontmostBundleID = bundleID
        }
    }

    func setTapPort(_ port: CFMachPort?) {
        lock.withLock { state in
            state.tapPort = port
        }
    }

    func tapPort() -> CFMachPort? {
        lock.withLock { $0.tapPort }
    }

    func matchKeyDown(keyCode: UInt16, rawFlags: UInt64) -> KeyRemapMatch? {
        lock.withLock { state in
            guard let match = KeyRemapperEngine.matchComplexRule(
                keyCode: keyCode,
                rawCGFlags: rawFlags,
                frontmostBundleID: state.frontmostBundleID,
                rules: state.rules
            ) else {
                return nil
            }
            state.activeRemaps[keyCode] = (toKeyCode: match.toKeyCode, toFlags: match.outCGFlags)
            return match
        }
    }

    func consumeActiveRemapForKeyUp(keyCode: UInt16) -> (toKeyCode: UInt16, toFlags: UInt64)? {
        lock.withLock { state in
            state.activeRemaps.removeValue(forKey: keyCode)
        }
    }
}

@MainActor
final class KeyRemapperManager: ObservableObject {
    @Published private(set) var isTapActive: Bool = false
    @Published private(set) var isKarabinerRunning: Bool = false
    @Published private(set) var lastHIDApplySummary: String?

    private let sharedState = TapSharedState()
    private let hidQueue = DispatchQueue(label: "com.lellansin.omnibar.keyremapper.hid", qos: .utility)

    private var currentConfig = KeyRemapperConfig()
    private var tapRunLoopSource: CFRunLoopSource?
    private var workspaceActivateObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var hidManager: IOHIDManager?
    private var pendingHIDReapplyWorkItem: DispatchWorkItem?
    private var didApplyHIDMappings = false

    init() {
        sharedState.updateFrontmostBundleID(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        workspaceActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            Task { @MainActor [weak self] in
                self?.sharedState.updateFrontmostBundleID(bundleID)
            }
        }
        refreshKarabinerStatus()
    }

    deinit {
        if let observer = workspaceActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        if let source = tapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let port = sharedState.tapPort() {
            CFMachPortInvalidate(port)
        }
        if let manager = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    func refreshKarabinerStatus(completion: (@MainActor (Bool) -> Void)? = nil) {
        let appRunning = NSWorkspace.shared.runningApplications.contains { app in
            (app.bundleIdentifier ?? "").hasPrefix("org.pqrs.Karabiner")
        }
        hidQueue.async { [weak self] in
            let grabberRunning = Self.isKarabinerGrabberProcessRunning()
            let running = appRunning || grabberRunning
            Task { @MainActor [weak self] in
                self?.isKarabinerRunning = running
                completion?(running)
            }
        }
    }

    func apply(config: KeyRemapperConfig) {
        currentConfig = config
        sharedState.updateRules(config.enabled ? config.complexRules : [])
        refreshKarabinerStatus()

        if config.enabled {
            let needsTap = config.complexRules.contains(where: \.enabled)
            if needsTap && AXIsProcessTrusted() {
                startEventTapIfNeeded()
            } else {
                stopEventTap()
            }
            startHIDMonitorsIfNeeded()
            applyHIDMappingsNow(mappings: config.hidMappings)
        } else {
            stopEventTap()
            stopHIDMonitors()
            if didApplyHIDMappings {
                clearHIDMappingsNow()
            }
        }
    }

    func reapplyHIDMappings() {
        guard currentConfig.enabled else { return }
        applyHIDMappingsNow(mappings: currentConfig.hidMappings)
    }

    private func startEventTapIfNeeded() {
        guard sharedState.tapPort() == nil else {
            isTapActive = true
            return
        }

        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let userInfo = Unmanaged.passUnretained(sharedState).toOpaque()

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventTapCallback,
            userInfo: userInfo
        ) else {
            isTapActive = false
            AppLogger.shared.log("KeyRemapper: Failed to create CGEventTap (check Accessibility permission)")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        sharedState.setTapPort(port)
        tapRunLoopSource = source
        CGEvent.tapEnable(tap: port, enable: true)
        isTapActive = true
        AppLogger.shared.log("KeyRemapper: CGEventTap active")
    }

    private func stopEventTap() {
        if let source = tapRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            tapRunLoopSource = nil
        }
        if let port = sharedState.tapPort() {
            CFMachPortInvalidate(port)
            sharedState.setTapPort(nil)
        }
        isTapActive = false
    }

    private nonisolated static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let shared = Unmanaged<TapSharedState>.fromOpaque(userInfo).takeUnretainedValue()

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = shared.tapPort() {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == shared.syntheticMarker {
            return Unmanaged.passUnretained(event)
        }

        let rawKeyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))

        if type == .keyDown {
            let rawFlags = event.flags.rawValue
            guard let match = shared.matchKeyDown(keyCode: rawKeyCode, rawFlags: rawFlags) else {
                return Unmanaged.passUnretained(event)
            }
            guard let newEvent = CGEvent(
                keyboardEventSource: nil,
                virtualKey: match.toKeyCode,
                keyDown: true
            ) else {
                return Unmanaged.passUnretained(event)
            }
            newEvent.flags = CGEventFlags(rawValue: match.outCGFlags)
            newEvent.setIntegerValueField(
                .keyboardEventAutorepeat,
                value: event.getIntegerValueField(.keyboardEventAutorepeat)
            )
            newEvent.setIntegerValueField(.eventSourceUserData, value: shared.syntheticMarker)
            newEvent.post(tap: .cgSessionEventTap)
            return nil
        }

        if type == .keyUp {
            guard let active = shared.consumeActiveRemapForKeyUp(keyCode: rawKeyCode) else {
                return Unmanaged.passUnretained(event)
            }
            guard let newEvent = CGEvent(
                keyboardEventSource: nil,
                virtualKey: active.toKeyCode,
                keyDown: false
            ) else {
                return Unmanaged.passUnretained(event)
            }
            newEvent.flags = CGEventFlags(rawValue: active.toFlags)
            newEvent.setIntegerValueField(.eventSourceUserData, value: shared.syntheticMarker)
            newEvent.post(tap: .cgSessionEventTap)
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func startHIDMonitorsIfNeeded() {
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleHIDReapply()
                }
            }
        }

        if hidManager == nil {
            let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            let matching: [[String: Any]] = [
                [
                    kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
                    kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keyboard
                ]
            ]
            IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
            let context = Unmanaged.passUnretained(self).toOpaque()
            IOHIDManagerRegisterDeviceMatchingCallback(manager, Self.hidDeviceMatchedCallback, context)
            IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            let status = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            if status == kIOReturnSuccess {
                hidManager = manager
            } else {
                IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
                AppLogger.shared.log("KeyRemapper: IOHIDManagerOpen returned \(status)")
            }
        }
    }

    private func stopHIDMonitors() {
        pendingHIDReapplyWorkItem?.cancel()
        pendingHIDReapplyWorkItem = nil
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            wakeObserver = nil
        }
        if let manager = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
    }

    private nonisolated static let hidDeviceMatchedCallback: IOHIDDeviceCallback = { context, _, _, _ in
        guard let context else { return }
        let manager = Unmanaged<KeyRemapperManager>.fromOpaque(context).takeUnretainedValue()
        Task { @MainActor in
            manager.scheduleHIDReapply()
        }
    }

    private func scheduleHIDReapply() {
        guard currentConfig.enabled else { return }
        pendingHIDReapplyWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.currentConfig.enabled else { return }
            self.applyHIDMappingsNow(mappings: self.currentConfig.hidMappings)
        }
        pendingHIDReapplyWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func applyHIDMappingsNow(mappings: [HIDKeyMapping]) {
        let plan = KeyRemapperEngine.buildHIDPlan(from: mappings)
        if plan.global.isEmpty && plan.perDevice.isEmpty {
            if didApplyHIDMappings {
                clearHIDMappingsNow()
            } else {
                lastHIDApplySummary = "No active HID mappings"
            }
            return
        }

        didApplyHIDMappings = true
        hidQueue.async { [weak self] in
            var failureCount = 0
            if !Self.runHidutilSet(pairs: plan.global, matching: nil) {
                failureCount += 1
            }
            for device in plan.perDevice {
                let matching: [String: Any] = [
                    "VendorID": device.vendorID,
                    "ProductID": device.productID
                ]
                if !Self.runHidutilSet(pairs: device.pairs, matching: matching) {
                    failureCount += 1
                }
            }

            let summary: String
            if failureCount == 0 {
                summary = "Applied \(plan.global.count) global & \(plan.perDevice.count) device HID profile(s)"
            } else {
                summary = "Applied HID mappings with \(failureCount) hidutil error(s)"
            }
            Task { @MainActor [weak self] in
                self?.lastHIDApplySummary = summary
                AppLogger.shared.log("KeyRemapper: \(summary)")
            }
        }
    }

    private func clearHIDMappingsNow() {
        didApplyHIDMappings = false
        hidQueue.async { [weak self] in
            _ = Self.runHidutilSet(pairs: [], matching: nil)
            Task { @MainActor [weak self] in
                self?.lastHIDApplySummary = "Cleared HID mappings"
                AppLogger.shared.log("KeyRemapper: Cleared HID mappings")
            }
        }
    }

    private nonisolated static func runHidutilSet(pairs: [HIDMappingPair], matching: [String: Any]?) -> Bool {
        let mappingDicts: [[String: UInt64]] = pairs.map { pair in
            [
                "HIDKeyboardModifierMappingSrc": pair.src,
                "HIDKeyboardModifierMappingDst": pair.dst
            ]
        }
        let payloadObj: [String: Any] = ["UserKeyMapping": mappingDicts]
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payloadObj, options: []),
              let payloadString = String(data: payloadData, encoding: .utf8)
        else {
            return false
        }

        var args = ["property"]
        if let matching,
           let matchData = try? JSONSerialization.data(withJSONObject: matching, options: []),
           let matchString = String(data: matchData, encoding: .utf8) {
            args.append(contentsOf: ["--matching", matchString])
        }
        args.append(contentsOf: ["--set", payloadString])

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private nonisolated static func isKarabinerGrabberProcessRunning() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        process.arguments = ["-x", "karabiner_grabber"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
