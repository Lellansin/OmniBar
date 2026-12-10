import AppKit
import OmniBarCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        TabView {
            ShortcutsSettingsTab(appState: appState)
                .tabItem {
                    Label("Shortcuts", systemImage: "keyboard")
                }

            WindowManagerSettingsTab(appState: appState)
                .tabItem {
                    Label("Windows", systemImage: "macwindow.on.rectangle")
                }

            MenuBarSettingsTab(appState: appState)
                .tabItem {
                    Label("Menu Bar", systemImage: "menubar.rectangle")
                }

            MigrationSettingsTab(appState: appState)
                .tabItem {
                    Label("Migration", systemImage: "arrow.triangle.2.circlepath")
                }

            RoadmapSettingsTab()
                .tabItem {
                    Label("Extensions", systemImage: "sparkles")
                }
        }
        .padding(16)
        .frame(width: 680, height: 500)
    }
}

private struct ShortcutsSettingsTab: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("App Switcher Shortcuts")
                    .font(.headline)
                Spacer()
                Button("Add App...") {
                    addApplication()
                }
            }

            List {
                ForEach($appState.config.shortcuts) { $shortcut in
                    HStack(spacing: 12) {
                        Image(nsImage: AppLauncher.icon(for: shortcut))
                            .resizable()
                            .frame(width: 24, height: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(shortcut.name)
                                .font(.system(size: 13, weight: .medium))
                            Text(shortcut.appPath.isEmpty ? (shortcut.bundleIdentifier ?? "") : shortcut.appPath)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer()

                        KeyRecorderView(
                            keyCode: $shortcut.keyCode,
                            modifierFlags: $shortcut.modifierFlags,
                            keyDisplay: $shortcut.keyDisplay
                        ) {
                            appState.saveAndApplyConfig()
                        }
                        .frame(width: 110, height: 26)

                        Button(role: .destructive) {
                            appState.removeShortcut(id: shortcut.id)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 2)
                }
            }
            .listStyle(.bordered)

            HStack(spacing: 20) {
                Toggle("Hide app if already frontmost", isOn: $appState.config.toggleHideIfFrontmost)
                    .onChange(of: appState.config.toggleHideIfFrontmost) { _, _ in
                        appState.saveAndApplyConfig()
                    }

                Toggle("Hold ⌥ to show HUD", isOn: $appState.config.hudEnabled)
                    .onChange(of: appState.config.hudEnabled) { _, _ in
                        appState.saveAndApplyConfig()
                    }

                Spacer()

                Button("Preview HUD") {
                    appState.showHUD()
                }
            }
        }
    }

    private func addApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        if panel.runModal() == .OK, let url = panel.url {
            let bundle = Bundle(url: url)
            let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            let shortcut = AppShortcut(
                name: name,
                bundleIdentifier: bundle?.bundleIdentifier,
                appPath: url.path,
                sortOrder: appState.config.shortcuts.count
            )
            appState.config.shortcuts.append(shortcut)
            appState.saveAndApplyConfig()
        }
    }
}

private struct MenuBarSettingsTab: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        Form {
            Section("Menu Bar Collapsing (Vanilla-Compatible)") {
                Toggle("Enable Menu Bar Manager", isOn: $appState.config.menuBar.enabled)
                    .onChange(of: appState.config.menuBar.enabled) { _, _ in
                        appState.saveAndApplyConfig()
                    }

                Toggle("Start collapsed at launch", isOn: $appState.config.menuBar.startCollapsed)
                    .onChange(of: appState.config.menuBar.startCollapsed) { _, _ in
                        appState.saveAndApplyConfig()
                    }

                Toggle("Automatically re-collapse after delay", isOn: $appState.config.menuBar.autoHide)
                    .onChange(of: appState.config.menuBar.autoHide) { _, _ in
                        appState.saveAndApplyConfig()
                    }

                HStack {
                    Text("Auto-hide delay: \(Int(appState.config.menuBar.autoHideDelay))s")
                    Slider(value: $appState.config.menuBar.autoHideDelay, in: 3...30, step: 1) { _ in
                        appState.saveAndApplyConfig()
                    }
                }
                .disabled(!appState.config.menuBar.autoHide)
            }

