import AppKit
import ApplicationServices
import Foundation
import OmniBarCore

struct RoutedURLEvent: Identifiable {
    let id: UUID
    let timestamp: Date
    let originalURL: String
    let finalURL: String
    var targetSummary: String

    init(
        id: UUID = UUID(),
        timestamp: Date,
        originalURL: String,
        finalURL: String,
        targetSummary: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.originalURL = originalURL
        self.finalURL = finalURL
        self.targetSummary = targetSummary
    }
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

        let eventID = UUID()
        recentEvents.insert(
            RoutedURLEvent(
                id: eventID,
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
        let rawProfile = resolution.profileDirectory?.trimmingCharacters(in: .whitespacesAndNewlines)
        let profileDir = (rawProfile?.isEmpty == false) ? rawProfile : nil
        let isChrome = ChromeProfileReader.isChrome(bundleIdentifier: targetBundleID, appPath: appURL.path)
        let scheme = resolution.finalURL.scheme?.lowercased() ?? ""

        if config.reuseExistingChromeTab,
           isChrome,
           (scheme == "http" || scheme == "https"),
           let runningChrome = findRunningApplication(bundleID: targetBundleID, appURL: appURL) {
            openOrReuseInChrome(
                url: resolution.finalURL,
                chromeURL: appURL,
                running: runningChrome,
                bundleID: targetBundleID,
                profileDirectory: profileDir,
                eventID: eventID
            )
            return
        }

        if isChrome, let profileDir {
            openInChromeProfile(
                url: resolution.finalURL,
                chromeURL: appURL,
                bundleID: targetBundleID,
                profileDirectory: profileDir
            )
            return
        }

        openStandard(url: resolution.finalURL, appURL: appURL)
    }

    private struct ChromeAXWindowSnapshot: Sendable {
        let bounds: CGRect
        let title: String
    }

    private struct ChromeOpenTabEntry {
        let windowID: String
        let bounds: CGRect
        let windowTitle: String
        let tabIndex: Int
        let tabURL: String
    }

    private func openStandard(url: URL, appURL: URL) {
        let openConfig = NSWorkspace.OpenConfiguration()
        openConfig.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: openConfig) { _, error in
            if let error {
                AppLogger.shared.log("BrowserRouter: Failed opening \(url.absoluteString): \(error.localizedDescription)")
            }
        }
    }

