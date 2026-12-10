import AppKit
import Foundation
import OmniBarCore
import UniformTypeIdentifiers

enum AppLauncher {
    static func runningApp(for shortcut: AppShortcut) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications
        if let bundleId = shortcut.bundleIdentifier, !bundleId.isEmpty,
           let match = running.first(where: { $0.bundleIdentifier == bundleId }) {
            return match
        }
        if !shortcut.appPath.isEmpty {
            let targetURL = URL(fileURLWithPath: shortcut.appPath).resolvingSymlinksInPath().standardizedFileURL
            if let match = running.first(where: { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL == targetURL }) {
                return match
            }
            if let bundleId = Bundle(path: shortcut.appPath)?.bundleIdentifier,
               let match = running.first(where: { $0.bundleIdentifier == bundleId }) {
                return match
            }
        }
        return nil
    }

    static func appURL(for shortcut: AppShortcut) -> URL? {
        if !shortcut.appPath.isEmpty && FileManager.default.fileExists(atPath: shortcut.appPath) {
            return URL(fileURLWithPath: shortcut.appPath).resolvingSymlinksInPath()
        }
        if let bundleId = shortcut.bundleIdentifier, !bundleId.isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            return url
        }
        return nil
    }

    static func icon(for shortcut: AppShortcut) -> NSImage {
        if let url = appURL(for: shortcut) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }

    static func activateOrLaunch(_ shortcut: AppShortcut, toggleHideIfFrontmost: Bool) {
        let running = runningApp(for: shortcut)
        if let running,
           toggleHideIfFrontmost,
           NSWorkspace.shared.frontmostApplication?.processIdentifier == running.processIdentifier {
            running.hide()
            return
        }

        if let running, running.isHidden {
            running.unhide()
        }

        guard let url = appURL(for: shortcut) else {
            if let running {
                running.activate()
            } else {
                AppLogger.shared.log("AppLauncher: Cannot locate app for \(shortcut.name) (\(shortcut.appPath))")
            }
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error {
                AppLogger.shared.log("AppLauncher: Failed to open \(shortcut.name): \(error.localizedDescription)")
                if let running {
                    DispatchQueue.main.async {
                        running.activate()
                    }
                }
            }
        }
    }
}
