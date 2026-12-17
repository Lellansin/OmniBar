import AppKit
import Foundation
import OmniBarCore
import SwiftUI

enum LauncherIcon {
    case app(path: String)
    case symbol(String, Color)
}

enum LauncherBuiltInAction {
    case openClipboard
    case openSettings
    case toggleMenuBar
    case showSwitcherHUD
    case refreshAppIndex
    case reloadWorkflows
    case quitOmniBar
}

enum LauncherAction {
    case openApp(IndexedApp)
    case customCommand(CustomCommand, argument: String)
    case triggerKeyword(String)
    case openURL(String)
    case copyResult(String)
    case runShell(command: String, title: String, workingDirectory: String?, env: [String: String], copyOutput: Bool, dismissImmediately: Bool = false)
    case builtIn(LauncherBuiltInAction)
    case windowAction(WindowAction)
    case webSearch(String)
}

struct ActiveScriptFilter {
    let id: String
    let title: String
    let keyword: String
    let subtitle: String
    let script: String
    let actionURLTemplate: String?
    let iconName: String
    let workingDirectory: String?
    let env: [String: String]
    let requireSpace: Bool
    let debounceMs: Int?
    let preserveOrder: Bool
}

struct LauncherItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let badge: String
    let icon: LauncherIcon
    let action: LauncherAction
    let altAction: LauncherAction?
    let altHint: String?
    var score: Int

    init(
        id: String,
        title: String,
        subtitle: String,
        badge: String,
        icon: LauncherIcon,
        action: LauncherAction,
        altAction: LauncherAction? = nil,
        altHint: String? = nil,
        score: Int
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.icon = icon
        self.action = action
        self.altAction = altAction
        self.altHint = altHint
        self.score = score
    }
}

enum LauncherEngine {
    static func activeScriptFilterCommand(
        query: String,
        config: OmniBarConfig,
        workflows: [LoadedWorkflow]
    ) -> (filter: ActiveScriptFilter, argument: String)? {
        let parsed = LauncherMatcher.parseQuery(query)
        guard !parsed.keyword.isEmpty else { return nil }
        let leftTrimmed = String(query.drop(while: { $0.isWhitespace }))
        let hasSpaceAfterKeyword = leftTrimmed.contains(where: { $0.isWhitespace })

        if let cmd = config.launcher.customCommands.first(where: {
            $0.kind == .scriptFilter &&
            $0.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == parsed.keyword
        }) {
            let filter = ActiveScriptFilter(
                id: "cmd-\(cmd.id.uuidString)",
                title: cmd.title,
                keyword: cmd.keyword,
                subtitle: cmd.subtitle,
                script: cmd.payload,
                actionURLTemplate: cmd.actionURLTemplate,
                iconName: cmd.iconName,
                workingDirectory: nil,
                env: [:],
                requireSpace: false,
                debounceMs: nil,
                preserveOrder: false
            )
            return (filter, parsed.argument)
        }

        for wf in workflows where wf.manifest.enabled {
            if let trigger = wf.manifest.triggers.first(where: {
                $0.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == parsed.keyword
            }) {
                if trigger.requireSpace && !hasSpaceAfterKeyword {
                    continue
                }
                let filter = ActiveScriptFilter(
                    id: "wf-\(wf.manifest.id)-\(trigger.keyword)",
                    title: trigger.title,
                    keyword: trigger.keyword,
                    subtitle: trigger.subtitle,
                    script: trigger.script,
                    actionURLTemplate: trigger.actionURLTemplate,
                    iconName: trigger.icon ?? wf.manifest.icon,
                    workingDirectory: wf.directoryURL.path,
                    env: wf.manifest.env,
                    requireSpace: trigger.requireSpace,
                    debounceMs: trigger.debounceMs,
                    preserveOrder: trigger.preserveOrder
                )
                return (filter, parsed.argument)
            }
        }

        return nil
    }

