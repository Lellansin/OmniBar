import AppKit
import OmniBarCore
import SwiftUI
import UniformTypeIdentifiers

struct GeneralSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        SettingsPageContainer(
            title: "General",
            subtitle: "Manage active OmniBar modules, system permissions, and configuration backup"
        ) {
            SettingsCard("Modules") {
                ModuleToggleRow(
                    icon: "magnifyingglass",
                    title: "Spotlight Launcher",
                    subtitle: "Search apps, run custom commands, and calculate (⌘Space)",
                    isOn: Binding(
                        get: { appState.config.launcher.enabled },
                        set: {
                            appState.config.launcher.enabled = $0
                            appState.saveAndApplyConfig()
                        }
                    )
                )

                Divider().padding(.vertical, 8)

                ModuleToggleRow(
                    icon: "doc.on.clipboard",
                    title: "Clipboard History",
                    subtitle: "Alfred-style pasteboard history with preview and pinning (\(appState.config.clipboard.formattedShortcut))",
                    isOn: Binding(
                        get: { appState.config.clipboard.enabled },
                        set: {
                            appState.config.clipboard.enabled = $0
                            appState.saveAndApplyConfig()
                        }
                    )
                )

                Divider().padding(.vertical, 8)

                ModuleToggleRow(
                    icon: "keyboard",
                    title: "App Switcher",
                    subtitle: "Global ⌥ + Key app launching and hold-⌥ HUD",
                    isOn: Binding(
                        get: { appState.config.appSwitcherEnabled },
                        set: {
                            appState.config.appSwitcherEnabled = $0
                            appState.saveAndApplyConfig()
                        }
                    )
                )

                Divider().padding(.vertical, 8)

                ModuleToggleRow(
                    icon: "macwindow.on.rectangle",
                    title: "Window Management",
                    subtitle: "Spectacle-compatible snapping, halves/thirds, and multi-display moves",
                    isOn: Binding(
                        get: { appState.config.windowManager.enabled },
                        set: {
                            appState.config.windowManager.enabled = $0
                            appState.saveAndApplyConfig()
                        }
                    )
                )

                Divider().padding(.vertical, 8)

                ModuleToggleRow(
                    icon: "command",
                    title: "Key Remapper",
                    subtitle: "HID swaps & app-scoped modifier rules (replaces Karabiner-Elements)",
                    isOn: Binding(
                        get: { appState.config.keyRemapper.enabled },
                        set: {
                            appState.config.keyRemapper.enabled = $0
                            appState.saveAndApplyConfig()
                        }
                    )
                )

                Divider().padding(.vertical, 8)

                ModuleToggleRow(
                    icon: "arrow.triangle.branch",
                    title: "URL Router",
                    subtitle: "Route links by domain or scheme to browsers & Chrome profiles (replaces Finicky)",
                    isOn: Binding(
                        get: { appState.config.browserRouter.enabled },
                        set: {
                            appState.config.browserRouter.enabled = $0
                            appState.saveAndApplyConfig()
                        }
                    )
                )

                Divider().padding(.vertical, 8)

                ModuleToggleRow(
                    icon: "menubar.rectangle",
                    title: "Menu Bar Manager",
                    subtitle: "Collapsible menu bar separator with auto-hide timer",
                    isOn: Binding(
                        get: { appState.config.menuBar.enabled },
                        set: {
                            appState.config.menuBar.enabled = $0
                            appState.saveAndApplyConfig()
                        }
                    )
                )
            }

            SettingsCard("System") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch at Login")
                            .font(.system(size: 13, weight: .medium))
                        Text("Automatically start OmniBar when you log in")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { appState.launchAtLogin },
                            set: { appState.setLaunchAtLogin($0) }
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider().padding(.vertical, 8)

                HStack(spacing: 10) {
                    Image(systemName: appState.isAccessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(appState.isAccessibilityTrusted ? .green : .orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility Permission")
                            .font(.system(size: 13, weight: .medium))
                        Text(
                            appState.isAccessibilityTrusted
                            ? "Granted — Window Management can resize and move app windows"
                            : "Required for Window Management to move and resize windows"
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !appState.isAccessibilityTrusted {
                        Button("Grant Access") {
                            appState.requestAccessibilityPermission()
                        }
                    }

                    Button("Refresh") {
                        appState.refreshAccessibilityStatus()
                    }
                }
            }

            SettingsCard("Configuration") {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Local Config File")
                            .font(.system(size: 13, weight: .medium))
                        Text(appState.configFileURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }

                    HStack(spacing: 10) {
                        Button("Export Config...") {
                            exportConfig()
                        }
                        Button("Import Config...") {
                            importConfig()
                        }
                        Button("Reveal in Finder") {
                            appState.revealConfigInFinder()
                        }
                        Spacer()
                    }

                    if let status = appState.configStatusMessage {
                        Text(status)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func exportConfig() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "omnibar-config.json"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            appState.exportConfig(to: url)
        }
    }

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            appState.importConfig(from: url)
        }
    }
}
