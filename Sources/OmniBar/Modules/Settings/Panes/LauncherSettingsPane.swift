import AppKit
import OmniBarCore
import SwiftUI

struct LauncherSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState
    @State private var editingCommand: CustomCommand?
    @State private var isCreatingNew = false

    var body: some View {
        SettingsPageContainer(
            title: "Launcher",
            subtitle: "Spotlight-style search bar with custom URL, shell, and folder commands"
        ) {
            Button("New Command...") {
                editingCommand = CustomCommand(
                    title: "",
                    keyword: "",
                    subtitle: "",
                    kind: .url,
                    payload: "https://www.google.com/search?q={query}",
                    copyOutputToClipboard: false
                )
                isCreatingNew = true
            }
        } content: {
            SettingsCard("Activation & Behavior") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Toggle("Enable Spotlight Launcher", isOn: $appState.config.launcher.enabled)
                            .onChange(of: appState.config.launcher.enabled) { _, _ in
                                appState.saveAndApplyConfig()
                            }
                        Spacer()
                        Button("Open Launcher") {
                            appState.toggleLauncher()
                        }
                        .disabled(!appState.config.launcher.enabled)
                    }

                    Divider()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Global Toggle Shortcut")
                                .font(.system(size: 13, weight: .medium))
                            Text("Default is ⌘Space (quit Raycast or disable macOS Spotlight shortcut to avoid conflict)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        KeyRecorderView(
                            keyCode: $appState.config.launcher.toggleKeyCode,
                            modifierFlags: $appState.config.launcher.toggleModifierFlags,
                            keyDisplay: $appState.config.launcher.toggleKeyDisplay
                        ) {
                            appState.saveAndApplyConfig()
                        }
                        .frame(width: 120, height: 26)
                    }
                }
            }

            SettingsCard("Custom Commands (\(appState.config.launcher.customCommands.count))") {
                if appState.config.launcher.customCommands.isEmpty {
                    Text("No custom commands yet. Click \"New Command...\" to add one.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(appState.config.launcher.customCommands.enumerated()), id: \.element.id) { index, cmd in
                            HStack(spacing: 12) {
                                Image(systemName: cmd.iconName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 26, height: 26)
                                    .background(Color.accentColor.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(cmd.title)
                                            .font(.system(size: 13, weight: .medium))
                                        if !cmd.keyword.isEmpty {
                                            Text(cmd.keyword)
                                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.primary.opacity(0.08))
                                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                        }
                                        Text(cmd.kind.displayName)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(cmd.payload)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }

                                Spacer()

                                Button("Edit") {
                                    editingCommand = cmd
                                    isCreatingNew = false
                                }
                                .controlSize(.small)

                                Button(role: .destructive) {
                                    appState.removeCustomCommand(id: cmd.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 6)

                            if index < appState.config.launcher.customCommands.count - 1 {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $editingCommand) { draft in
            CustomCommandEditorSheet(
                command: draft,
                isNew: isCreatingNew,
                onSave: { saved in
                    if isCreatingNew {
                        appState.addCustomCommand(saved)
                    } else {
                        appState.updateCustomCommand(saved)
                    }
                    editingCommand = nil
                },
                onCancel: {
                    editingCommand = nil
                }
            )
        }
    }
}

private struct CustomCommandEditorSheet: View {
    @State var command: CustomCommand
    let isNew: Bool
    let onSave: (CustomCommand) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Custom Command" : "Edit Custom Command")
                .font(.headline)

            Form {
                TextField("Title", text: $command.title)
                TextField("Keyword (e.g. g, ip, notes)", text: $command.keyword)
                TextField("Subtitle (optional)", text: $command.subtitle)

                Picker("Type", selection: $command.kind) {
                    ForEach(CustomCommandKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .onChange(of: command.kind) { _, newKind in
                    if command.iconName.isEmpty || CustomCommandKind.allCases.map(\.defaultIconName).contains(command.iconName) {
                        command.iconName = newKind.defaultIconName
                    }
                }

                TextField(payloadPlaceholder, text: $command.payload)
                if command.kind == .scriptFilter {
                    TextField(
                        "Action URL Template (e.g. https://example.com/app/{item}/)",
                        text: Binding(
                            get: { command.actionURLTemplate ?? "" },
                            set: { command.actionURLTemplate = $0.isEmpty ? nil : $0 }
                        )
                    )
                    Text("Script outputs a JSON array or plain lines (`OMNIBAR_QUERY` holds typed arguments). `{item}` is replaced with the selected item.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Use {query} as placeholder for arguments typed after the keyword (e.g. `g swift` → `{query}` = `swift`).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                TextField("SF Symbol Icon (optional)", text: $command.iconName)

                if command.kind == .shell {
                    Toggle("Copy command output to clipboard", isOn: $command.copyOutputToClipboard)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    var trimmed = command
                    trimmed.title = trimmed.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    trimmed.keyword = trimmed.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                    trimmed.payload = trimmed.payload.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.iconName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        trimmed.iconName = trimmed.kind.defaultIconName
                    }
                    onSave(trimmed)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(
                    command.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    command.payload.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private var payloadPlaceholder: String {
        switch command.kind {
        case .url: return "URL Template (e.g. https://example.com?q={query})"
        case .shell: return "Shell Command (e.g. uuidgen | tr '[:upper:]' '[:lower:]')"
        case .openPath: return "File or Folder Path (e.g. ~/Downloads)"
        case .scriptFilter: return "Shell Script (outputs JSON or lines)"
        }
    }
}
