import AppKit
import Foundation
import OmniBarCore

enum MenuBarSpacingManager {
    static func apply(preset: MenuBarSpacingPreset, refreshMenuBar: Bool) {
        if let spacing = preset.spacingValue, let padding = preset.selectionPaddingValue {
            _ = runProcess("/usr/bin/defaults", arguments: [
                "-currentHost", "write", "-globalDomain", "NSStatusItemSpacing", "-int", "\(spacing)"
            ])
            _ = runProcess("/usr/bin/defaults", arguments: [
                "-currentHost", "write", "-globalDomain", "NSStatusItemSelectionPadding", "-int", "\(padding)"
            ])
            AppLogger.shared.log(
                "MenuBarSpacingManager: Applied preset=\(preset.rawValue) (spacing=\(spacing), padding=\(padding))"
            )
        } else {
            _ = runProcess("/usr/bin/defaults", arguments: [
                "-currentHost", "delete", "-globalDomain", "NSStatusItemSpacing"
            ])
            _ = runProcess("/usr/bin/defaults", arguments: [
                "-currentHost", "delete", "-globalDomain", "NSStatusItemSelectionPadding"
            ])
            AppLogger.shared.log("MenuBarSpacingManager: Restored System Default menu bar spacing")
        }

        if refreshMenuBar {
            _ = runProcess("/usr/bin/killall", arguments: ["ControlCenter", "SystemUIServer"])
            AppLogger.shared.log("MenuBarSpacingManager: Refreshed ControlCenter and SystemUIServer")
        }
    }

    static func notchRightSpaceWidth() -> CGFloat? {
        for screen in NSScreen.screens where screen.safeAreaInsets.top > 0 {
            if let area = screen.auxiliaryTopRightArea {
                return area.width
            }
        }
        return nil
    }

    @discardableResult
    private static func runProcess(_ launchPath: String, arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            AppLogger.shared.log("MenuBarSpacingManager: Failed running \(launchPath): \(error.localizedDescription)")
            return -1
        }
    }
}
