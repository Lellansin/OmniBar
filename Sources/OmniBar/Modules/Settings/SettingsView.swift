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
    case keyRemapper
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
        case .keyRemapper: return "Key Remapper"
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
        case .keyRemapper: return "command"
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

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }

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
                    Text("v\(appVersion)")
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
        case .keyRemapper: return !appState.config.keyRemapper.enabled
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
            case .keyRemapper:
                KeyRemapperSettingsPane(appState: appState, keyRemapperManager: appState.keyRemapperManager)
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
