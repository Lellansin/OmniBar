import AppKit
import OmniBarCore
import SwiftUI

struct ClipboardSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState
    @ObservedObject var clipboardManager: ClipboardManager

    private let maxItemChoices = [50, 100, 200, 500, 1000]
    private let retentionDayChoices = [1, 7, 14, 30]

    var body: some View {
        SettingsPageContainer(
            title: "Clipboard",
            subtitle: "Alfred-style clipboard history inside the shared Launcher panel (replaces Maccy)"
        ) {
            Button("Open Clipboard") {
                appState.toggleClipboard()
            }
            .disabled(!appState.config.clipboard.enabled)
        } content: {
            SettingsCard("Activation & Paste Behavior") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Enable Clipboard History", isOn: $appState.config.clipboard.enabled)
                        .onChange(of: appState.config.clipboard.enabled) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    Divider()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Global Toggle Shortcut")
                                .font(.system(size: 13, weight: .medium))
                            Text("Default is ⇧⌘C (also accessible via Launcher keyword \"cb\" or \"clip\")")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        KeyRecorderView(
                            keyCode: $appState.config.clipboard.toggleKeyCode,
                            modifierFlags: $appState.config.clipboard.toggleModifierFlags,
                            keyDisplay: $appState.config.clipboard.toggleKeyDisplay
                        ) {
                            appState.saveAndApplyConfig()
                        }
                        .frame(width: 120, height: 26)
                    }

                    Divider()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Paste Automatically on Return (↩)")
                                .font(.system(size: 13, weight: .medium))
                            Text(
                                appState.isAccessibilityTrusted
                                ? "Copies item and sends ⌘V to the previous app (press ⌘↩ to copy only)"
                                : "Accessibility permission is required to auto-paste (will copy to clipboard instead)"
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(appState.isAccessibilityTrusted ? Color.secondary : Color.orange)
                        }
                        Spacer()
                        Toggle("", isOn: $appState.config.clipboard.autoPaste)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .onChange(of: appState.config.clipboard.autoPaste) { _, _ in
                                appState.saveAndApplyConfig()
                            }
                    }
                }
            }

            SettingsCard("Storage & Privacy") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Retention Policy")
                                .font(.system(size: 13, weight: .medium))
                            Text("Prune older unpinned history by maximum item count or age")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $appState.config.clipboard.retentionMode) {
                            ForEach(ClipboardRetentionMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        .onChange(of: appState.config.clipboard.retentionMode) { _, _ in
                            appState.saveAndApplyConfig()
                        }
                    }

                    Divider()

                    if appState.config.clipboard.retentionMode == .count {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("History Limit")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Pinned items are kept when pruning older unpinned entries")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: $appState.config.clipboard.maxItems) {
                                ForEach(maxItemChoices, id: \.self) { count in
                                    Text("\(count) items").tag(count)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                            .onChange(of: appState.config.clipboard.maxItems) { _, _ in
                                appState.saveAndApplyConfig()
                            }
                        }
                    } else {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Keep History For")
                                    .font(.system(size: 13, weight: .medium))
                                Text("Pinned items are always kept regardless of age")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Picker("", selection: $appState.config.clipboard.retentionDays) {
                                ForEach(retentionDayChoices, id: \.self) { days in
                                    Text(days == 1 ? "Last 1 day" : "Last \(days) days").tag(days)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                            .onChange(of: appState.config.clipboard.retentionDays) { _, _ in
                                appState.saveAndApplyConfig()
                            }
                        }
                    }

                    Divider()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ignore Password Managers & Concealed Items")
                                .font(.system(size: 13, weight: .medium))
                            Text("Skips concealed/transient pasteboard types and apps like 1Password, Bitwarden, Keychain Access")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $appState.config.clipboard.ignoreConcealed)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .onChange(of: appState.config.clipboard.ignoreConcealed) { _, _ in
                                appState.saveAndApplyConfig()
                            }
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Stored Items: \(clipboardManager.items.count)")
                                .font(.system(size: 13, weight: .medium))
                            Text("Pinned items: \(clipboardManager.items.filter(\.isPinned).count)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Clear Unpinned") {
                            appState.clearUnpinnedClipboard()
                        }
                        .disabled(clipboardManager.items.allSatisfy(\.isPinned))

                        Button("Clear All", role: .destructive) {
                            appState.clearAllClipboard()
                        }
                        .disabled(clipboardManager.items.isEmpty)
                    }
                }
            }
        }
        .onAppear {
            appState.refreshAccessibilityStatus()
        }
    }
}
