import AppKit
import OmniBarCore
import SwiftUI
import UniformTypeIdentifiers

private enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case launcher
    case clipboard
    case appSwitcher
    case windows
    case browserRouter
    case menuBar
    case migration
    case extensions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .launcher: return "Launcher"
        case .clipboard: return "Clipboard"
        case .appSwitcher: return "App Switcher"
        case .windows: return "Windows"
        case .browserRouter: return "URL Router"
        case .menuBar: return "Menu Bar"
        case .migration: return "Migration"
        case .extensions: return "Extensions"
        }
    }

    var icon: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .launcher: return "magnifyingglass"
        case .clipboard: return "doc.on.clipboard"
        case .appSwitcher: return "keyboard"
        case .windows: return "macwindow.on.rectangle"
        case .browserRouter: return "arrow.triangle.branch"
        case .menuBar: return "menubar.rectangle"
        case .migration: return "arrow.triangle.2.circlepath"
        case .extensions: return "sparkles"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var appState: OmniBarAppState
    @State private var selectedSection: SettingsSection = .general

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailPane
        }
        .frame(minWidth: 700, minHeight: 480)
        .onAppear {
            appState.refreshAccessibilityStatus()
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "command.square.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("OmniBar")
                        .font(.system(size: 14, weight: .semibold))
                    Text("v0.1.0")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 10)

            ForEach(SettingsSection.allCases) { section in
                SidebarRow(
                    title: section.title,
                    icon: section.icon,
                    isSelected: selectedSection == section,
                    isDisabledBadge: isSectionDisabled(section)
                ) {
                    selectedSection = section
                }
            }

            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(width: 192)
        .background(Color.primary.opacity(0.025))
    }

    private func isSectionDisabled(_ section: SettingsSection) -> Bool {
        switch section {
        case .launcher: return !appState.config.launcher.enabled
        case .clipboard: return !appState.config.clipboard.enabled
        case .appSwitcher: return !appState.config.appSwitcherEnabled
        case .windows: return !appState.config.windowManager.enabled
        case .browserRouter: return !appState.config.browserRouter.enabled
        case .menuBar: return !appState.config.menuBar.enabled
        default: return false
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        Group {
            switch selectedSection {
            case .general:
                GeneralSettingsPane(appState: appState)
            case .launcher:
                LauncherSettingsPane(appState: appState)
            case .clipboard:
                ClipboardSettingsPane(appState: appState, clipboardManager: appState.clipboardManager)
            case .appSwitcher:
                AppSwitcherSettingsPane(appState: appState)
            case .windows:
                WindowsSettingsPane(appState: appState)
            case .browserRouter:
                BrowserRouterSettingsPane(appState: appState, browserRouter: appState.browserRouter)
            case .menuBar:
                MenuBarSettingsPane(appState: appState)
            case .migration:
                MigrationSettingsPane(appState: appState)
            case .extensions:
                ExtensionsSettingsPane(appState: appState)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SidebarRow: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let isDisabledBadge: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(.primary)

                Spacer()

                if isDisabledBadge {
                    Text("Off")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SettingsPageContainer<HeaderAccessory: View, Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let headerAccessory: () -> HeaderAccessory
    @ViewBuilder let content: () -> Content

    init(
        title: String,
        subtitle: String,
        @ViewBuilder headerAccessory: @escaping () -> HeaderAccessory = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.headerAccessory = headerAccessory
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 18, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                headerAccessory()
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
            }
        }
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String?
    @ViewBuilder let content: () -> Content

    init(_ title: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }
}

private struct GeneralSettingsPane: View {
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

private struct ModuleToggleRow: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15))
                .frame(width: 22)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

private struct AppSwitcherSettingsPane: View {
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
                                .frame(width: 112, height: 26)

                                Button(role: .destructive) {
                                    appState.removeShortcut(id: appState.config.shortcuts[index].id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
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

private struct WindowsSettingsPane: View {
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

private struct MenuBarSettingsPane: View {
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

private struct MigrationSettingsPane: View {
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
                }
            }

            HStack(spacing: 12) {
                Button("Re-import from Manico, Vanilla & Spectacle") {
                    appState.reimportFromLocalApps()
                }
                if let status = appState.migrationStatusMessage {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct ExtensionsSettingsPane: View {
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


private struct ClipboardSettingsPane: View {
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

private struct LauncherSettingsPane: View {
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


private struct BrowserRouterSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState
    @ObservedObject var browserRouter: BrowserRouter

    @State private var installedBrowsers: [InstalledBrowserOption] = BrowserRouter.installedBrowserOptions()
    @State private var chromeProfiles: [ChromeProfile] = ChromeProfileReader.loadProfiles()
    @State private var testURLInput: String = "https://example.com"
    @State private var editingRewrite: URLRewriteRule?
    @State private var isCreatingRewrite = false
    @State private var editingRule: BrowserRouteRule?
    @State private var isCreatingRule = false

    private var liveResolution: URLRouteResolution? {
        guard let url = URL(string: testURLInput.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme != nil else {
            return nil
        }
        return URLRouterEngine.resolve(url, config: appState.config.browserRouter)
    }

    var body: some View {
        SettingsPageContainer(
            title: "URL Router",
            subtitle: "Finicky-compatible URL rewriting and domain routing across browsers and Chrome profiles"
        ) {
            Button("Import ~/.finicky.js") {
                appState.importFromFinicky()
            }
        } content: {
            SettingsCard("Default Browser & Fallback") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: appState.isDefaultBrowser ? "checkmark.circle.fill" : "globe")
                            .font(.system(size: 16))
                            .foregroundStyle(appState.isDefaultBrowser ? .green : .orange)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("System Default Browser")
                                .font(.system(size: 13, weight: .medium))
                            Text(
                                appState.isDefaultBrowser
                                ? "OmniBar handles system http/https links before opening your target browser"
                                : "Set OmniBar as default browser so clicked links route through your rules"
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if !appState.isDefaultBrowser {
                            Button("Set as Default Browser") {
                                appState.setAsDefaultBrowser()
                            }
                        }

                        Button("Refresh") {
                            appState.refreshDefaultBrowserStatus()
                        }
                    }

                    if let status = appState.browserRouterStatusMessage {
                        Text(status)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    Divider()

                    Toggle("Enable URL Routing Rules", isOn: $appState.config.browserRouter.enabled)
                        .onChange(of: appState.config.browserRouter.enabled) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    Divider()

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Default Fallback Browser")
                                .font(.system(size: 13, weight: .medium))
                            Text("Used for http/https links that do not match any custom rule")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        Picker(
                            "",
                            selection: Binding<String>(
                                get: { appState.config.browserRouter.defaultBrowserName },
                                set: { newName in
                                    appState.config.browserRouter.defaultBrowserName = newName
                                    if let match = installedBrowsers.first(where: { $0.name == newName }) {
                                        appState.config.browserRouter.defaultBrowserBundleID = match.bundleID
                                        appState.config.browserRouter.defaultBrowserPath = match.path
                                    } else {
                                        let meta = FinickyImporter.knownAppMetadata(for: newName)
                                        appState.config.browserRouter.defaultBrowserBundleID = meta.bundleID
                                        appState.config.browserRouter.defaultBrowserPath = meta.path
                                    }
                                    if !ChromeProfileReader.isChrome(
                                        bundleIdentifier: appState.config.browserRouter.defaultBrowserBundleID,
                                        appPath: appState.config.browserRouter.defaultBrowserPath ?? ""
                                    ) {
                                        appState.config.browserRouter.defaultProfileDirectory = nil
                                    }
                                    appState.saveAndApplyConfig()
                                }
                            )
                        ) {
                            ForEach(installedBrowsers) { browser in
                                Text(browser.name).tag(browser.name)
                            }
                            if !installedBrowsers.contains(where: { $0.name == appState.config.browserRouter.defaultBrowserName }) {
                                Text(appState.config.browserRouter.defaultBrowserName)
                                    .tag(appState.config.browserRouter.defaultBrowserName)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 160)

                        if ChromeProfileReader.isChrome(
                            bundleIdentifier: appState.config.browserRouter.defaultBrowserBundleID,
                            appPath: appState.config.browserRouter.defaultBrowserPath ?? ""
                        ), !chromeProfiles.isEmpty {
                            Picker(
                                "",
                                selection: Binding<String?>(
                                    get: { appState.config.browserRouter.defaultProfileDirectory },
                                    set: { newDir in
                                        appState.config.browserRouter.defaultProfileDirectory = newDir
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
                            .frame(width: 145)
                        }
                    }
                }
            }

            SettingsCard("URL Tester") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("https://example.com/path", text: $testURLInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                        Button("Open") {
                            if let url = URL(string: testURLInput.trimmingCharacters(in: .whitespacesAndNewlines)),
                               url.scheme != nil {
                                appState.testRouteURL(url)
                            }
                        }
                        .disabled(liveResolution == nil)
                    }

                    if let res = liveResolution {
                        VStack(alignment: .leading, spacing: 3) {
                            if res.finalURL != res.originalURL {
                                Text("Rewrite: \(res.finalURL.absoluteString)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 6) {
                                Text("Target:")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(routeSummaryText(res))
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                        }
                    }
                }
            }

            SettingsCard("URL Rewrites (\(appState.config.browserRouter.rewrites.count))") {
                VStack(alignment: .leading, spacing: 8) {
                    if appState.config.browserRouter.rewrites.isEmpty {
                        Text("No URL rewrite rules configured.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(appState.config.browserRouter.rewrites.enumerated()), id: \.element.id) { idx, _ in
                                let rule = appState.config.browserRouter.rewrites[idx]
                                HStack(spacing: 10) {
                                    Toggle("", isOn: $appState.config.browserRouter.rewrites[idx].enabled)
                                        .labelsHidden()
                                        .toggleStyle(.switch)
                                        .onChange(of: appState.config.browserRouter.rewrites[idx].enabled) { _, _ in
                                            appState.saveAndApplyConfig()
                                        }

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rule.name)
                                            .font(.system(size: 13, weight: .medium))
                                        Text(rewriteSubtitle(rule))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer()

                                    Button("Edit") {
                                        isCreatingRewrite = false
                                        editingRewrite = rule
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button(role: .destructive) {
                                        appState.config.browserRouter.rewrites.removeAll { $0.id == rule.id }
                                        appState.saveAndApplyConfig()
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.vertical, 6)

                                if idx < appState.config.browserRouter.rewrites.count - 1 {
                                    Divider()
                                }
                            }
                        }
                    }

                    Divider()

                    HStack {
                        Spacer()
                        Button("Add Rewrite...") {
                            isCreatingRewrite = true
                            editingRewrite = URLRewriteRule(
                                name: "Custom Rewrite",
                                hostPatterns: [],
                                pathPrefix: nil,
                                replaceScheme: nil,
                                replaceHost: nil
                            )
                        }
                    }
                }
            }

            SettingsCard("Routing Rules (\(appState.config.browserRouter.rules.count))") {
                VStack(alignment: .leading, spacing: 8) {
                    if appState.config.browserRouter.rules.isEmpty {
                        Text("No routing rules configured. Click \"Add Rule...\" or import ~/.finicky.js.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(appState.config.browserRouter.rules.enumerated()), id: \.element.id) { idx, _ in
                                let rule = appState.config.browserRouter.rules[idx]
                                HStack(spacing: 10) {
                                    Toggle("", isOn: $appState.config.browserRouter.rules[idx].enabled)
                                        .labelsHidden()
                                        .toggleStyle(.switch)
                                        .onChange(of: appState.config.browserRouter.rules[idx].enabled) { _, _ in
                                            appState.saveAndApplyConfig()
                                        }

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(rule.name)
                                                .font(.system(size: 13, weight: .medium))
                                            Text(ruleTargetBadge(rule))
                                                .font(.system(size: 10.5, weight: .medium))
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Color.primary.opacity(0.08))
                                                .clipShape(Capsule())
                                        }
                                        Text(ruleConditionSubtitle(rule))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer()

                                    Button {
                                        appState.moveBrowserRouteRule(from: idx, offset: -1)
                                    } label: {
                                        Image(systemName: "arrow.up")
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(idx == 0)

                                    Button {
                                        appState.moveBrowserRouteRule(from: idx, offset: 1)
                                    } label: {
                                        Image(systemName: "arrow.down")
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(idx == appState.config.browserRouter.rules.count - 1)

                                    Button("Edit") {
                                        isCreatingRule = false
                                        editingRule = rule
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button(role: .destructive) {
                                        appState.config.browserRouter.rules.removeAll { $0.id == rule.id }
                                        appState.saveAndApplyConfig()
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .padding(.vertical, 6)

                                if idx < appState.config.browserRouter.rules.count - 1 {
                                    Divider()
                                }
                            }
                        }
                    }

                    Divider()

                    HStack {
                        Spacer()
                        Button("Add Rule...") {
                            isCreatingRule = true
                            editingRule = BrowserRouteRule(
                                name: "New Route Rule",
                                schemes: [],
                                hostPatterns: [],
                                browserName: "Google Chrome",
                                browserBundleID: "com.google.Chrome",
                                browserPath: "/Applications/Google Chrome.app",
                                profileDirectory: nil
                            )
                        }
                    }
                }
            }

            if !browserRouter.recentEvents.isEmpty {
                SettingsCard("Recent Routed URLs") {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(browserRouter.recentEvents.prefix(8)) { event in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.targetSummary)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(event.finalURL)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            if event.id != browserRouter.recentEvents.prefix(8).last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            installedBrowsers = BrowserRouter.installedBrowserOptions()
            chromeProfiles = ChromeProfileReader.loadProfiles()
            appState.refreshDefaultBrowserStatus()
        }
        .sheet(item: $editingRewrite) { rewrite in
            URLRewriteEditorSheet(
                rule: rewrite,
                isNew: isCreatingRewrite,
                onSave: { saved in
                    if isCreatingRewrite {
                        appState.config.browserRouter.rewrites.append(saved)
                    } else if let idx = appState.config.browserRouter.rewrites.firstIndex(where: { $0.id == saved.id }) {
                        appState.config.browserRouter.rewrites[idx] = saved
                    }
                    appState.saveAndApplyConfig()
                    editingRewrite = nil
                },
                onCancel: {
                    editingRewrite = nil
                }
            )
        }
        .sheet(item: $editingRule) { rule in
            BrowserRouteRuleEditorSheet(
                rule: rule,
                isNew: isCreatingRule,
                installedBrowsers: installedBrowsers,
                chromeProfiles: chromeProfiles,
                onSave: { saved in
                    if isCreatingRule {
                        appState.config.browserRouter.rules.append(saved)
                    } else if let idx = appState.config.browserRouter.rules.firstIndex(where: { $0.id == saved.id }) {
                        appState.config.browserRouter.rules[idx] = saved
                    }
                    appState.saveAndApplyConfig()
                    editingRule = nil
                },
                onCancel: {
                    editingRule = nil
                }
            )
        }
    }

    private func routeSummaryText(_ res: URLRouteResolution) -> String {
        var text = res.browserName ?? "System Handler"
        if let profileDir = res.profileDirectory, !profileDir.isEmpty {
            if let profile = chromeProfiles.first(where: { $0.directory == profileDir }) {
                text += " • \(profile.name) (\(profileDir))"
            } else {
                text += " • \(profileDir)"
            }
        }
        if let ruleName = res.matchedRuleName {
            text += " [rule: \(ruleName)]"
        } else {
            text += " [default fallback]"
        }
        return text
    }

    private func rewriteSubtitle(_ rule: URLRewriteRule) -> String {
        let hosts = rule.hostPatterns.joined(separator: ", ")
        let prefix = (rule.pathPrefix?.isEmpty == false) ? " path:\(rule.pathPrefix!)" : ""
        let target = [rule.replaceScheme.map { "\($0)://" }, rule.replaceHost].compactMap { $0 }.joined()
        return "\(hosts)\(prefix) → \(target)"
    }

    private func ruleTargetBadge(_ rule: BrowserRouteRule) -> String {
        if let dir = rule.profileDirectory, !dir.isEmpty {
            if let profile = chromeProfiles.first(where: { $0.directory == dir }) {
                return "\(rule.browserName) • \(profile.name)"
            }
            return "\(rule.browserName) • \(dir)"
        }
        return rule.browserName
    }

    private func ruleConditionSubtitle(_ rule: BrowserRouteRule) -> String {
        var parts: [String] = []
        if !rule.schemes.isEmpty {
            parts.append("scheme: " + rule.schemes.joined(separator: ", "))
        }
        if !rule.hostPatterns.isEmpty {
            parts.append(rule.hostPatterns.joined(separator: ", "))
        }
        return parts.joined(separator: " • ")
    }
}

private struct URLRewriteEditorSheet: View {
    @State var rule: URLRewriteRule
    let isNew: Bool
    let onSave: (URLRewriteRule) -> Void
    let onCancel: () -> Void

    @State private var hostPatternsText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New URL Rewrite" : "Edit URL Rewrite")
                .font(.headline)

            Form {
                TextField("Name", text: $rule.name)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Host Patterns (one per line: exact, *.example.com, or /regex/)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $hostPatternsText)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(height: 84)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
                }
                TextField(
                    "Path Prefix (optional, e.g. /client/)",
                    text: Binding(
                        get: { rule.pathPrefix ?? "" },
                        set: { rule.pathPrefix = $0.isEmpty ? nil : $0 }
                    )
                )
                TextField(
                    "Replace Scheme (optional, e.g. lark)",
                    text: Binding(
                        get: { rule.replaceScheme ?? "" },
                        set: { rule.replaceScheme = $0.isEmpty ? nil : $0 }
                    )
                )
                TextField(
                    "Replace Host (optional, e.g. applink.feishu.cn)",
                    text: Binding(
                        get: { rule.replaceHost ?? "" },
                        set: { rule.replaceHost = $0.isEmpty ? nil : $0 }
                    )
                )
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    var next = rule
                    next.name = next.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    next.hostPatterns = hostPatternsText
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    onSave(next)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            hostPatternsText = rule.hostPatterns.joined(separator: "\n")
        }
    }
}

private struct BrowserRouteRuleEditorSheet: View {
    @State var rule: BrowserRouteRule
    let isNew: Bool
    let installedBrowsers: [InstalledBrowserOption]
    let chromeProfiles: [ChromeProfile]
    let onSave: (BrowserRouteRule) -> Void
    let onCancel: () -> Void

    @State private var schemesText: String = ""
    @State private var hostPatternsText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Routing Rule" : "Edit Routing Rule")
                .font(.headline)

            Form {
                TextField("Rule Name", text: $rule.name)
                TextField("Schemes (comma-separated, optional, e.g. lark)", text: $schemesText)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Host Patterns (one per line: exact, *.example.com, or /regex/)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $hostPatternsText)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(height: 110)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
                }

                Picker("Target Application", selection: $rule.browserName) {
                    ForEach(installedBrowsers) { browser in
                        Text(browser.name).tag(browser.name)
                    }
                    if !installedBrowsers.contains(where: { $0.name == rule.browserName }) {
                        Text(rule.browserName).tag(rule.browserName)
                    }
                }
                .onChange(of: rule.browserName) { _, newName in
                    if let match = installedBrowsers.first(where: { $0.name == newName }) {
                        rule.browserBundleID = match.bundleID
                        rule.browserPath = match.path
                    } else {
                        let meta = FinickyImporter.knownAppMetadata(for: newName)
                        rule.browserBundleID = meta.bundleID
                        rule.browserPath = meta.path
                    }
                    if !ChromeProfileReader.isChrome(
                        bundleIdentifier: rule.browserBundleID,
                        appPath: rule.browserPath ?? ""
                    ) {
                        rule.profileDirectory = nil
                        rule.profileDisplayName = nil
                    }
                }

                if ChromeProfileReader.isChrome(
                    bundleIdentifier: rule.browserBundleID,
                    appPath: rule.browserPath ?? ""
                ), !chromeProfiles.isEmpty {
                    Picker("Chrome Profile", selection: $rule.profileDirectory) {
                        Text("Any Profile").tag(String?.none)
                        ForEach(chromeProfiles) { profile in
                            Text("\(profile.name) (\(profile.directory))").tag(Optional(profile.directory))
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    var next = rule
                    next.name = next.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    next.schemes = schemesText
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: ":", with: "") }
                        .filter { !$0.isEmpty }
                    next.hostPatterns = hostPatternsText
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    if let dir = next.profileDirectory,
                       let profile = chromeProfiles.first(where: { $0.directory == dir }) {
                        next.profileDisplayName = profile.name
                    } else {
                        next.profileDisplayName = nil
                    }
                    onSave(next)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear {
            schemesText = rule.schemes.joined(separator: ", ")
            hostPatternsText = rule.hostPatterns.joined(separator: "\n")
        }
    }
}
