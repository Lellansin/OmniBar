import AppKit
import Foundation
import OmniBarCore

struct RoutedURLEvent: Identifiable {
    let id = UUID()
    let timestamp: Date
    let originalURL: String
    let finalURL: String
    let targetSummary: String
}

struct InstalledBrowserOption: Identifiable, Hashable {
    var id: String { path }
    let name: String
    let bundleID: String?
    let path: String
}

@MainActor
final class BrowserRouter: ObservableObject {
    @Published private(set) var recentEvents: [RoutedURLEvent] = []

    static var isDefaultBrowser: Bool {
        guard let probe = URL(string: "https://example.com"),
              let handlerURL = NSWorkspace.shared.urlForApplication(toOpen: probe) else {
            return false
        }
        return handlerURL.resolvingSymlinksInPath().standardizedFileURL
            == Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL
    }

    static func requestSetAsDefaultBrowser(completion: @escaping @MainActor (Bool) -> Void) {
        let appURL = Bundle.main.bundleURL
        NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "http") { error in
            if let error {
                AppLogger.shared.log("BrowserRouter: Failed setting default browser: \(error.localizedDescription)")
            }
            Task { @MainActor in
                completion(Self.isDefaultBrowser)
            }
        }
    }

    static func installedBrowserOptions() -> [InstalledBrowserOption] {
        var seenPaths = Set<String>()
        var options: [InstalledBrowserOption] = []
        let selfPath = Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        let selfBundleID = Bundle.main.bundleIdentifier?.lowercased()

        func appendApp(at url: URL) {
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL
            let path = resolved.path
            guard path != selfPath,
                  !seenPaths.contains(path),
                  FileManager.default.fileExists(atPath: path) else {
                return
            }
            let bundle = Bundle(url: resolved)
            let bundleID = bundle?.bundleIdentifier
            if let selfBundleID, bundleID?.lowercased() == selfBundleID {
                return
            }
            let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? resolved.deletingPathExtension().lastPathComponent
            seenPaths.insert(path)
            options.append(InstalledBrowserOption(name: name, bundleID: bundleID, path: path))
        }

        if let httpsProbe = URL(string: "https://example.com") {
            for url in NSWorkspace.shared.urlsForApplications(toOpen: httpsProbe) {
                appendApp(at: url)
            }
        }

        let extraPaths = [
            "/Applications/Google Chrome.app",
            "/System/Applications/Safari.app",
            "/Applications/Lark.app",
            "/Applications/Arc.app",
            "/Applications/Firefox.app",
            "/Applications/Brave Browser.app",
            "/Applications/Microsoft Edge.app"
        ]
        for path in extraPaths {
            appendApp(at: URL(fileURLWithPath: path))
        }

        return options.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func open(urls: [URL], config: BrowserRouterConfig) {
        for url in urls {
            openSingle(url: url, config: config)
        }
    }

    private func openSingle(url: URL, config: BrowserRouterConfig) {
        let resolution = URLRouterEngine.resolve(url, config: config)
        let targetAppURL = resolveApplicationURL(for: resolution)

        var targetSummary = resolution.browserName ?? "System Default"
        if let profileDir = resolution.profileDirectory, !profileDir.isEmpty {
            targetSummary += " (\(profileDir))"
        }
        if let ruleName = resolution.matchedRuleName {
            targetSummary += " [\(ruleName)]"
        }

        AppLogger.shared.log(
            "BrowserRouter: \(url.absoluteString) -> \(resolution.finalURL.absoluteString) via \(targetSummary)"
        )

        recentEvents.insert(
            RoutedURLEvent(
                timestamp: Date(),
                originalURL: url.absoluteString,
                finalURL: resolution.finalURL.absoluteString,
                targetSummary: targetSummary
            ),
            at: 0
        )
        if recentEvents.count > 25 {
            recentEvents.removeLast(recentEvents.count - 25)
        }

        guard let appURL = targetAppURL else {
            let scheme = resolution.finalURL.scheme?.lowercased() ?? ""
            if scheme != "http" && scheme != "https" {
                NSWorkspace.shared.open(resolution.finalURL)
            } else {
                AppLogger.shared.log("BrowserRouter: No fallback browser located for \(resolution.finalURL.absoluteString)")
            }
            return
        }

        // Guard against infinite self-dispatch if OmniBar is set as default browser.
        if isSelfApplication(appURL) {
            AppLogger.shared.log("BrowserRouter: Refusing self-dispatch loop for \(resolution.finalURL.absoluteString)")
            return
        }

        let targetBundleID = Bundle(url: appURL)?.bundleIdentifier ?? resolution.browserBundleID
        if ChromeProfileReader.isChrome(bundleIdentifier: targetBundleID, appPath: appURL.path),
           let profileDir = resolution.profileDirectory?.trimmingCharacters(in: .whitespacesAndNewlines),
           !profileDir.isEmpty {
            openInChromeProfile(
                url: resolution.finalURL,
                chromeURL: appURL,
                bundleID: targetBundleID,
                profileDirectory: profileDir
            )
            return
        }

        let openConfig = NSWorkspace.OpenConfiguration()
        openConfig.activates = true
        NSWorkspace.shared.open([resolution.finalURL], withApplicationAt: appURL, configuration: openConfig) { _, error in
            if let error {
                AppLogger.shared.log("BrowserRouter: Failed opening \(resolution.finalURL.absoluteString): \(error.localizedDescription)")
            }
        }
    }

    private func openInChromeProfile(
        url: URL,
        chromeURL: URL,
        bundleID: String?,
        profileDirectory: String
    ) {
        let running = NSWorkspace.shared.runningApplications.first { app in
            if let bundleID, app.bundleIdentifier == bundleID {
                return true
            }
            return app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL
                == chromeURL.resolvingSymlinksInPath().standardizedFileURL
        }

        if let running {
            if running.isHidden {
                running.unhide()
            }
            if let execURL = Bundle(url: chromeURL)?.executableURL {
                let targetURLString = url.absoluteString
                DispatchQueue.global(qos: .userInitiated).async {
                    let process = Process()
                    process.executableURL = execURL
                    process.arguments = ["--profile-directory=\(profileDirectory)", targetURLString]
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = FileHandle.nullDevice
                    try? process.run()
                }
            }
            running.activate()
            return
        }

        let openConfig = NSWorkspace.OpenConfiguration()
        openConfig.activates = true
        openConfig.arguments = ["--profile-directory=\(profileDirectory)", url.absoluteString]
        NSWorkspace.shared.openApplication(at: chromeURL, configuration: openConfig) { _, error in
            if let error {
                AppLogger.shared.log("BrowserRouter: Failed launching Chrome [\(profileDirectory)]: \(error.localizedDescription)")
            }
        }
    }

    private func resolveApplicationURL(for resolution: URLRouteResolution) -> URL? {
        if let path = resolution.browserPath, !path.isEmpty,
           FileManager.default.fileExists(atPath: path) {
            let candidate = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            if !isSelfApplication(candidate) {
                return candidate
            }
        }

        if let bid = resolution.browserBundleID, !bid.isEmpty,
           let candidate = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            if !isSelfApplication(candidate) {
                return candidate
            }
        }

        if let name = resolution.browserName, !name.isEmpty {
            let meta = FinickyImporter.knownAppMetadata(for: name)
            if let path = meta.path, FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path).resolvingSymlinksInPath()
            }
            if let bid = meta.bundleID,
               let candidate = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid),
               !isSelfApplication(candidate) {
                return candidate
            }
        }

        let scheme = resolution.finalURL.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https" {
            for fallbackBid in ["com.google.Chrome", "com.apple.Safari"] {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: fallbackBid),
                   !isSelfApplication(url) {
                    return url
                }
            }
        }

        return nil
    }

    private func isSelfApplication(_ url: URL) -> Bool {
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        if resolved == Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL {
            return true
        }
        if let selfBid = Bundle.main.bundleIdentifier,
           let targetBid = Bundle(url: resolved)?.bundleIdentifier {
            return selfBid.caseInsensitiveCompare(targetBid) == .orderedSame
        }
        return false
    }
}
