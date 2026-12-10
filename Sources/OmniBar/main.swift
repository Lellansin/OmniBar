import AppKit
import Foundation
import OmniBarCore

private func runImportDryRun() -> Int32 {
    var hadAnySuccess = false
    print("=== OmniBar Import Dry Run ===")

    do {
        let manico = try ManicoImporter().importConfiguration()
        hadAnySuccess = true
        print("[Manico] Profile: \(manico.profileName ?? "(unnamed)") (\(manico.profileId ?? "no-id"))")
        print("[Manico] Shortcuts: \(manico.boundCount) bound, \(manico.unboundCount) unbound (\(manico.shortcuts.count) total)")
        for item in manico.shortcuts {
            let keyLabel = item.isBound ? item.formattedShortcut : "(unbound)"
            print("  #\(item.sortOrder) \(item.name) -> \(keyLabel) | bundle=\(item.bundleIdentifier ?? "nil") | path=\(item.appPath)")
        }
    } catch {
        print("[Manico] Error: \(error.localizedDescription)")
    }

    do {
        let vanilla = try VanillaImporter().importConfiguration()
        hadAnySuccess = true
        print("[Vanilla] togglePreferredPosition=\(String(describing: vanilla.togglePreferredPosition))")
        print("[Vanilla] separatorPreferredPosition=\(String(describing: vanilla.separatorPreferredPosition))")
        print("[Vanilla] visibleCC=\(String(describing: vanilla.visibleCC))")
    } catch {
        print("[Vanilla] Error: \(error.localizedDescription)")
    }

    do {
        let spectacle = try SpectacleImporter().importConfiguration()
        hadAnySuccess = true
        print("[Spectacle] Shortcuts: \(spectacle.boundCount) bound, \(spectacle.unboundCount) unbound (\(spectacle.shortcuts.count) total)")
        for item in spectacle.shortcuts {
            let keyLabel = item.isBound ? item.formattedShortcut : "(unbound)"
            print("  \(item.action.rawValue) (\(item.action.displayName)) -> \(keyLabel)")
        }
    } catch {
        print("[Spectacle] Error: \(error.localizedDescription)")
    }

    return hadAnySuccess ? 0 : 1
}

if CommandLine.arguments.contains("--import-dry-run") {
    exit(runImportDryRun())
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
