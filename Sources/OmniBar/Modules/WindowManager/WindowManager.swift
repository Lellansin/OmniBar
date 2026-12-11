import AppKit
import ApplicationServices
import Foundation
import OmniBarCore

@MainActor
final class WindowManager {
    private var undoStacks: [pid_t: [CGRect]] = [:]
    private var redoStacks: [pid_t: [CGRect]] = [:]
    private var hasPromptedThisLaunch = false
    private let maxHistoryPerApp = 20

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func perform(_ action: WindowAction, config: WindowManagerConfig) {
        guard config.enabled else { return }

        guard Self.isAccessibilityTrusted else {
            AppLogger.shared.log("WindowManager: Accessibility permission required for \(action.rawValue)")
            if !hasPromptedThisLaunch {
                hasPromptedThisLaunch = true
                Self.requestAccessibilityPermission()
            }
            return
        }

        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            AppLogger.shared.log("WindowManager: No frontmost application")
            return
        }
        let pid = frontApp.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)

        guard let windowElement = focusedWindow(for: appElement) else {
            AppLogger.shared.log("WindowManager: No accessible focused window for \(frontApp.localizedName ?? "pid \(pid)")")
            return
        }

        guard let currentAXFrame = getWindowFrame(windowElement) else {
            AppLogger.shared.log("WindowManager: Failed to read window frame for \(frontApp.localizedName ?? "pid \(pid)")")
            return
        }

        if action == .undoLastMove {
            guard var stack = undoStacks[pid], let previous = stack.popLast() else { return }
            undoStacks[pid] = stack
            pushFrame(currentAXFrame, to: &redoStacks[pid])
            _ = setWindowFrame(windowElement, appElement: appElement, axFrame: previous, currentAXFrame: currentAXFrame)
            return
        }

        if action == .redoLastMove {
            guard var stack = redoStacks[pid], let next = stack.popLast() else { return }
            redoStacks[pid] = stack
            pushFrame(currentAXFrame, to: &undoStacks[pid])
            _ = setWindowFrame(windowElement, appElement: appElement, axFrame: next, currentAXFrame: currentAXFrame)
            return
        }

        guard let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.screens.first?.frame.height else { return }
        let currentCocoaFrame = axToCocoa(currentAXFrame, primaryHeight: primaryHeight)
        let currentScreen = screenForWindow(cocoaFrame: currentCocoaFrame) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = currentScreen else { return }

        let targetCocoaFrame = computeTargetCocoaFrame(
            action: action,
            current: currentCocoaFrame,
            screen: screen,
            cycleHalvesToThirds: config.cycleHalvesToThirds
        )
        let targetAXFrame = cocoaToAX(targetCocoaFrame, primaryHeight: primaryHeight)

        pushFrame(currentAXFrame, to: &undoStacks[pid])
        redoStacks[pid] = []
        let enhancedUI = setWindowFrame(
            windowElement,
            appElement: appElement,
            axFrame: targetAXFrame,
            currentAXFrame: currentAXFrame
        )
        let actualAXFrame = getWindowFrame(windowElement)
        let appName = frontApp.localizedName ?? "pid \(pid)"
        AppLogger.shared.log(
            "WindowManager: \(action.rawValue) on \(appName) [\(screen.localizedName)] " +
            "target=\(targetAXFrame.integral) actual=\(actualAXFrame.map { "\($0.integral)" } ?? "nil") enhancedUI=\(enhancedUI)"
        )
    }

    private func pushFrame(_ frame: CGRect, to stack: inout [CGRect]?) {
        var list = stack ?? []
        list.append(frame)
        if list.count > maxHistoryPerApp {
            list.removeFirst(list.count - maxHistoryPerApp)
        }
        stack = list
    }

    private func focusedWindow(for appElement: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value) == .success,
           let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
            return (value as! AXUIElement)
        }
        var windowsValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
           let windows = windowsValue as? [AXUIElement],
           let first = windows.first {
            return first
        }
        return nil
    }

    private func getWindowFrame(_ window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posRef as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }

    private func setWindowFrame(
        _ window: AXUIElement,
        appElement: AXUIElement,
        axFrame: CGRect,
        currentAXFrame: CGRect
    ) -> Bool {
        let enhancedKey = "AXEnhancedUserInterface" as CFString
        var enhancedRef: CFTypeRef?
        var wasEnhancedUI = false
        if AXUIElementCopyAttributeValue(appElement, enhancedKey, &enhancedRef) == .success,
           let boolVal = enhancedRef as? Bool, boolVal {
            wasEnhancedUI = true
            AXUIElementSetAttributeValue(appElement, enhancedKey, kCFBooleanFalse)
        }
        defer {
            if wasEnhancedUI {
                AXUIElementSetAttributeValue(appElement, enhancedKey, kCFBooleanTrue)
            }
        }

        var origin = axFrame.origin
        var size = axFrame.size
        let posVal = AXValueCreate(.cgPoint, &origin)
        let sizeVal = AXValueCreate(.cgSize, &size)

        if axFrame.width < currentAXFrame.width || axFrame.height < currentAXFrame.height {
            if let sizeVal {
                AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
            }
        }
        if let posVal {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
        return wasEnhancedUI
    }

    private func axToCocoa(_ axRect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: axRect.origin.x,
            y: primaryHeight - axRect.origin.y - axRect.size.height,
            width: axRect.size.width,
            height: axRect.size.height
        )
    }

    private func cocoaToAX(_ cocoaRect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(
            x: cocoaRect.origin.x,
            y: primaryHeight - cocoaRect.maxY,
            width: cocoaRect.size.width,
            height: cocoaRect.size.height
        )
    }

    private func screenForWindow(cocoaFrame: CGRect) -> NSScreen? {
        let screens = NSScreen.screens
        var bestScreen: NSScreen?
        var bestArea: CGFloat = 0
        for screen in screens {
            let intersection = screen.frame.intersection(cocoaFrame)
            if !intersection.isNull {
                let area = intersection.width * intersection.height
                if area > bestArea {
                    bestArea = area
                    bestScreen = screen
                }
            }
        }
        if let bestScreen { return bestScreen }
        let center = CGPoint(x: cocoaFrame.midX, y: cocoaFrame.midY)
        return screens.first(where: { $0.frame.contains(center) })
    }

    private func approxEqual(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 12) -> Bool {
        abs(a.origin.x - b.origin.x) <= tolerance &&
        abs(a.origin.y - b.origin.y) <= tolerance &&
        abs(a.size.width - b.size.width) <= tolerance &&
        abs(a.size.height - b.size.height) <= tolerance
    }

    private func computeTargetCocoaFrame(
        action: WindowAction,
        current: CGRect,
        screen: NSScreen,
        cycleHalvesToThirds: Bool
    ) -> CGRect {
        let v = screen.visibleFrame.integral

        func leftRect(_ fraction: CGFloat) -> CGRect {
            CGRect(x: v.minX, y: v.minY, width: floor(v.width * fraction), height: v.height)
        }
        func rightRect(_ fraction: CGFloat) -> CGRect {
            let w = floor(v.width * fraction)
            return CGRect(x: v.maxX - w, y: v.minY, width: w, height: v.height)
        }
        func topRect(_ fraction: CGFloat) -> CGRect {
            let h = floor(v.height * fraction)
            return CGRect(x: v.minX, y: v.maxY - h, width: v.width, height: h)
        }
        func bottomRect(_ fraction: CGFloat) -> CGRect {
            CGRect(x: v.minX, y: v.minY, width: v.width, height: floor(v.height * fraction))
        }

        switch action {
        case .moveToLeftHalf:
            let half = leftRect(0.5)
            if cycleHalvesToThirds {
                let twoThirds = leftRect(2.0 / 3.0)
                let oneThird = leftRect(1.0 / 3.0)
                if approxEqual(current, half) { return twoThirds }
                if approxEqual(current, twoThirds) { return oneThird }
            }
            return half

        case .moveToRightHalf:
            let half = rightRect(0.5)
            if cycleHalvesToThirds {
                let twoThirds = rightRect(2.0 / 3.0)
                let oneThird = rightRect(1.0 / 3.0)
                if approxEqual(current, half) { return twoThirds }
                if approxEqual(current, twoThirds) { return oneThird }
            }
            return half

        case .moveToTopHalf:
            let half = topRect(0.5)
            if cycleHalvesToThirds {
                let twoThirds = topRect(2.0 / 3.0)
                let oneThird = topRect(1.0 / 3.0)
                if approxEqual(current, half) { return twoThirds }
                if approxEqual(current, twoThirds) { return oneThird }
            }
            return half

        case .moveToBottomHalf:
            let half = bottomRect(0.5)
            if cycleHalvesToThirds {
                let twoThirds = bottomRect(2.0 / 3.0)
                let oneThird = bottomRect(1.0 / 3.0)
                if approxEqual(current, half) { return twoThirds }
                if approxEqual(current, twoThirds) { return oneThird }
            }
            return half

        case .moveToFullscreen:
            return v

        case .moveToCenter:
            let w = min(current.width, v.width)
            let h = min(current.height, v.height)
            return CGRect(
                x: round(v.minX + (v.width - w) / 2),
                y: round(v.minY + (v.height - h) / 2),
                width: w,
                height: h
            )

        case .moveToUpperLeft:
            let w = floor(v.width / 2)
            let h = floor(v.height / 2)
            return CGRect(x: v.minX, y: v.maxY - h, width: w, height: h)

        case .moveToUpperRight:
            let w = floor(v.width / 2)
            let h = floor(v.height / 2)
            return CGRect(x: v.maxX - w, y: v.maxY - h, width: w, height: h)

        case .moveToLowerLeft:
            let w = floor(v.width / 2)
            let h = floor(v.height / 2)
            return CGRect(x: v.minX, y: v.minY, width: w, height: h)

        case .moveToLowerRight:
            let w = floor(v.width / 2)
            let h = floor(v.height / 2)
            return CGRect(x: v.maxX - w, y: v.minY, width: w, height: h)

        case .moveToNextThird, .moveToPreviousThird:
            let thirdW = floor(v.width / 3.0)
            let thirds = [
                CGRect(x: v.minX, y: v.minY, width: thirdW, height: v.height),
                CGRect(x: v.minX + thirdW, y: v.minY, width: thirdW, height: v.height),
                CGRect(x: v.maxX - thirdW, y: v.minY, width: thirdW, height: v.height)
            ]
            if let idx = thirds.firstIndex(where: { approxEqual(current, $0) }) {
                let nextIdx = action == .moveToNextThird ? (idx + 1) % 3 : (idx + 2) % 3
                return thirds[nextIdx]
            }
            return action == .moveToNextThird ? thirds[0] : thirds[2]

        case .moveToNextDisplay, .moveToPreviousDisplay:
            let screens = NSScreen.screens
            guard screens.count > 1,
                  let idx = screens.firstIndex(of: screen) else {
                return current
            }
            let nextIdx = action == .moveToNextDisplay
                ? (idx + 1) % screens.count
                : (idx - 1 + screens.count) % screens.count
            let targetV = screens[nextIdx].visibleFrame.integral
            let relCenterX = v.width > 0 ? (current.midX - v.minX) / v.width : 0.5
            let relCenterY = v.height > 0 ? (current.midY - v.minY) / v.height : 0.5
            let relW = v.width > 0 ? min(1.0, current.width / v.width) : 1.0
            let relH = v.height > 0 ? min(1.0, current.height / v.height) : 1.0
            let newW: CGFloat = current.width > targetV.width
                ? min(targetV.width, max(min(200, targetV.width), round(targetV.width * relW)))
                : current.width
            let newH: CGFloat = current.height > targetV.height
                ? min(targetV.height, max(min(150, targetV.height), round(targetV.height * relH)))
                : current.height
            let desiredX = round(targetV.minX + relCenterX * targetV.width - newW / 2)
            let desiredY = round(targetV.minY + relCenterY * targetV.height - newH / 2)
            let newX = min(max(targetV.minX, desiredX), targetV.maxX - newW)
            let newY = min(max(targetV.minY, desiredY), targetV.maxY - newH)
            return CGRect(x: newX, y: newY, width: newW, height: newH)

        case .makeLarger:
            let step: CGFloat = 30
            let expanded = current.insetBy(dx: -step, dy: -step)
            return expanded.intersection(v)

        case .makeSmaller:
            let step: CGFloat = 30
            let minW: CGFloat = min(200, v.width)
            let minH: CGFloat = min(150, v.height)
            let newW = max(minW, current.width - step * 2)
            let newH = max(minH, current.height - step * 2)
            let newX = round(current.midX - newW / 2)
            let newY = round(current.midY - newH / 2)
            return CGRect(x: newX, y: newY, width: newW, height: newH)

        case .undoLastMove, .redoLastMove:
            return current
        }
    }
}
