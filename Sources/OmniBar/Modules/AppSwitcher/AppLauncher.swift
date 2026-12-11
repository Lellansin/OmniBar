import AppKit
import ApplicationServices
import Foundation
import OmniBarCore
import UniformTypeIdentifiers

enum AppLauncher {
    private static var hasPromptedAccessibilityThisLaunch = false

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
        if let profileDir = shortcut.profileDirectory?.trimmingCharacters(in: .whitespacesAndNewlines),
           !profileDir.isEmpty {
            activateOrLaunchProfile(shortcut, profileDirectory: profileDir, toggleHideIfFrontmost: toggleHideIfFrontmost)
            return
        }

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

    private static func activateOrLaunchProfile(
        _ shortcut: AppShortcut,
        profileDirectory: String,
        toggleHideIfFrontmost: Bool
    ) {
        let running = runningApp(for: shortcut)
        let isFrontmost = running.map {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == $0.processIdentifier
        } ?? false

        if let running {
            guard AXIsProcessTrusted() else {
                AppLogger.shared.log("AppLauncher: Accessibility permission required to switch Chrome profile '\(profileDirectory)' without opening a new window")
                if !hasPromptedAccessibilityThisLaunch {
                    hasPromptedAccessibilityThisLaunch = true
                    Task { @MainActor in
                        WindowManager.requestAccessibilityPermission()
                    }
                }
                if running.isHidden {
                    running.unhide()
                }
                running.activate()
                return
            }

            let candidates = profileMenuCandidates(for: shortcut, profileDirectory: profileDirectory)
            if let match = findProfileMenuItem(for: running, candidates: candidates) {
                if isFrontmost && match.isChecked {
                    if toggleHideIfFrontmost {
                        running.hide()
                    }
                    return
                }

                let wasHidden = running.isHidden
                if wasHidden {
                    running.unhide()
                }
                running.activate()

                if wasHidden {
                    let matchTitle = match.title
                    let matchElement = match.element
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        let targetElement = findProfileMenuItem(for: running, candidates: candidates)?.element ?? matchElement
                        let err = AXUIElementPerformAction(targetElement, kAXPressAction as CFString)
                        if err == .success {
                            AppLogger.shared.log("AppLauncher: Switched Chrome profile via menu to '\(matchTitle)' (\(profileDirectory))")
                        } else {
                            AppLogger.shared.log("AppLauncher: AXPress after unhide on Chrome profile '\(matchTitle)' returned \(err.rawValue)")
                        }
                    }
                    return
                }

                let err = AXUIElementPerformAction(match.element, kAXPressAction as CFString)
                if err == .success {
                    AppLogger.shared.log("AppLauncher: Switched Chrome profile via menu to '\(match.title)' (\(profileDirectory))")
                    return
                }
                AppLogger.shared.log("AppLauncher: AXPress on Chrome profile '\(match.title)' returned \(err.rawValue), falling back to CLI")
            }

            if running.isHidden {
                running.unhide()
            }
            running.activate()
            if let url = appURL(for: shortcut) ?? running.bundleURL {
                launchChromeProcessForwarder(appURL: url, profileDirectory: profileDirectory)
            }
            return
        }

        guard let url = appURL(for: shortcut) else {
            AppLogger.shared.log("AppLauncher: Cannot locate app for \(shortcut.name) (\(shortcut.appPath))")
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.arguments = ["--profile-directory=\(profileDirectory)"]
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error {
                AppLogger.shared.log("AppLauncher: Failed to launch \(shortcut.name) [\(profileDirectory)]: \(error.localizedDescription)")
            }
        }
    }

    private static func profileMenuCandidates(for shortcut: AppShortcut, profileDirectory: String) -> [String] {
        var candidates: [String] = []
        if let profile = ChromeProfileReader.loadProfiles().first(where: { $0.directory == profileDirectory }) {
            candidates.append(contentsOf: profile.menuCandidates)
        }
        if let displayName = shortcut.profileDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !displayName.isEmpty,
           !candidates.contains(where: { $0.caseInsensitiveCompare(displayName) == .orderedSame }) {
            candidates.append(displayName)
        }
        return candidates
    }

    private static func findProfileMenuItem(
        for running: NSRunningApplication,
        candidates: [String]
    ) -> (element: AXUIElement, title: String, isChecked: Bool)? {
        guard !candidates.isEmpty else { return nil }
        let appElement = AXUIElementCreateApplication(running.processIdentifier)
        var menuBarObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarObj) == .success,
              let menuBar = menuBarObj else {
            return nil
        }

        let topItems = axChildren(of: menuBar as! AXUIElement)
        let profileMenuTitles: Set<String> = ["profiles", "个人资料", "people", "用户"]
        guard let profilesBarItem = topItems.first(where: { item in
            let title = axStringAttribute(item, kAXTitleAttribute as String)?.lowercased() ?? ""
            return profileMenuTitles.contains(title)
        }) else {
            return nil
        }

        let subMenus = axChildren(of: profilesBarItem)
        guard let profilesMenu = subMenus.first else { return nil }
        let menuItems = axChildren(of: profilesMenu)

        var parsedItems: [(element: AXUIElement, title: String, isChecked: Bool)] = []
        for item in menuItems {
            guard let title = axStringAttribute(item, kAXTitleAttribute as String),
                  !title.isEmpty else {
                continue
            }
            let mark = axStringAttribute(item, kAXMenuItemMarkCharAttribute as String) ?? ""
            parsedItems.append((item, title, !mark.isEmpty))
        }

        // Pass 1: exact case-insensitive match in candidate priority order
        for candidate in candidates {
            if let hit = parsedItems.first(where: { $0.title.caseInsensitiveCompare(candidate) == .orderedSame }) {
                return hit
            }
        }

        // Pass 2: Chromium formats signed-in profiles as "<Given> (<ProfileName>)"
        for candidate in candidates {
            let suffix = "(\(candidate))".lowercased()
            if let hit = parsedItems.first(where: { $0.title.lowercased().hasSuffix(suffix) }) {
                return hit
            }
        }

        return nil
    }

    private static func axChildren(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let array = value as? [AXUIElement] else {
            return []
        }
        return array
    }

    private static func axStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private static func launchChromeProcessForwarder(appURL: URL, profileDirectory: String) {
        guard let execURL = Bundle(url: appURL)?.executableURL else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = execURL
            process.arguments = ["--profile-directory=\(profileDirectory)"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
        }
    }
}
