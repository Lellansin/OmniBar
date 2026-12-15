import AppKit
import OmniBarCore
import SwiftUI

struct ExtensionsSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState

    var body: some View {
        SettingsPageContainer(
            title: "Workflows & Extensions",
            subtitle: "Pluggable Launcher workflows stored in ~/Library/Application Support/OmniBar/workflows"
        ) {
            HStack(spacing: 8) {
                Button("Open Folder") {
                    appState.openWorkflowsFolder()
                }
                Button("Reload") {
                    appState.reloadWorkflows()
                }
            }
        } content: {
            SettingsCard("Installed Workflows (\(appState.workflows.count))") {
                if appState.workflows.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No workflows installed.")
                            .font(.system(size: 13, weight: .medium))
                        Text("Drop a folder containing a `workflow.json` manifest into ~/Library/Application Support/OmniBar/workflows and click Reload.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(appState.workflows.enumerated()), id: \.element.id) { index, wf in
                            WorkflowRowView(appState: appState, workflow: wf)
                                .padding(.vertical, 8)
                            if index < appState.workflows.count - 1 {
                                Divider()
                            }
                        }
                    }
                }
            }

            SettingsCard("Roadmap") {
                VStack(alignment: .leading, spacing: 12) {
                    RoadmapRow(
                        icon: "bubble.left.and.text.bubble.right",
                        title: "AI Agent Session Search",
                        detail: "Search and jump straight to Claude Code, Codex, and Antigravity sessions."
                    )
                    Divider()
                    RoadmapRow(
                        icon: "flowchart",
                        title: "Workflow Chaining",
                        detail: "Multi-step script filter actions and JSON argument passing."
                    )
                }
            }
        }
        .onAppear {
            appState.reloadWorkflows()
        }
    }
}

private struct WorkflowRowView: View {
    @ObservedObject var appState: OmniBarAppState
    let workflow: LoadedWorkflow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: workflow.manifest.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 26, height: 26)
                    .background(Color.accentColor.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(workflow.manifest.name)
                            .font(.system(size: 13, weight: .semibold))
                        Text("v\(workflow.manifest.version)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    if !workflow.manifest.description.isEmpty {
                        Text(workflow.manifest.description)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Toggle(
                    "",
                    isOn: Binding(
                        get: { workflow.manifest.enabled },
                        set: { appState.setWorkflowEnabled(id: workflow.id, enabled: $0) }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
            }

            if !workflow.manifest.triggers.isEmpty {
                HStack(spacing: 6) {
                    ForEach(workflow.manifest.triggers) { trigger in
                        Text("\(trigger.keyword) → \(trigger.title)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }

            if !workflow.manifest.env.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(workflow.manifest.env.keys.sorted(), id: \.self) { key in
                        HStack(spacing: 8) {
                            Text(key)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 120, alignment: .leading)

                            TextField(
                                key,
                                text: Binding(
                                    get: { workflow.manifest.env[key] ?? "" },
                                    set: { appState.updateWorkflowEnv(id: workflow.id, key: key, value: $0) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }
}
