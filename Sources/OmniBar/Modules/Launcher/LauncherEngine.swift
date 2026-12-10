import AppKit
import Foundation
import OmniBarCore
import SwiftUI

enum LauncherIcon {
    case app(path: String)
    case symbol(String, Color)
}

enum LauncherBuiltInAction {
    case openSettings
    case toggleMenuBar
    case showSwitcherHUD
    case refreshAppIndex
    case quitOmniBar
}

enum LauncherAction {
    case openApp(IndexedApp)
    case customCommand(CustomCommand, argument: String)
    case openURL(String)
    case copyResult(String)
    case builtIn(LauncherBuiltInAction)
    case windowAction(WindowAction)
    case webSearch(String)
}

struct LauncherItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let badge: String
    let icon: LauncherIcon
    let action: LauncherAction
    let score: Int
}

enum LauncherEngine {
    static func activeScriptFilterCommand(query: String, config: OmniBarConfig) -> (command: CustomCommand, argument: String)? {
        let parsed = LauncherMatcher.parseQuery(query)
        guard !parsed.keyword.isEmpty else { return nil }
        if let cmd = config.launcher.customCommands.first(where: {
            $0.kind == .scriptFilter &&
            $0.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == parsed.keyword
        }) {
            return (cmd, parsed.argument)
        }
        return nil
    }

    static func search(
        query: String,
        config: OmniBarConfig,
        apps: [IndexedApp]
    ) -> [LauncherItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let maxResults = max(4, config.launcher.maxResults)

        if trimmed.isEmpty {
            return defaultSuggestions(config: config, apps: apps, limit: maxResults)
        }

        var results: [LauncherItem] = []
        let parsed = LauncherMatcher.parseQuery(trimmed)

        // 1. Live calculator
        if let calcValue = LauncherMatcher.evaluateMath(trimmed) {
            results.append(LauncherItem(
                id: "calc-\(calcValue)",
                title: "= \(calcValue)",
                subtitle: "Calculator — press ↩ to copy result",
                badge: "Calc",
                icon: .symbol("equal.square.fill", .orange),
                action: .copyResult(calcValue),
                score: 2000
            ))
        }

        // 2. Custom Commands
        for cmd in config.launcher.customCommands {
            let kw = cmd.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let cmdScore: Int?
            if !kw.isEmpty && parsed.keyword == kw {
                cmdScore = 1500
            } else {
                let s1 = LauncherMatcher.fuzzyScore(query: trimmed, target: cmd.keyword)
                let s2 = LauncherMatcher.fuzzyScore(query: trimmed, target: cmd.title)
                let s3 = LauncherMatcher.fuzzyScore(query: trimmed, target: cmd.subtitle).map { $0 - 150 }
                cmdScore = [s1, s2, s3].compactMap { $0 }.max()
            }

            if let score = cmdScore {
                let arg = (parsed.keyword == kw) ? parsed.argument : ""
                let dynamicSubtitle: String
                if !arg.isEmpty {
                    let preview = LauncherMatcher.substituteQuery(
                        template: cmd.payload,
                        query: arg,
                        urlEncode: cmd.kind == .url
                    )
                    dynamicSubtitle = "\(cmd.title) → \(preview)"
                } else {
                    let base = cmd.subtitle.isEmpty ? cmd.payload : cmd.subtitle
                    dynamicSubtitle = kw.isEmpty ? base : "[\(kw)] \(base)"
                }

                results.append(LauncherItem(
                    id: "cmd-\(cmd.id.uuidString)",
                    title: cmd.title,
                    subtitle: dynamicSubtitle,
                    badge: cmd.kind.displayName,
                    icon: .symbol(cmd.iconName, .accentColor),
                    action: .customCommand(cmd, argument: arg),
                    score: score
                ))
            }
        }

        // 3. Installed Applications
        let runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let pinnedPaths = Set(config.shortcuts.map {
            URL(fileURLWithPath: $0.appPath).resolvingSymlinksInPath().standardizedFileURL.path
        })

        for app in apps {
            if let baseScore = LauncherMatcher.fuzzyScore(query: trimmed, target: app.name) {
                var score = baseScore
                if let bid = app.bundleIdentifier, runningBundleIDs.contains(bid) {
                    score += 45
                }
                let canonical = URL(fileURLWithPath: app.path).resolvingSymlinksInPath().standardizedFileURL.path
                if pinnedPaths.contains(canonical) {
                    score += 25
                }
                let isRunning = app.bundleIdentifier.map { runningBundleIDs.contains($0) } ?? false
                results.append(LauncherItem(
                    id: "app-\(app.id)",
                    title: app.name,
                    subtitle: isRunning ? "Running • \(app.path)" : app.path,
                    badge: "App",
                    icon: .app(path: app.path),
                    action: .openApp(app),
                    score: score
                ))
            }
        }

        // 4. Built-in OmniBar commands
        let builtIns: [(id: String, title: String, subtitle: String, icon: String, action: LauncherBuiltInAction)] = [
            ("builtin-settings", "OmniBar Settings", "Configure shortcuts, launcher, and menu bar", "gearshape.fill", .openSettings),
            ("builtin-menubar", "Toggle Menu Bar Items", "Expand or collapse hidden menu bar icons", "menubar.rectangle", .toggleMenuBar),
            ("builtin-hud", "Show App Switcher HUD", "Display configured app switcher overlay", "square.grid.3x3.fill", .showSwitcherHUD),
            ("builtin-reindex", "Refresh Application Index", "Rescan installed applications", "arrow.clockwise", .refreshAppIndex),
            ("builtin-quit", "Quit OmniBar", "Exit OmniBar completely", "power", .quitOmniBar)
        ]
        for entry in builtIns {
            if let score = LauncherMatcher.fuzzyScore(query: trimmed, target: entry.title) {
                results.append(LauncherItem(
                    id: entry.id,
                    title: entry.title,
                    subtitle: entry.subtitle,
                    badge: "OmniBar",
                    icon: .symbol(entry.icon, .purple),
                    action: .builtIn(entry.action),
                    score: score - 30
                ))
            }
        }

        // 5. Window Management actions
        if config.windowManager.enabled {
            for action in WindowAction.allCases {
                let target = "Window \(action.displayName)"
                if let score = LauncherMatcher.fuzzyScore(query: trimmed, target: target)
                    ?? LauncherMatcher.fuzzyScore(query: trimmed, target: action.displayName) {
                    results.append(LauncherItem(
                        id: "win-\(action.rawValue)",
                        title: "Window: \(action.displayName)",
                        subtitle: "Resize or move frontmost window",
                        badge: "Window",
                        icon: .symbol("macwindow.on.rectangle", .teal),
                        action: .windowAction(action),
                        score: score - 60
                    ))
                }
            }
        }

        results.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        var limited = Array(results.prefix(maxResults))

        // 6. Fallback web search when nothing exact matched
        if limited.isEmpty || (limited.first?.score ?? 0) < 900 {
            if limited.count < maxResults {
                limited.append(LauncherItem(
                    id: "fallback-google",
                    title: "Search Google for \"\(trimmed)\"",
                    subtitle: "Open in default browser",
                    badge: "Web",
                    icon: .symbol("magnifyingglass.circle.fill", .blue),
                    action: .webSearch(trimmed),
                    score: 10
                ))
            }
        }

        return limited
    }