    static func search(
        query: String,
        config: OmniBarConfig,
        apps: [IndexedApp],
        workflows: [LoadedWorkflow],
        usage: LauncherUsageData = LauncherUsageData()
    ) -> [LauncherItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let maxResults = max(4, config.launcher.maxResults)

        if trimmed.isEmpty {
            return defaultSuggestions(config: config, apps: apps, workflows: workflows, usage: usage, limit: maxResults)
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

        // 2. Pluggable Workflow triggers
        for wf in workflows where wf.manifest.enabled {
            for trigger in wf.manifest.triggers {
                let kw = trigger.keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let s1 = LauncherMatcher.fuzzyScore(query: trimmed, target: kw)
                let s2 = LauncherMatcher.fuzzyScore(query: trimmed, target: trigger.title)
                let s3 = LauncherMatcher.fuzzyScore(query: trimmed, target: wf.manifest.name).map { $0 - 80 }
                if let score = [s1, s2, s3].compactMap({ $0 }).max() {
                    let sub = trigger.subtitle.isEmpty ? wf.manifest.name : "[\(trigger.keyword)] \(trigger.subtitle)"
                    results.append(LauncherItem(
                        id: "wf-\(wf.manifest.id)-\(trigger.keyword)",
                        title: trigger.title,
                        subtitle: sub,
                        badge: wf.manifest.name,
                        icon: .symbol(trigger.icon ?? wf.manifest.icon, .accentColor),
                        action: .triggerKeyword(trigger.keyword),
                        score: score + 20
                    ))
                }
            }
        }

        // 3. Custom Commands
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

        // 4. Installed Applications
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

        // 5. Built-in OmniBar commands
        if config.clipboard.enabled {
            let clipboardKeywords = ["cb", "clip", "clipboard", "history", "paste", "maccy"]
            let lowerTrimmed = trimmed.lowercased()
            let exactKeywordScore = clipboardKeywords.contains(lowerTrimmed) ? 1400 : nil
            let keywordMatchScore = clipboardKeywords
                .compactMap { LauncherMatcher.fuzzyScore(query: trimmed, target: $0) }
                .max()
            let titleMatchScore = LauncherMatcher.fuzzyScore(query: trimmed, target: "Clipboard History")
            if let cbScore = [exactKeywordScore, titleMatchScore, keywordMatchScore].compactMap({ $0 }).max() {
                results.append(LauncherItem(
                    id: "builtin-clipboard",
                    title: "Clipboard History",
                    subtitle: "Search and paste recent clipboard items",
                    badge: "Clipboard",
                    icon: .symbol("doc.on.clipboard", .teal),
                    action: .builtIn(.openClipboard),
                    score: cbScore
                ))
            }
        }

        let builtIns: [(id: String, title: String, subtitle: String, icon: String, action: LauncherBuiltInAction)] = [
            ("builtin-settings", "OmniBar Settings", "Configure shortcuts, launcher, and workflows", "gearshape.fill", .openSettings),
            ("builtin-menubar", "Toggle Menu Bar Items", "Expand or collapse hidden menu bar icons", "menubar.rectangle", .toggleMenuBar),
            ("builtin-hud", "Show App Switcher HUD", "Display configured app switcher overlay", "square.grid.3x3.fill", .showSwitcherHUD),
            ("builtin-reindex", "Refresh Application Index", "Rescan installed applications", "arrow.clockwise", .refreshAppIndex),
            ("builtin-workflows", "Reload Workflows", "Reload workflow plugins from disk", "puzzlepiece.extension", .reloadWorkflows),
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

        // 6. Window Management actions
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

        for idx in results.indices {
            if !results[idx].id.hasPrefix("calc-") {
                results[idx].score += usage.boost(for: results[idx].id, query: trimmed)
            }
        }

        results.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        var limited = Array(results.prefix(maxResults))

        // 7. Fallback web search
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
        workflows: [LoadedWorkflow],
        usage: LauncherUsageData,
        limit: Int
    ) -> [LauncherItem] {
        var items: [LauncherItem] = []

        for wf in workflows where wf.manifest.enabled {
            for trigger in wf.manifest.triggers.prefix(3) {
                let sub = trigger.subtitle.isEmpty ? wf.manifest.name : "[\(trigger.keyword)] \(trigger.subtitle)"
                items.append(LauncherItem(
                    id: "wf-\(wf.manifest.id)-\(trigger.keyword)",
                    title: trigger.title,
                    subtitle: sub,
                    badge: wf.manifest.name,
                    icon: .symbol(trigger.icon ?? wf.manifest.icon, .accentColor),
                    action: .triggerKeyword(trigger.keyword),
                    score: 550
                ))
            }
        }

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

        for idx in items.indices {
            items[idx].score += usage.boost(for: items[idx].id, query: "")
        }
        items.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        return Array(items.prefix(limit))
    }
}