            Section("Usage") {
                Text("Hold ⌘ and drag the toggle chevron (`›`) and separator dot (`•`) in your menu bar to choose which icons are hidden when collapsed. Right-click the chevron for quick actions.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                HStack {
                    Button("Expand / Collapse Now") {
                        appState.toggleMenuBar()
                    }
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct WindowManagerSettingsTab: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: appState.isAccessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .foregroundStyle(appState.isAccessibilityTrusted ? .green : .orange)
                Text(
                    appState.isAccessibilityTrusted
                    ? "Accessibility permission granted — window management active"
                    : "Accessibility permission required to resize & move windows"
                )
                .font(.callout)
                Spacer()
                if !appState.isAccessibilityTrusted {
                    Button("Grant Accessibility") {
                        appState.requestAccessibilityPermission()
                    }
                    .controlSize(.small)
                }
                Button("Refresh") {
                    appState.refreshAccessibilityStatus()
                }
                .controlSize(.small)
            }
            .padding(8)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 20) {
                Toggle("Enable Window Management", isOn: $appState.config.windowManager.enabled)
                    .onChange(of: appState.config.windowManager.enabled) { _, _ in
                        appState.saveAndApplyConfig()
                    }
                Toggle("Cycle 1/2 → 2/3 → 1/3 on repeat", isOn: $appState.config.windowManager.cycleHalvesToThirds)
                    .onChange(of: appState.config.windowManager.cycleHalvesToThirds) { _, _ in
                        appState.saveAndApplyConfig()
                    }
                Spacer()
            }

            List {
                ForEach($appState.config.windowManager.shortcuts) { $shortcut in
                    HStack(spacing: 12) {
                        Text(shortcut.action.displayName)
                            .font(.system(size: 13, weight: .medium))
                        Text(shortcut.action.rawValue)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        KeyRecorderView(
                            keyCode: $shortcut.keyCode,
                            modifierFlags: $shortcut.modifierFlags,
                            keyDisplay: $shortcut.keyDisplay
                        ) {
                            appState.saveAndApplyConfig()
                        }
                        .frame(width: 120, height: 26)
                    }
                    .padding(.vertical, 2)
                }
            }
            .listStyle(.bordered)
        }
        .onAppear {
            appState.refreshAccessibilityStatus()
        }
    }
}

private struct MigrationSettingsTab: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Local Configuration Migration")
                .font(.headline)

            Text("OmniBar reads your local Manico, Vanilla, and Spectacle settings directly on this Mac. Personal app lists and positions are stored only in ~/Library/Application Support/OmniBar/config.json.")
                .font(.callout)
                .foregroundStyle(.secondary)

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Manico Import:")
                        Spacer()
                        Text(appState.config.importedFromManico ? "Imported (\(appState.config.shortcuts.filter(\.isBound).count) bound / \(appState.config.shortcuts.count) total)" : "Not imported")
                            .foregroundStyle(appState.config.importedFromManico ? .green : .secondary)
                    }
                    HStack {
                        Text("Vanilla Import:")
                        Spacer()
                        Text(appState.config.importedFromVanilla ? "Imported (toggle=\(Int(appState.config.menuBar.togglePreferredPosition ?? 0)), sep=\(Int(appState.config.menuBar.separatorPreferredPosition ?? 0)))" : "Not imported")
                            .foregroundStyle(appState.config.importedFromVanilla ? .green : .secondary)
                    }
                    HStack {
                        Text("Spectacle Import:")
                        Spacer()
                        Text(appState.config.importedFromSpectacle ? "Imported (\(appState.config.windowManager.shortcuts.filter(\.isBound).count) bound / \(appState.config.windowManager.shortcuts.count) total)" : "Not imported")
                            .foregroundStyle(appState.config.importedFromSpectacle ? .green : .secondary)
                    }
                }
                .padding(4)
            }

            HStack {
                Button("Re-import from Manico, Vanilla & Spectacle") {
                    appState.reimportFromLocalApps()
                }
                if let status = appState.migrationStatusMessage {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
        .padding(.top, 8)
    }
}

private struct RoadmapSettingsTab: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Upcoming OmniBar Modules")
                .font(.headline)

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    RoadmapRow(
                        icon: "magnifyingglass",
                        title: "Spotlight Launcher",
                        detail: "Instant app, file, and system command search bar."
                    )
                    Divider()
                    RoadmapRow(
                        icon: "bubble.left.and.text.bubble.right",
                        title: "AI Agent Session Search",
                        detail: "Search and jump straight to Claude Code, Codex, and Antigravity sessions."
                    )
                    Divider()
                    RoadmapRow(
                        icon: "bolt.horizontal",
                        title: "Alfred-Style Workflows",
                        detail: "Scriptable keywords, clipboard actions, and custom developer utilities."
                    )
                }
                .padding(4)
            }

            Spacer()
        }
        .padding(.top, 8)
    }
}

private struct RoadmapRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
