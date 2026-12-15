import AppKit
import OmniBarCore
import SwiftUI

struct WindowsSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        SettingsPageContainer(
            title: "Windows",
            subtitle: "Move, snap, and resize windows across displays (Spectacle-compatible)"
        ) {
            SettingsCard("Behavior & Permissions") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: appState.isAccessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                            .foregroundStyle(appState.isAccessibilityTrusted ? .green : .orange)
                        Text(
                            appState.isAccessibilityTrusted
                            ? "Accessibility permission granted"
                            : "Accessibility permission required to resize & move windows"
                        )
                        .font(.system(size: 12))
                        Spacer()
                        if !appState.isAccessibilityTrusted {
                            Button("Grant Access") {
                                appState.requestAccessibilityPermission()
                            }
                            .controlSize(.small)
                        }
                        Button("Refresh") {
                            appState.refreshAccessibilityStatus()
                        }
                        .controlSize(.small)
                    }

                    Divider()

                    HStack(spacing: 24) {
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
                }
            }

            SettingsCard("Window Shortcuts (\(appState.config.windowManager.shortcuts.count))") {
                LazyVStack(spacing: 0) {
                    ForEach(Array(appState.config.windowManager.shortcuts.enumerated()), id: \.element.id) { index, _ in
                        HStack(spacing: 12) {
                            Text(appState.config.windowManager.shortcuts[index].action.displayName)
                                .font(.system(size: 13, weight: .medium))

                            Text(appState.config.windowManager.shortcuts[index].action.rawValue)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)

                            Spacer()

                            KeyRecorderView(
                                keyCode: $appState.config.windowManager.shortcuts[index].keyCode,
                                modifierFlags: $appState.config.windowManager.shortcuts[index].modifierFlags,
                                keyDisplay: $appState.config.windowManager.shortcuts[index].keyDisplay
                            ) {
                                appState.saveAndApplyConfig()
                            }
                            .frame(width: 120, height: 26)
                        }
                        .padding(.vertical, 6)

                        if index < appState.config.windowManager.shortcuts.count - 1 {
                            Divider()
                        }
                    }
                }
            }
        }
    }
}
