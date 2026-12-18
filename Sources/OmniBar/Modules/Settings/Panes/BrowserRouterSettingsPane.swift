import AppKit
import OmniBarCore
import SwiftUI

struct BrowserRouterSettingsPane: View {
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

                    Toggle("Focus existing Chrome tab if URL is already open", isOn: $appState.config.browserRouter.reuseExistingChromeTab)
                        .onChange(of: appState.config.browserRouter.reuseExistingChromeTab) { _, _ in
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
