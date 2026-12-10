import AppKit
import Foundation

struct IndexedApp: Identifiable, Sendable {
    let id: String
    let name: String
    let bundleIdentifier: String?
    let path: String
}

@MainActor
final class AppIndex: ObservableObject {
    @Published private(set) var apps: [IndexedApp] = []

    func refresh() {
        Task.detached(priority: .userInitiated) {
            let scanned = Self.scanApplications()
            await MainActor.run { [weak self] in
                self?.apps = scanned
                AppLogger.shared.log("AppIndex: Indexed \(scanned.count) applications")
            }
        }
    }

    private nonisolated static func scanApplications() -> [IndexedApp] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let searchRoots = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            "/System/Volumes/Preboot/Cryptexes/App/System/Applications",
            "\(home)/Applications"
        ]

        var byCanonicalPath: [String: IndexedApp] = [:]

        func visitDirectory(_ dirPath: String, depth: Int) {
            guard depth <= 2,
                  let entries = try? fm.contentsOfDirectory(atPath: dirPath) else {
                return
            }
            for entry in entries {
                if entry.hasPrefix(".") { continue }
                let fullPath = (dirPath as NSString).appendingPathComponent(entry)
                if entry.hasSuffix(".app") {
                    let canonical = URL(fileURLWithPath: fullPath).resolvingSymlinksInPath().standardizedFileURL.path
                    if byCanonicalPath[canonical] == nil {
                        let bundle = Bundle(path: canonical)
                        let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                            ?? (entry as NSString).deletingPathExtension
                        byCanonicalPath[canonical] = IndexedApp(
                            id: canonical,
                            name: displayName,
                            bundleIdentifier: bundle?.bundleIdentifier,
                            path: fullPath
                        )
                    }
                } else {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: fullPath, isDirectory: &isDir), isDir.boolValue {
                        visitDirectory(fullPath, depth: depth + 1)
                    }
                }
            }
        }

        for root in searchRoots {
            visitDirectory(root, depth: 0)
        }

        return byCanonicalPath.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}
