import AppKit
import OmniBarCore
import SwiftUI

struct MigrationSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        SettingsPageContainer(
            title: "Migration",
            subtitle: "Import local configurations from Manico, Vanilla, and Spectacle"
        ) {
            SettingsCard("Local Import Status") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Manico Import")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(appState.config.importedFromManico ? "Imported (\(appState.config.shortcuts.filter(\.isBound).count) bound / \(appState.config.shortcuts.count) total)" : "Not imported")
                            .font(.system(size: 12))
                            .foregroundStyle(appState.config.importedFromManico ? .green : .secondary)
                    }

                    Divider()

                    HStack {
                        Text("Vanilla Import")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(appState.config.importedFromVanilla ? "Imported (toggle=\(Int(appState.config.menuBar.togglePreferredPosition ?? 0)), sep=\(Int(appState.config.menuBar.separatorPreferredPosition ?? 0)))" : "Not imported")
                            .font(.system(size: 12))
                            .foregroundStyle(appState.config.importedFromVanilla ? .green : .secondary)
                    }

                    Divider()

                    HStack {
                        Text("Spectacle Import")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(appState.config.importedFromSpectacle ? "Imported (\(appState.config.windowManager.shortcuts.filter(\.isBound).count) bound / \(appState.config.windowManager.shortcuts.count) total)" : "Not imported")
                            .font(.system(size: 12))
                            .foregroundStyle(appState.config.importedFromSpectacle ? .green : .secondary)
                    }

                    Divider()

                    HStack {
                        Text("Karabiner-Elements Import")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(appState.config.importedFromKarabiner ? "Imported (\(appState.config.keyRemapper.hidMappings.count) HID / \(appState.config.keyRemapper.complexRules.count) complex)" : "Not imported")
                            .font(.system(size: 12))
                            .foregroundStyle(appState.config.importedFromKarabiner ? .green : .secondary)
                    }
                }
            }

            HStack(spacing: 12) {
                Button("Re-import from Manico, Vanilla & Spectacle") {
                    appState.reimportFromLocalApps()
                }
                Button("Import from Karabiner-Elements") {
                    appState.importFromKarabiner()
                }
                if let status = appState.migrationStatusMessage {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let kStatus = appState.keyRemapperStatusMessage {
                    Text(kStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
