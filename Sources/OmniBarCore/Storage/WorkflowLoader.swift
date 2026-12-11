import Foundation

public struct WorkflowLoader: Sendable {
    public let workflowsDirectory: URL

    public init(workflowsDirectory: URL? = nil) {
        if let workflowsDirectory {
            self.workflowsDirectory = workflowsDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.workflowsDirectory = appSupport
                .appendingPathComponent("OmniBar", isDirectory: true)
                .appendingPathComponent("workflows", isDirectory: true)
        }
    }

    public func ensureDirectoryExists() throws {
        try FileManager.default.createDirectory(at: workflowsDirectory, withIntermediateDirectories: true)
    }

    public func loadWorkflows() -> [LoadedWorkflow] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: workflowsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var loaded: [LoadedWorkflow] = []
        for dirURL in entries {
            let isDir = (try? dirURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { continue }
            let manifestURL = dirURL.appendingPathComponent("workflow.json")
            guard fm.fileExists(atPath: manifestURL.path),
                  let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(WorkflowManifest.self, from: data) else {
                continue
            }
            loaded.append(LoadedWorkflow(directoryURL: dirURL, manifest: manifest))
        }

        return loaded.sorted {
            $0.manifest.name.localizedCaseInsensitiveCompare($1.manifest.name) == .orderedAscending
        }
    }

    public func saveManifest(_ manifest: WorkflowManifest, in directoryURL: URL) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        let manifestURL = directoryURL.appendingPathComponent("workflow.json")
        try data.write(to: manifestURL, options: .atomic)
    }
}
