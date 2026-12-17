import AppKit
import Foundation
import OmniBarCore
import SwiftUI

enum LauncherMode: Equatable {
    case launcher
    case clipboard
}

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var mode: LauncherMode = .launcher
    @Published var query: String = "" {
        didSet {
            selectedIndex = 0
            recomputeResults()
        }
    }
    @Published var results: [LauncherItem] = [] {
        didSet { onLayoutNeedsUpdate?() }
    }
    @Published var clipboardItems: [ClipboardItem] = [] {
        didSet { onLayoutNeedsUpdate?() }
    }
    @Published var clipboardFilterKind: ClipboardItemKind? = nil {
        didSet {
            selectedIndex = 0
            if mode == .clipboard {
                recomputeResults()
            }
        }
    }
    @Published var selectedIndex: Int = 0
    @Published var statusToast: String? {
        didSet { onLayoutNeedsUpdate?() }
    }
    @Published var focusNonce: Int = 0

    var configProvider: () -> OmniBarConfig = { OmniBarConfig() }
    var appsProvider: () -> [IndexedApp] = { [] }
    var workflowsProvider: () -> [LoadedWorkflow] = { [] }
    var usageProvider: () -> LauncherUsageData = { LauncherUsageData() }
    var onRecordUsage: (String, String) -> Void = { _, _ in }
    var clipboardManagerProvider: () -> ClipboardManager? = { nil }
    var onExecuteAction: (LauncherAction) -> Void = { _ in }
    var onPasteClipboardItem: (ClipboardItem, Bool) -> Void = { _, _ in }
    var onPinClipboardItem: (UUID) -> Void = { _ in }
    var onDeleteClipboardItem: (UUID) -> Void = { _ in }
    var onLayoutNeedsUpdate: (() -> Void)?

    private var scriptFilterDebounceWorkItem: DispatchWorkItem?
    private var activeScriptFilterProcess: Process?
    private var scriptFilterRunId: UInt64 = 0

    var selectedClipboardItem: ClipboardItem? {
        guard mode == .clipboard, clipboardItems.indices.contains(selectedIndex) else { return nil }
        return clipboardItems[selectedIndex]
    }

    func resetAndPrepare(mode: LauncherMode = .launcher) {
        cancelScriptFilter()
        statusToast = nil
        self.mode = mode
        clipboardFilterKind = nil
        query = ""
        selectedIndex = 0
        focusNonce &+= 1
        recomputeResults()
    }

    func cancelScriptFilter() {
        scriptFilterRunId &+= 1
        scriptFilterDebounceWorkItem?.cancel()
        scriptFilterDebounceWorkItem = nil
        if let proc = activeScriptFilterProcess, proc.isRunning {
            proc.terminate()
        }
        activeScriptFilterProcess = nil
    }

    func recomputeResults() {
        cancelScriptFilter()
        if mode == .clipboard {
            let source = clipboardManagerProvider()?.items ?? []
            clipboardItems = ClipboardStore.filter(source, query: query, kindFilter: clipboardFilterKind)
            if selectedIndex >= clipboardItems.count {
                selectedIndex = max(0, clipboardItems.count - 1)
            }
            return
        }
        let config = configProvider()
        let workflows = workflowsProvider()

        if let active = LauncherEngine.activeScriptFilterCommand(query: query, config: config, workflows: workflows) {
            runScriptFilter(filter: active.filter, argument: active.argument, config: config)
            return
        }

        results = LauncherEngine.search(
            query: query,
            config: config,
            apps: appsProvider(),
            workflows: workflows,
            usage: usageProvider()
        )
        if selectedIndex >= results.count {
            selectedIndex = max(0, results.count - 1)
        }
    }

    private func runScriptFilter(filter: ActiveScriptFilter, argument: String, config: OmniBarConfig) {
        let runId = scriptFilterRunId
        var initialItems: [LauncherItem] = [
            LauncherItem(
                id: "sf-loading-\(filter.id)",
                title: "Searching \(filter.title)...",
                subtitle: argument.isEmpty ? "Running \(filter.keyword)..." : "Query: \(argument)",
                badge: "Loading",
                icon: .symbol(filter.iconName, .accentColor),
                action: .copyResult(argument),
                score: 1000
            )
        ]
        if let fallback = directFallbackItem(for: filter, argument: argument) {
            initialItems.append(fallback)
        }
        results = initialItems
        selectedIndex = 0

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.scriptFilterRunId == runId else { return }
            self.executeScriptFilterProcess(filter: filter, argument: argument, config: config, runId: runId)
        }
        scriptFilterDebounceWorkItem = work
        let delay = Double(max(0, filter.debounceMs ?? 220)) / 1000.0
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func executeScriptFilterProcess(
        filter: ActiveScriptFilter,
        argument: String,
        config: OmniBarConfig,
        runId: UInt64
    ) {
        let script = filter.script
        let workingDir = filter.workingDirectory
        let extraEnv = filter.env
        let maxResults = max(4, config.launcher.maxResults)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", script]
            if let workingDir {
                process.currentDirectoryURL = URL(fileURLWithPath: workingDir)
            }
            process.environment = Self.buildShellEnvironment(extra: extraEnv, query: argument)

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            DispatchQueue.main.async { [weak self] in
                guard let self, self.scriptFilterRunId == runId else {
                    if process.isRunning { process.terminate() }
                    return
                }
                self.activeScriptFilterProcess = process
            }

            do {
                try process.run()
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()

                let stdout = String(data: outData, encoding: .utf8) ?? ""
                let stderr = String(data: errData, encoding: .utf8) ?? ""
                let exitCode = process.terminationStatus

                DispatchQueue.main.async { [weak self] in
                    guard let self, self.scriptFilterRunId == runId else { return }
                    self.activeScriptFilterProcess = nil

                    if exitCode == 0 {
                        let parsed = ScriptFilterParser.parse(output: stdout)
                        let ranked = filter.preserveOrder ? parsed : ScriptFilterParser.rank(parsed, query: argument)
                        var mapped: [LauncherItem] = ranked.prefix(maxResults).map { item in
                            self.makeLauncherItem(from: item, filter: filter)
                        }

                        if mapped.isEmpty {
                            mapped.append(LauncherItem(
                                id: "sf-empty",
                                title: argument.isEmpty ? "No results from \(filter.title)" : "No matching results for \"\(argument)\"",
                                subtitle: filter.subtitle.isEmpty ? filter.script : filter.subtitle,
                                badge: "Empty",
                                icon: .symbol("tray", .secondary),
                                action: .copyResult(argument),
                                score: 500
                            ))
                        }

                        if let fallback = self.directFallbackItem(for: filter, argument: argument),
                           !parsed.contains(where: { $0.value.caseInsensitiveCompare(argument) == .orderedSame }),
                           mapped.count < maxResults {
                            mapped.append(fallback)
                        }

                        self.results = mapped
                        self.selectedIndex = 0
                    } else {
                        let rawMessage = (stdout + "\n" + stderr)
                            .components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .first { !$0.isEmpty } ?? "Exit status \(exitCode)"
                        AppLogger.shared.log("ScriptFilter '\(filter.title)' failed (\(exitCode)): \(rawMessage)")

                        var items: [LauncherItem] = []
                        if let fallback = self.directFallbackItem(for: filter, argument: argument) {
                            items.append(fallback)
                        }
                        items.append(LauncherItem(
                            id: "sf-err",
                            title: "\(filter.title) error",
                            subtitle: rawMessage,
                            badge: "Error",
                            icon: .symbol("exclamationmark.triangle.fill", .orange),
                            action: .copyResult(rawMessage),
                            score: 100
                        ))
                        self.results = items
                        self.selectedIndex = 0
                    }
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.scriptFilterRunId == runId else { return }
                    self.activeScriptFilterProcess = nil
                    AppLogger.shared.log("ScriptFilter '\(filter.title)' launch error: \(error.localizedDescription)")
                    var items: [LauncherItem] = []
                    if let fallback = self.directFallbackItem(for: filter, argument: argument) {
                        items.append(fallback)
                    }
                    items.append(LauncherItem(
                        id: "sf-err",
                        title: "\(filter.title) failed",
                        subtitle: error.localizedDescription,
                        badge: "Error",
                        icon: .symbol("exclamationmark.triangle.fill", .orange),
                        action: .copyResult(error.localizedDescription),
                        score: 100
                    ))
                    self.results = items
                    self.selectedIndex = 0
                }
            }
        }
    }

    private func makeLauncherItem(from item: ScriptFilterItem, filter: ActiveScriptFilter) -> LauncherItem {
        let iconSymbol = item.icon ?? filter.iconName
        let resolvedURL = item.url ?? filter.actionURLTemplate.map {
            ScriptFilterParser.resolveActionURL(template: $0, value: item.value)
        }

        let primaryAction: LauncherAction
        if item.action == "run" {
            let cmd = item.runCommand ?? item.value
            primaryAction = .runShell(
                command: cmd,
                title: item.title,
                workingDirectory: filter.workingDirectory,
                env: filter.env,
                copyOutput: false,
                dismissImmediately: item.dismissImmediately
            )
        } else if item.action == "copy" {
            primaryAction = .copyResult(item.value)
        } else if let resolvedURL {
            primaryAction = .openURL(resolvedURL)
        } else {
            primaryAction = .copyResult(item.value)
        }

        var altAction: LauncherAction?
        var altHint: String?
        if let cmdArg = item.cmdArg {
            if item.cmdAction == "open" {
                altAction = .openURL(cmdArg)
            } else if item.cmdAction == "run" {
                altAction = .runShell(
                    command: cmdArg,
                    title: item.cmdSubtitle ?? item.title,
                    workingDirectory: filter.workingDirectory,
                    env: filter.env,
                    copyOutput: false
                )
            } else {
                altAction = .copyResult(cmdArg)
            }
            altHint = item.cmdSubtitle ?? "Copy"
        }

        return LauncherItem(
            id: "sf-\(item.id)",
            title: item.title,
            subtitle: item.subtitle.isEmpty ? (resolvedURL ?? item.value) : item.subtitle,
            badge: filter.title,
            icon: .symbol(iconSymbol, .accentColor),
            action: primaryAction,
            altAction: altAction,
            altHint: altHint,
            score: 1500
        )
    }

    private func directFallbackItem(for filter: ActiveScriptFilter, argument: String) -> LauncherItem? {
        let trimmed = argument.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let template = filter.actionURLTemplate,
              !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let urlString = ScriptFilterParser.resolveActionURL(template: template, value: trimmed)
        return LauncherItem(
            id: "sf-direct-\(trimmed)",
            title: "Open \"\(trimmed)\" in \(filter.title)",
            subtitle: urlString,
            badge: "Direct",
            icon: .symbol("arrow.up.right.square", .blue),
            action: .openURL(urlString),
            altAction: .copyResult(urlString),
            altHint: "Copy link",
            score: 800
        )
    }

    nonisolated static func buildShellEnvironment(extra: [String: String], query: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var extraPaths = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin"
        ]
        let nvmDir = "\(home)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmDir) {
            for v in versions.sorted(by: >) {
                extraPaths.append("\(nvmDir)/\(v)/bin")
            }
        }
        let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (extraPaths + [existingPath]).joined(separator: ":")
        for (k, v) in extra {
            env[k] = v
        }
        env["OMNIBAR_QUERY"] = query
        return env
    }

    func moveSelection(_ delta: Int) {
        let count = (mode == .clipboard) ? clipboardItems.count : results.count
        guard count > 0 else { return }
        selectedIndex = (selectedIndex + delta + count) % count
    }

    func executeSelected() {
        if mode == .clipboard {
            guard clipboardItems.indices.contains(selectedIndex) else { return }
            let pasteEnabled = configProvider().clipboard.autoPaste
            onPasteClipboardItem(clipboardItems[selectedIndex], pasteEnabled)
            return
        }
        guard results.indices.contains(selectedIndex) else { return }
        let item = results[selectedIndex]
        onRecordUsage(item.id, query)
        onExecuteAction(item.action)
    }

    func executeSelectedAlternate() {
        if mode == .clipboard {
            guard clipboardItems.indices.contains(selectedIndex) else { return }
            onPasteClipboardItem(clipboardItems[selectedIndex], false)
            return
        }
        guard results.indices.contains(selectedIndex) else { return }
        let item = results[selectedIndex]
        onRecordUsage(item.id, query)
        onExecuteAction(item.altAction ?? item.action)
    }

    func executeIndex(_ index: Int) {
        if mode == .clipboard {
            guard clipboardItems.indices.contains(index) else { return }
            selectedIndex = index
            let pasteEnabled = configProvider().clipboard.autoPaste
            onPasteClipboardItem(clipboardItems[index], pasteEnabled)
            return
        }
        guard results.indices.contains(index) else { return }
        selectedIndex = index
        let item = results[index]
        onRecordUsage(item.id, query)
        onExecuteAction(item.action)
    }

    func togglePinSelectedClipboardItem() {
        guard mode == .clipboard, clipboardItems.indices.contains(selectedIndex) else { return }
        let targetID = clipboardItems[selectedIndex].id
        onPinClipboardItem(targetID)
        recomputeResults()
        if let newIdx = clipboardItems.firstIndex(where: { $0.id == targetID }) {
            selectedIndex = newIdx
        }
    }

    func deleteSelectedClipboardItem() {
        guard mode == .clipboard, clipboardItems.indices.contains(selectedIndex) else { return }
        let prevIdx = selectedIndex
        let targetID = clipboardItems[selectedIndex].id
        onDeleteClipboardItem(targetID)
        recomputeResults()
        if !clipboardItems.isEmpty {
            selectedIndex = min(prevIdx, clipboardItems.count - 1)
        } else {
            selectedIndex = 0
        }
    }
}
