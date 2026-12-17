import AppKit
import Foundation
import OmniBarCore
import SwiftUI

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

        case .runShell(let command, let title, let workingDirectory, let env, let copyOutput, let dismissImmediately):
            runShellCommand(
                command,
                title: title,
                argument: "",
                workingDirectory: workingDirectory,
                extraEnv: env,
                copyOutput: copyOutput,
                dismissImmediately: dismissImmediately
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
        copyOutput: Bool,
        dismissImmediately: Bool = false
    ) {
        if dismissImmediately {
            dismiss()
        } else {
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
