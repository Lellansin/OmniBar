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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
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
                        let ranked = ScriptFilterParser.rank(parsed, query: argument)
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
                copyOutput: false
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

private final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class LauncherWindowController: NSObject, NSWindowDelegate {
    private let panel: LauncherPanel
    private let viewModel = LauncherViewModel()
    private let hostingView: NSHostingView<LauncherView>
    private var keyMonitor: Any?
    private var autoDismissWorkItem: DispatchWorkItem?
    private var anchoredTopY: CGFloat = 0
    private var activeScreenVisibleFrame: NSRect = NSRect(x: 0, y: 0, width: 1200, height: 800)
    private var previousFrontmostApp: NSRunningApplication?

    var configProvider: () -> OmniBarConfig = { OmniBarConfig() } {
        didSet { viewModel.configProvider = configProvider }
    }
    var appsProvider: () -> [IndexedApp] = { [] } {
        didSet { viewModel.appsProvider = appsProvider }
    }
    var workflowsProvider: () -> [LoadedWorkflow] = { [] } {
        didSet { viewModel.workflowsProvider = workflowsProvider }
    }
    var usageProvider: () -> LauncherUsageData = { LauncherUsageData() } {
        didSet { viewModel.usageProvider = usageProvider }
    }
    var onRecordUsage: (String, String) -> Void = { _, _ in } {
        didSet { viewModel.onRecordUsage = onRecordUsage }
    }
    var clipboardManagerProvider: () -> ClipboardManager? = { nil } {
        didSet { viewModel.clipboardManagerProvider = clipboardManagerProvider }
    }
    var onBuiltInAction: (LauncherBuiltInAction) -> Void = { _ in }
    var onWindowAction: (WindowAction) -> Void = { _ in }

    override init() {
        self.hostingView = NSHostingView(rootView: LauncherView(viewModel: viewModel))
        self.panel = LauncherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 420),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = true
        panel.delegate = self
        panel.contentView = hostingView

        viewModel.onExecuteAction = { [weak self] action in
            self?.execute(action)
        }
        viewModel.onPasteClipboardItem = { [weak self] item, autoPaste in
            self?.handleClipboardSelection(item, autoPaste: autoPaste)
        }
        viewModel.onPinClipboardItem = { [weak self] id in
            self?.clipboardManagerProvider()?.togglePin(id: id)
        }
        viewModel.onDeleteClipboardItem = { [weak self] id in
            self?.clipboardManagerProvider()?.delete(id: id)
        }
        viewModel.onLayoutNeedsUpdate = { [weak self] in
            self?.updatePanelHeight()
        }
    }

    deinit {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle(mode: LauncherMode = .launcher) {
        if panel.isVisible {
            if viewModel.mode == mode {
                dismiss()
            } else {
                viewModel.resetAndPrepare(mode: mode)
                updatePanelHeight()
            }
        } else {
            show(mode: mode)
        }
    }

    func show(mode: LauncherMode = .launcher) {
        autoDismissWorkItem?.cancel()
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousFrontmostApp = front
        }
        viewModel.resetAndPrepare(mode: mode)
        layoutAndCenterOnActiveScreen()
        installKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func switchToClipboardMode() {
        autoDismissWorkItem?.cancel()
        if !panel.isVisible {
            show(mode: .clipboard)
            return
        }
        viewModel.resetAndPrepare(mode: .clipboard)
        updatePanelHeight()
        panel.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        autoDismissWorkItem?.cancel()
        autoDismissWorkItem = nil
        viewModel.cancelScriptFilter()
        removeKeyMonitor()
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }

    private func layoutAndCenterOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        activeScreenVisibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        anchoredTopY = round(activeScreenVisibleFrame.maxY - activeScreenVisibleFrame.height * 0.18)
        updatePanelHeight()
    }

    private func updatePanelHeight() {
        let isClipboard = (viewModel.mode == .clipboard)
        let width: CGFloat = isClipboard ? 760 : 680
        let searchHeight: CGFloat = 56
        let toastHeight: CGFloat = (viewModel.statusToast != nil) ? 35 : 0
        let bodyHeight: CGFloat
        if isClipboard {
            bodyHeight = 420
        } else {
            bodyHeight = viewModel.results.isEmpty
                ? 76
                : min(CGFloat(viewModel.results.count) * 50 + 14, 414)
        }
        let footerHeight: CGFloat = 34
        let dividers: CGFloat = (viewModel.statusToast != nil) ? 3 : 2
        let rawHeight = searchHeight + toastHeight + bodyHeight + footerHeight + dividers
        let maxAllowed = max(240, activeScreenVisibleFrame.height - 80)
        let height = min(rawHeight, maxAllowed)

        let originX = round(activeScreenVisibleFrame.midX - width / 2)
        let originY = max(activeScreenVisibleFrame.minY + 20, round(anchoredTopY - height))
        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible else { return event }

            if let textView = self.panel.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }

            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])

            switch event.keyCode {
            case 53: // Escape
                self.dismiss()
                return nil
            case 125: // Down arrow
                self.viewModel.moveSelection(1)
                return nil
            case 126: // Up arrow
                self.viewModel.moveSelection(-1)
                return nil
            case 36, 76: // Return / Keypad Enter
                if flags.contains(.command) {
                    self.viewModel.executeSelectedAlternate()
                } else {
                    self.viewModel.executeSelected()
                }
                return nil
            case 45 where flags == .control: // Ctrl+N
                self.viewModel.moveSelection(1)
                return nil
            case 35 where flags == .control: // Ctrl+P
                self.viewModel.moveSelection(-1)
                return nil
            case 43 where flags == .command: // Cmd+,
                self.dismiss()
                self.onBuiltInAction(.openSettings)
                return nil
            case 35 where flags == .command && self.viewModel.mode == .clipboard: // Cmd+P
                self.viewModel.togglePinSelectedClipboardItem()
                return nil
            case 51 where flags == .command && self.viewModel.mode == .clipboard: // Cmd+Delete
                self.viewModel.deleteSelectedClipboardItem()
                return nil
            default:
                if flags == .command {
                    let quickKeys: [UInt16: Int] = [
                        18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8
                    ]
                    if let idx = quickKeys[event.keyCode] {
                        self.viewModel.executeIndex(idx)
                        return nil
                    }
                }
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func execute(_ action: LauncherAction) {
        switch action {
        case .openApp(let app):
            dismiss()
            openApplication(at: app.path, bundleId: app.bundleIdentifier, name: app.name)

        case .triggerKeyword(let keyword):
            let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                viewModel.query = trimmed + " "
            }

        case .openURL(let urlString):
            dismiss()
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            } else {
                AppLogger.shared.log("Launcher: Invalid URL '\(urlString)'")
            }

        case .copyResult(let value):
            copyToPasteboard(value)
            showToastAndDismiss("Copied: \(value)", delay: 0.65)

        case .webSearch(let query):
            dismiss()
            let urlString = LauncherMatcher.substituteQuery(
                template: "https://www.google.com/search?q={query}",
                query: query,
                urlEncode: true
            )
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }

        case .builtIn(let builtIn):
            if builtIn == .openClipboard {
                onBuiltInAction(.openClipboard)
            } else {
                dismiss()
                onBuiltInAction(builtIn)
            }

        case .windowAction(let winAction):
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.onWindowAction(winAction)
            }

        case .runShell(let command, let title, let workingDirectory, let env, let copyOutput):
            runShellCommand(
                command,
                title: title,
                argument: "",
                workingDirectory: workingDirectory,
                extraEnv: env,
                copyOutput: copyOutput
            )

        case .customCommand(let cmd, let argument):
            executeCustomCommand(cmd, argument: argument)
        }
    }

    private func executeCustomCommand(_ cmd: CustomCommand, argument: String) {
        switch cmd.kind {
        case .url:
            dismiss()
            let urlString = LauncherMatcher.substituteQuery(
                template: cmd.payload,
                query: argument,
                urlEncode: true
            )
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            } else {
                AppLogger.shared.log("Launcher: Invalid URL '\(urlString)'")
            }

        case .openPath:
            dismiss()
            let substituted = LauncherMatcher.substituteQuery(
                template: cmd.payload,
                query: argument,
                urlEncode: false
            )
            let expanded = NSString(string: substituted).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            NSWorkspace.shared.open(url)

        case .shell:
            let commandText = LauncherMatcher.substituteQuery(
                template: cmd.payload,
                query: argument,
                urlEncode: false
            )
            runShellCommand(
                commandText,
                title: cmd.title,
                argument: argument,
                workingDirectory: nil,
                extraEnv: [:],
                copyOutput: cmd.copyOutputToClipboard
            )

        case .scriptFilter:
            let kw = cmd.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            if !kw.isEmpty {
                viewModel.query = kw + " "
            }
        }
    }

    private func runShellCommand(
        _ script: String,
        title: String,
        argument: String,
        workingDirectory: String?,
        extraEnv: [String: String],
        copyOutput: Bool
    ) {
        viewModel.statusToast = "Running \(title)..."
        if !copyOutput {
            // For interactive commands (like browser login), auto-close Launcher shortly if process stays open
            let work = DispatchWorkItem { [weak self] in
                self?.dismiss()
            }
            autoDismissWorkItem?.cancel()
            autoDismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: work)
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", script]
            if let workingDirectory {
                process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
            }
            process.environment = LauncherViewModel.buildShellEnvironment(extra: extraEnv, query: argument)

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let output = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let exitCode = process.terminationStatus

                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if exitCode == 0 {
                        if copyOutput && !output.isEmpty {
                            self.copyToPasteboard(output)
                            let preview = output.count > 48 ? String(output.prefix(48)) + "…" : output
                            AppLogger.shared.log("Launcher shell '\(title)' copied: \(output)")
                            self.showToastAndDismiss("Copied: \(preview)", delay: 0.75)
                        } else {
                            let note = output.isEmpty ? "Done: \(title)" : output
                            AppLogger.shared.log("Launcher shell '\(title)' finished (exit 0): \(output)")
                            if self.isVisible {
                                self.showToastAndDismiss(note, delay: 0.65)
                            }
                        }
                    } else {
                        let msg = output.isEmpty ? "exit \(exitCode)" : output
                        AppLogger.shared.log("Launcher shell '\(title)' failed: \(msg)")
                        if self.isVisible {
                            self.showToastAndDismiss("Failed: \(msg)", delay: 1.2)
                        }
                    }
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    AppLogger.shared.log("Launcher shell '\(title)' error: \(error.localizedDescription)")
                    if self?.isVisible == true {
                        self?.showToastAndDismiss("Error: \(error.localizedDescription)", delay: 1.2)
                    }
                }
            }
        }
    }

    private func handleClipboardSelection(_ item: ClipboardItem, autoPaste: Bool) {
        guard let manager = clipboardManagerProvider() else {
            dismiss()
            return
        }
        let targetApp = previousFrontmostApp
        if autoPaste {
            dismiss()
            manager.pasteItem(item, targetApp: targetApp, autoPaste: true)
        } else {
            manager.copyToPasteboard(item)
            showToastAndDismiss("Copied to clipboard", delay: 0.45)
        }
    }

    private func showToastAndDismiss(_ message: String, delay: Double) {
        autoDismissWorkItem?.cancel()
        viewModel.statusToast = message
        let work = DispatchWorkItem { [weak self] in
            self?.dismiss()
        }
        autoDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func openApplication(at path: String, bundleId: String?, name: String) {
        let canonical = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let url: URL?
        if FileManager.default.fileExists(atPath: canonical.path) {
            url = canonical
        } else if let bundleId {
            url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
        } else {
            url = nil
        }

        guard let targetURL = url else {
            AppLogger.shared.log("Launcher: Cannot locate app \(name)")
            return
        }
        let openConfig = NSWorkspace.OpenConfiguration()
        openConfig.activates = true
        NSWorkspace.shared.openApplication(at: targetURL, configuration: openConfig) { _, error in
            if let error {
                AppLogger.shared.log("Launcher: Failed to open \(name): \(error.localizedDescription)")
            }
        }
    }
}
