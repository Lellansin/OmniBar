import AppKit
import Darwin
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

    private let watchQueue = DispatchQueue(label: "com.lellansin.omnibar.appindex.watch", qos: .utility)
    private var watchers: [DispatchSourceFileSystemObject] = []
    private var pendingRefreshWorkItem: DispatchWorkItem?

    init() {
        startWatchingDirectories()
    }

    deinit {
        pendingRefreshWorkItem?.cancel()
        for source in watchers {
            source.cancel()
        }
    }

    func refresh() {
        pendingRefreshWorkItem?.cancel()
        pendingRefreshWorkItem = nil
        Task.detached(priority: .userInitiated) {
            let scanned = Self.scanApplications()
            await MainActor.run { [weak self] in
                self?.apps = scanned
                AppLogger.shared.log("AppIndex: Indexed \(scanned.count) applications")
            }
        }
    }

    private func startWatchingDirectories() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidateDirs = [
            "/Applications",
            "/Applications/Utilities",
            "\(home)/Applications"
        ]

        var watchedCount = 0
        for dir in candidateDirs {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let fd = Darwin.open(dir, O_EVTONLY)
            guard fd >= 0 else { continue }

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .delete, .rename, .extend],
                queue: watchQueue
            )
            source.setEventHandler { [weak self] in
                Task { @MainActor [weak self] in
                    self?.scheduleDebouncedRefresh()
                }
            }
            source.setCancelHandler {
                Darwin.close(fd)
            }
            source.resume()
            watchers.append(source)
            watchedCount += 1
        }
        AppLogger.shared.log("AppIndex: Watching \(watchedCount) application directories")
    }

    private func scheduleDebouncedRefresh() {
        pendingRefreshWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refresh()
        }
        pendingRefreshWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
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