    private func findRunningApplication(bundleID: String?, appURL: URL) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { app in
            if let bundleID, app.bundleIdentifier == bundleID {
                return true
            }
            return app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL
                == appURL.resolvingSymlinksInPath().standardizedFileURL
        }
    }

    private func openOrReuseInChrome(
        url: URL,
        chromeURL: URL,
        running: NSRunningApplication,
        bundleID: String?,
        profileDirectory: String?,
        eventID: UUID
    ) {
        let chromePID = running.processIdentifier
        let axSnapshots = snapshotChromeAXWindows(pid: chromePID)
        let profileCandidates: [String]
        if let profileDirectory {
            profileCandidates = ChromeProfileReader.loadProfiles()
                .first { $0.directory == profileDirectory }?
                .menuCandidates ?? []
        } else {
            profileCandidates = []
        }

        let appTarget = appleScriptApplicationTarget(bundleID: bundleID, appURL: chromeURL)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let matchedTab = Self.findMatchingChromeTab(
                appTarget: appTarget,
                targetURL: url,
                profileDirectory: profileDirectory,
                profileCandidates: profileCandidates,
                axSnapshots: axSnapshots
            )

            if let match = matchedTab,
               let focusTarget = Self.activateChromeTabViaAppleScript(
                   appTarget: appTarget,
                   windowID: match.windowID,
                   tabIndex: match.tabIndex
               ) {
                Thread.sleep(forTimeInterval: 0.03)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.focusChromeAXWindow(
                        running: running,
                        bounds: focusTarget.bounds,
                        tabTitle: focusTarget.tabTitle,
                        profileCandidates: profileCandidates
                    )
                    if let idx = self.recentEvents.firstIndex(where: { $0.id == eventID }) {
                        self.recentEvents[idx].targetSummary += " [Reused Tab]"
                    }
                    AppLogger.shared.log(
                        "BrowserRouter: Reused existing Chrome tab (window=\(match.windowID), tab=\(match.tabIndex)) for \(url.absoluteString)"
                    )
                }
                return
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                if let profileDirectory {
                    self.openInChromeProfile(
                        url: url,
                        chromeURL: chromeURL,
                        bundleID: bundleID,
                        profileDirectory: profileDirectory
                    )
                } else {
                    self.openStandard(url: url, appURL: chromeURL)
                }
            }
        }
    }

    private func openInChromeProfile(
        url: URL,
        chromeURL: URL,
        bundleID: String?,
        profileDirectory: String
    ) {
        let running = findRunningApplication(bundleID: bundleID, appURL: chromeURL)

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

    private func appleScriptApplicationTarget(bundleID: String?, appURL: URL) -> String {
        if let bundleID, !bundleID.isEmpty {
            return "application id \"\(Self.escapeAppleScriptString(bundleID))\""
        }
        return "application \"\(Self.escapeAppleScriptString(appURL.path))\""
    }

    nonisolated private static func escapeAppleScriptString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private func snapshotChromeAXWindows(pid: pid_t) -> [ChromeAXWindowSnapshot] {
        guard AXIsProcessTrusted() else { return [] }
        let appElement = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement]
        else {
            return []
        }

        return windows.compactMap { win in
            guard let bounds = Self.readAXWindowBounds(win) else { return nil }
            let title = Self.readAXStringAttribute(win, attribute: kAXTitleAttribute as CFString) ?? ""
            return ChromeAXWindowSnapshot(bounds: bounds, title: title)
        }
    }

    private func focusChromeAXWindow(
        running: NSRunningApplication,
        bounds: CGRect?,
        tabTitle: String,
        profileCandidates: [String]
    ) {
        if running.isHidden {
            running.unhide()
        }
        running.activate()

        guard AXIsProcessTrusted() else { return }
        let appElement = AXUIElementCreateApplication(running.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement],
              !windows.isEmpty
        else {
            return
        }

        let cleanedTabTitle = Self.stripFormatScalars(tabTitle)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        let matchesTitle: (String) -> Bool = { axTitle in
            let cleanedAX = Self.stripFormatScalars(axTitle)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !profileCandidates.isEmpty,
               !URLRouterEngine.windowTitleMatchesProfile(cleanedAX, candidates: profileCandidates) {
                return false
            }
            if !cleanedTabTitle.isEmpty {
                return cleanedAX.hasPrefix(cleanedTabTitle) || cleanedAX.contains(cleanedTabTitle)
            }
            return true
        }

        var targetWindow: AXUIElement?
        if let bounds {
            targetWindow = windows.first { win in
                guard let axBounds = Self.readAXWindowBounds(win),
                      Self.boundsApproxEqual(axBounds, bounds)
                else {
                    return false
                }
                let axTitle = Self.readAXStringAttribute(win, attribute: kAXTitleAttribute as CFString) ?? ""
                return matchesTitle(axTitle)
            }
        }

        if targetWindow == nil, let bounds, !profileCandidates.isEmpty {
            let boundsAndProfileMatches = windows.filter { win in
                guard let axBounds = Self.readAXWindowBounds(win),
                      Self.boundsApproxEqual(axBounds, bounds)
                else {
                    return false
                }
                let axTitle = Self.readAXStringAttribute(win, attribute: kAXTitleAttribute as CFString) ?? ""
                return URLRouterEngine.windowTitleMatchesProfile(axTitle, candidates: profileCandidates)
            }
            if boundsAndProfileMatches.count == 1 {
                targetWindow = boundsAndProfileMatches[0]
            }
        }

        if targetWindow == nil {
            targetWindow = windows.first { win in
                let axTitle = Self.readAXStringAttribute(win, attribute: kAXTitleAttribute as CFString) ?? ""
                return matchesTitle(axTitle)
            }
        }

        if targetWindow == nil, let bounds {
            targetWindow = windows.first { win in
                guard let axBounds = Self.readAXWindowBounds(win) else { return false }
                return Self.boundsApproxEqual(axBounds, bounds)
            }
        }

        guard let targetWindow else { return }

        var minimizedValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, &minimizedValue) == .success,
           let isMinimized = minimizedValue as? Bool,
           isMinimized {
            AXUIElementSetAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(targetWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString)
    }

    nonisolated private static func findMatchingChromeTab(
        appTarget: String,
        targetURL: URL,
        profileDirectory: String?,
        profileCandidates: [String],
        axSnapshots: [ChromeAXWindowSnapshot]
    ) -> ChromeOpenTabEntry? {
        if profileDirectory != nil && (profileCandidates.isEmpty || axSnapshots.isEmpty) {
            return nil
        }

        let script = [
            "on sanitizeField(s)",
            "    set savedDelims to AppleScript's text item delimiters",
            "    repeat with badChar in {character id 9, linefeed, return}",
            "        set AppleScript's text item delimiters to badChar",
            "        set parts to text items of s",
            "        set AppleScript's text item delimiters to \" \"",
            "        set s to parts as text",
            "    end repeat",
            "    set AppleScript's text item delimiters to savedDelims",
            "    return s",
            "end sanitizeField",
            "set fieldSep to character id 9",
            "tell \(appTarget)",
            "    set outLines to {}",
            "    repeat with w in windows",
            "        try",
            "            set wid to ((id of w) as text)",
            "            set b to bounds of w",
            "            set bStr to ((item 1 of b) as text) & \",\" & ((item 2 of b) as text) & \",\" & ((item 3 of b) as text) & \",\" & ((item 4 of b) as text)",
            "            set wName to \"\"",
            "            try",
            "                set wName to my sanitizeField((title of active tab of w) as text)",
            "            end try",
            "            set idx to 1",
            "            repeat with t in tabs of w",
            "                try",
            "                    set tURL to URL of t",
            "                    if tURL is not missing value then",
            "                        set end of outLines to (wid & fieldSep & bStr & fieldSep & (idx as text) & fieldSep & wName & fieldSep & tURL)",
            "                    end if",
            "                end try",
            "                set idx to idx + 1",
            "            end repeat",
            "        end try",
            "    end repeat",
            "    set AppleScript's text item delimiters to linefeed",
            "    return outLines as text",
            "end tell"
        ].joined(separator: "\n")

        guard let raw = runAppleScript(script), !raw.isEmpty else {
            return nil
        }

        var entries: [ChromeOpenTabEntry] = []
        for line in raw.components(separatedBy: .newlines) {
            let parts = line.components(separatedBy: "\t")
            guard parts.count >= 5,
                  let bounds = parseChromeBounds(parts[1]),
                  let tabIndex = Int(parts[2])
            else {
                continue
            }
            let winID = parts[0]
            let winTitle = parts[3]
            let tabURL = parts[4...].joined(separator: "\t")
            entries.append(
                ChromeOpenTabEntry(
                    windowID: winID,
                    bounds: bounds,
                    windowTitle: winTitle,
                    tabIndex: tabIndex,
                    tabURL: tabURL
                )
            )
        }

        for entry in entries {
            guard URLRouterEngine.urlsMatchForTabReuse(targetURL, openTabURL: entry.tabURL) else {
                continue
            }

            if profileDirectory != nil {
                let boundsMatches = axSnapshots.filter { boundsApproxEqual($0.bounds, entry.bounds) }
                let matchesWindowProfile: Bool
                if boundsMatches.count == 1 {
                    matchesWindowProfile = URLRouterEngine.windowTitleMatchesProfile(
                        boundsMatches[0].title,
                        candidates: profileCandidates
                    )
                } else {
                    let cleanedWinName = stripFormatScalars(entry.windowTitle)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .lowercased()
                    matchesWindowProfile = boundsMatches.contains { snap in
                        guard URLRouterEngine.windowTitleMatchesProfile(snap.title, candidates: profileCandidates) else {
                            return false
                        }
                        if cleanedWinName.isEmpty {
                            return true
                        }
                        let cleanedAX = stripFormatScalars(snap.title)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .lowercased()
                        return cleanedAX.hasPrefix(cleanedWinName) || cleanedAX.contains(cleanedWinName)
                    }
                }
                guard matchesWindowProfile else {
                    continue
                }
            }

            return entry
        }

        return nil
    }

    nonisolated private static func activateChromeTabViaAppleScript(
        appTarget: String,
        windowID: String,
        tabIndex: Int
    ) -> (bounds: CGRect?, tabTitle: String)? {
        let escapedWID = escapeAppleScriptString(windowID)
        let script = [
            "set fieldSep to character id 9",
            "tell \(appTarget)",
            "    repeat with w in windows",
            "        try",
            "            if ((id of w) as text) is \"\(escapedWID)\" then",
            "                try",
            "                    if miniaturized of w is true then",
            "                        set miniaturized of w to false",
            "                    end if",
            "                end try",
            "                set active tab index of w to \(tabIndex)",
            "                set b to bounds of w",
            "                set bStr to ((item 1 of b) as text) & \",\" & ((item 2 of b) as text) & \",\" & ((item 3 of b) as text) & \",\" & ((item 4 of b) as text)",
            "                set tTitle to \"\"",
            "                try",
            "                    set tTitle to (title of active tab of w) as text",
            "                end try",
            "                return bStr & fieldSep & tTitle",
            "            end if",
            "        end try",
            "    end repeat",
            "end tell",
            "return \"\""
        ].joined(separator: "\n")

        guard let raw = runAppleScript(script) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }
        let parts = trimmed.components(separatedBy: "\t")
        let bounds = parts.first.flatMap { parseChromeBounds($0) }
        let tabTitle = parts.count >= 2 ? parts[1...].joined(separator: "\t") : ""
        return (bounds: bounds, tabTitle: tabTitle)
    }

    nonisolated private static func runAppleScript(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            Task { @MainActor in
                AppLogger.shared.log("BrowserRouter: Failed to launch osascript: \(error.localizedDescription)")
            }
            return nil
        }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let status = process.terminationStatus
        guard status == 0 else {
            let errText = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            Task { @MainActor in
                AppLogger.shared.log("BrowserRouter: AppleScript failed (exit \(status)): \(errText)")
            }
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    nonisolated private static func parseChromeBounds(_ raw: String) -> CGRect? {
        let nums = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard nums.count == 4 else { return nil }
        let left = nums[0]
        let top = nums[1]
        let right = nums[2]
        let bottom = nums[3]
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    private static func readAXWindowBounds(_ window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID()
        else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    private static func readAXStringAttribute(_ element: AXUIElement, attribute: CFString) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &ref) == .success else {
            return nil
        }
        return ref as? String
    }

    nonisolated private static func boundsApproxEqual(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 6) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= tolerance
            && abs(lhs.origin.y - rhs.origin.y) <= tolerance
            && abs(lhs.size.width - rhs.size.width) <= tolerance
            && abs(lhs.size.height - rhs.size.height) <= tolerance
    }

    nonisolated private static func stripFormatScalars(_ value: String) -> String {
        String(value.unicodeScalars.filter { $0.properties.generalCategory != .format })
    }
}
