import AppKit
import Foundation
import OmniBarCore
import SwiftUI

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet {
            selectedIndex = 0
            recomputeResults()
        }
    }
    @Published var results: [LauncherItem] = [] {
        didSet { onLayoutNeedsUpdate?() }
    }
    @Published var selectedIndex: Int = 0
    @Published var statusToast: String? {
        didSet { onLayoutNeedsUpdate?() }
    }
    @Published var focusNonce: Int = 0

    var configProvider: () -> OmniBarConfig = { OmniBarConfig() }
    var appsProvider: () -> [IndexedApp] = { [] }
    var onExecuteItem: (LauncherItem) -> Void = { _ in }
    var onLayoutNeedsUpdate: (() -> Void)?

    private var scriptFilterDebounceWorkItem: DispatchWorkItem?
    private var activeScriptFilterProcess: Process?
    private var scriptFilterRunId: UInt64 = 0

    func resetAndPrepare() {
        cancelScriptFilter()
        statusToast = nil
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
        let config = configProvider()

        if let active = LauncherEngine.activeScriptFilterCommand(query: query, config: config) {
            runScriptFilter(command: active.command, argument: active.argument, config: config)
            return
        }

        results = LauncherEngine.search(
            query: query,
            config: config,
            apps: appsProvider()
        )
        if selectedIndex >= results.count {
            selectedIndex = max(0, results.count - 1)
        }
    }

    private func runScriptFilter(command: CustomCommand, argument: String, config: OmniBarConfig) {
        let runId = scriptFilterRunId
        var initialItems: [LauncherItem] = [
            LauncherItem(
                id: "sf-loading-\(command.id.uuidString)",
                title: "Searching \(command.title)...",
                subtitle: argument.isEmpty ? "Running \(command.keyword)..." : "Query: \(argument)",
                badge: "Loading",
                icon: .symbol(command.iconName, .accentColor),
                action: .copyResult(argument),
                score: 1000
            )
        ]
        if let fallback = directFallbackItem(for: command, argument: argument) {
            initialItems.append(fallback)
        }
        results = initialItems
        selectedIndex = 0

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.scriptFilterRunId == runId else { return }
            self.executeScriptFilterProcess(command: command, argument: argument, config: config, runId: runId)
        }
        scriptFilterDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    private func executeScriptFilterProcess(
        command: CustomCommand,
        argument: String,
        config: OmniBarConfig,
        runId: UInt64
    ) {
        let script = command.payload
        let maxResults = max(4, config.launcher.maxResults)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", script]
            var env = ProcessInfo.processInfo.environment
            env["OMNIBAR_QUERY"] = argument
            process.environment = env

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
                            let resolvedURL = item.url ?? command.actionURLTemplate.map {
                                ScriptFilterParser.resolveActionURL(template: $0, value: item.value)
                            }
                            let action: LauncherAction = resolvedURL.map { .openURL($0) } ?? .copyResult(item.value)
                            return LauncherItem(
                                id: "sf-\(item.id)",
                                title: item.title,
                                subtitle: resolvedURL ?? item.subtitle,
                                badge: command.title,
                                icon: .symbol(command.iconName, .accentColor),
                                action: action,
                                score: 1500
                            )
                        }

                        if mapped.isEmpty {
                            mapped.append(LauncherItem(
                                id: "sf-empty",
                                title: argument.isEmpty ? "No results from \(command.title)" : "No matching results for \"\(argument)\"",
                                subtitle: command.subtitle.isEmpty ? command.payload : command.subtitle,
                                badge: "Empty",
                                icon: .symbol("tray", .secondary),
                                action: .copyResult(argument),
                                score: 500
                            ))
                        }

                        if let fallback = self.directFallbackItem(for: command, argument: argument),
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
                        AppLogger.shared.log("ScriptFilter '\(command.title)' failed (\(exitCode)): \(rawMessage)")

                        var items: [LauncherItem] = []
                        if let fallback = self.directFallbackItem(for: command, argument: argument) {
                            items.append(fallback)
                        }
                        items.append(LauncherItem(
                            id: "sf-err",
                            title: "\(command.title) error",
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
                    AppLogger.shared.log("ScriptFilter '\(command.title)' launch error: \(error.localizedDescription)")
                    var items: [LauncherItem] = []
                    if let fallback = self.directFallbackItem(for: command, argument: argument) {
                        items.append(fallback)
                    }
                    items.append(LauncherItem(
                        id: "sf-err",
                        title: "\(command.title) failed",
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

    private func directFallbackItem(for command: CustomCommand, argument: String) -> LauncherItem? {
        let trimmed = argument.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let template = command.actionURLTemplate,
              !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let urlString = ScriptFilterParser.resolveActionURL(template: template, value: trimmed)
        return LauncherItem(
            id: "sf-direct-\(trimmed)",
            title: "Open \"\(trimmed)\" in \(command.title)",
            subtitle: urlString,
            badge: "Direct",
            icon: .symbol("arrow.up.right.square", .blue),
            action: .openURL(urlString),
            score: 800
        )
    }

    func moveSelection(_ delta: Int) {
        guard !results.isEmpty else { return }
        let count = results.count
        selectedIndex = (selectedIndex + delta + count) % count
    }

    func executeSelected() {
        guard results.indices.contains(selectedIndex) else { return }
        onExecuteItem(results[selectedIndex])
    }

    func executeIndex(_ index: Int) {
        guard results.indices.contains(index) else { return }
        selectedIndex = index
        onExecuteItem(results[index])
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

    var configProvider: () -> OmniBarConfig = { OmniBarConfig() } {
        didSet { viewModel.configProvider = configProvider }
    }
    var appsProvider: () -> [IndexedApp] = { [] } {
        didSet { viewModel.appsProvider = appsProvider }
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

        viewModel.onExecuteItem = { [weak self] item in
            self?.execute(item)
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

    func toggle() {
        if panel.isVisible {
            dismiss()
        } else {
            show()
        }
    }

    func show() {
        autoDismissWorkItem?.cancel()
        viewModel.resetAndPrepare()
        layoutAndCenterOnActiveScreen()
        installKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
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
        let width: CGFloat = 680
        let searchHeight: CGFloat = 56
        let toastHeight: CGFloat = (viewModel.statusToast != nil) ? 35 : 0
        let listHeight: CGFloat = viewModel.results.isEmpty
            ? 76
            : min(CGFloat(viewModel.results.count) * 50 + 14, 414)
        let footerHeight: CGFloat = 34
        let dividers: CGFloat = (viewModel.statusToast != nil) ? 3 : 2
        let rawHeight = searchHeight + toastHeight + listHeight + footerHeight + dividers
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
                self.viewModel.executeSelected()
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

    private func execute(_ item: LauncherItem) {
        switch item.action {
        case .openApp(let app):
            dismiss()
            openApplication(at: app.path, bundleId: app.bundleIdentifier, name: app.name)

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
            dismiss()
            onBuiltInAction(builtIn)

        case .windowAction(let action):
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.onWindowAction(action)
            }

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
            runShellCommand(commandText, title: cmd.title, argument: argument, copyOutput: cmd.copyOutputToClipboard)

        case .scriptFilter:
            let kw = cmd.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            if !kw.isEmpty {
                viewModel.query = kw + " "
            }
        }
    }

    private func runShellCommand(_ script: String, title: String, argument: String, copyOutput: Bool) {
        viewModel.statusToast = "Running \(title)..."
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", script]
            var env = ProcessInfo.processInfo.environment
            env["OMNIBAR_QUERY"] = argument
            process.environment = env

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
                            AppLogger.shared.log("Launcher shell '\(title)' finished (exit 0)")
                            self.showToastAndDismiss("Done: \(title)", delay: 0.55)
                        }
                    } else {
                        let msg = output.isEmpty ? "exit \(exitCode)" : output
                        AppLogger.shared.log("Launcher shell '\(title)' failed: \(msg)")
                        self.showToastAndDismiss("Failed: \(msg)", delay: 1.2)
                    }
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    AppLogger.shared.log("Launcher shell '\(title)' error: \(error.localizedDescription)")
                    self?.showToastAndDismiss("Error: \(error.localizedDescription)", delay: 1.2)
                }
            }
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