    private static func defaultSuggestions(
        config: OmniBarConfig,
        apps: [IndexedApp],
        limit: Int
    ) -> [LauncherItem] {
        var items: [LauncherItem] = []

        for cmd in config.launcher.customCommands.prefix(4) {
            let kw = cmd.keyword.isEmpty ? "" : "[\(cmd.keyword)] "
            items.append(LauncherItem(
                id: "cmd-\(cmd.id.uuidString)",
                title: cmd.title,
                subtitle: "\(kw)\(cmd.subtitle.isEmpty ? cmd.payload : cmd.subtitle)",
                badge: cmd.kind.displayName,
                icon: .symbol(cmd.iconName, .accentColor),
                action: .customCommand(cmd, argument: ""),
                score: 500
            ))
        }

        let appByCanonical = Dictionary(
            apps.map {
                (URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().standardizedFileURL.path, $0)
            },
            uniquingKeysWith: { first, _ in first }
        )
        for shortcut in config.shortcuts.prefix(6) {
            let canonical = URL(fileURLWithPath: shortcut.appPath).resolvingSymlinksInPath().standardizedFileURL.path
            if let indexed = appByCanonical[canonical] {
                items.append(LauncherItem(
                    id: "app-\(indexed.id)",
                    title: indexed.name,
                    subtitle: indexed.path,
                    badge: "App",
                    icon: .app(path: indexed.path),
                    action: .openApp(indexed),
                    score: 400
                ))
            }
        }

        return Array(items.prefix(limit))
    }
}
