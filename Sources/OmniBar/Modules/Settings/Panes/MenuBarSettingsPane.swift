import AppKit
import OmniBarCore
import SwiftUI

struct MenuBarSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        SettingsPageContainer(
            title: "Menu Bar",
            subtitle: "Hide and reveal menu bar status items (Vanilla-compatible)"
        ) {
            SettingsCard("Collapsing Behavior") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Enable Menu Bar Manager", isOn: $appState.config.menuBar.enabled)
                        .onChange(of: appState.config.menuBar.enabled) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    Divider()

                    Toggle("Start collapsed at launch", isOn: $appState.config.menuBar.startCollapsed)
                        .onChange(of: appState.config.menuBar.startCollapsed) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    Divider()

                    Toggle("Automatically re-collapse after delay", isOn: $appState.config.menuBar.autoHide)
                        .onChange(of: appState.config.menuBar.autoHide) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    HStack(spacing: 12) {
                        Text("Auto-hide delay: \(Int(appState.config.menuBar.autoHideDelay))s")
                            .font(.system(size: 12))
                            .frame(width: 120, alignment: .leading)
                        Slider(value: $appState.config.menuBar.autoHideDelay, in: 3...30, step: 1) { _ in
                            appState.saveAndApplyConfig()
                        }
                    }
                    .disabled(!appState.config.menuBar.autoHide)
                }
            }

            SettingsCard("Notch & Spacing Optimization") {
                VStack(alignment: .leading, spacing: 12) {
                    if let rightWidth = MenuBarSpacingManager.notchRightSpaceWidth() {
                        Text("Notch display detected — \(Int(rightWidth))pt available to the right of the camera.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Standard display menu bar layout.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    Toggle("Hide separator dot when expanded (0pt width)", isOn: $appState.config.menuBar.hideSeparatorWhenExpanded)
                        .onChange(of: appState.config.menuBar.hideSeparatorWhenExpanded) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Icon Spacing Preset")
                            .font(.system(size: 12, weight: .medium))

                        Picker(
                            "",
                            selection: Binding(
                                get: { appState.config.menuBar.spacingPreset },
                                set: { appState.applyMenuBarSpacing($0, refreshNow: true) }
                            )
                        ) {
                            ForEach(MenuBarSpacingPreset.allCases) { preset in
                                Text(preset.displayName).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)

                        Text("Tightens macOS menu bar icon padding so more icons fit beside the MacBook camera notch.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        Button("Apply & Refresh Menu Bar") {
                            appState.applyMenuBarSpacing(appState.config.menuBar.spacingPreset, refreshNow: true)
                        }
                        if let status = appState.menuBarStatusMessage {
                            Text(status)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            SettingsCard("Tips") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Hold ⌘ in the menu bar to temporarily reveal the separator dot (`•`), then ⌘ + drag it or the chevron (`›`) to set which icons hide when collapsed.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Button("Expand / Collapse Now") {
                        appState.toggleMenuBar()
                    }
                }
            }
        }
    }
}
