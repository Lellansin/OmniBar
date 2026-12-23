import AppKit
import OmniBarCore
import SwiftUI
import UniformTypeIdentifiers

struct AppSwitcherSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState
    @State private var chromeProfiles: [ChromeProfile] = ChromeProfileReader.loadProfiles()

    var body: some View {
        SettingsPageContainer(
            title: "App Switcher",
            subtitle: "Launch or switch apps with global shortcuts (Manico-compatible)"
        ) {
            Button("Add App...") {
                addApplication()
            }
        } content: {
            SettingsCard("Behavior") {
                HStack(spacing: 20) {
                    Toggle("Enable App Switcher", isOn: $appState.config.appSwitcherEnabled)
                        .onChange(of: appState.config.appSwitcherEnabled) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    Toggle("Hide if frontmost", isOn: $appState.config.toggleHideIfFrontmost)
                        .onChange(of: appState.config.toggleHideIfFrontmost) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    Toggle("Hold ⌥ HUD", isOn: $appState.config.hudEnabled)
                        .onChange(of: appState.config.hudEnabled) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    Spacer()

                    Button("Preview HUD") {
                        appState.showHUD()
                    }
                    .disabled(!appState.config.appSwitcherEnabled)
                }
            }

            SettingsCard("Application Shortcuts (\(appState.config.shortcuts.count))") {
                if appState.config.shortcuts.isEmpty {
                    Text("No applications configured. Click \"Add App...\" to add one.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(appState.config.shortcuts.enumerated()), id: \.element.id) { index, _ in
                            HStack(spacing: 12) {
                                Image(nsImage: AppLauncher.icon(for: appState.config.shortcuts[index]))
                                    .resizable()
                                    .frame(width: 24, height: 24)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(appState.config.shortcuts[index].name)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(
                                        appState.config.shortcuts[index].appPath.isEmpty
                                        ? (appState.config.shortcuts[index].bundleIdentifier ?? "")
                                        : appState.config.shortcuts[index].appPath
                                    )
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                }

                                Spacer()

                                if ChromeProfileReader.isChrome(
                                    bundleIdentifier: appState.config.shortcuts[index].bundleIdentifier,
                                    appPath: appState.config.shortcuts[index].appPath
                                ), !chromeProfiles.isEmpty {
                                    Picker(
                                        "",
                                        selection: Binding<String?>(
                                            get: { appState.config.shortcuts[index].profileDirectory },
                                            set: { newDir in
                                                let current = appState.config.shortcuts[index]
                                                let baseName = current.name.components(separatedBy: " (").first ?? "Google Chrome"
                                                appState.config.shortcuts[index].profileDirectory = newDir
                                                if let newDir,
                                                   let matched = chromeProfiles.first(where: { $0.directory == newDir }) {
                                                    appState.config.shortcuts[index].profileDisplayName = matched.name
                                                    appState.config.shortcuts[index].name = "\(baseName) (\(matched.name))"
                                                } else {
                                                    appState.config.shortcuts[index].profileDisplayName = nil
                                                    appState.config.shortcuts[index].name = baseName
                                                }
                                                appState.saveAndApplyConfig()
                                            }
                                        )
                                    ) {
                                        Text("Any Profile").tag(String?.none)
                                        ForEach(chromeProfiles) { profile in
                                            Text("\(profile.name) (\(profile.directory))").tag(Optional(profile.directory))
                                        }
                                    }
                                    .labelsHidden()
                                    .frame(width: 148)
                                }

                                KeyRecorderView(
                                    keyCode: $appState.config.shortcuts[index].keyCode,
                                    modifierFlags: $appState.config.shortcuts[index].modifierFlags,
                                    keyDisplay: $appState.config.shortcuts[index].keyDisplay
                                ) {
                                    appState.saveAndApplyConfig()
                                }
                                .frame(width: 138, height: 26)

                                Button(role: .destructive) {
                                    appState.removeShortcut(id: appState.config.shortcuts[index].id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .help("Remove app from list")
                            }
                            .padding(.vertical, 6)

                            if index < appState.config.shortcuts.count - 1 {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            chromeProfiles = ChromeProfileReader.loadProfiles()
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
