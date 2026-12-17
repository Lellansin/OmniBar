import XCTest
@testable import OmniBarCore

final class WorkflowTests: XCTestCase {
    func testWorkflowLoaderRoundTrip() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkflowTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let loader = WorkflowLoader(workflowsDirectory: tempDir)
        try loader.ensureDirectoryExists()

        let manifest = WorkflowManifest(
            id: "feishu-docs",
            name: "Feishu Docs",
            version: "1.0.0",
            description: "Search and manage Feishu docs",
            icon: "doc.text.magnifyingglass",
            enabled: true,
            env: ["FEISHU_BASE": "feishu.cn"],
            triggers: [
                WorkflowTrigger(keyword: "dc", title: "Search Docs", subtitle: "Recent or search", script: "node ./feishu-docs.mjs search"),
                WorkflowTrigger(keyword: "dcf", title: "Starred Docs", script: "node ./feishu-docs.mjs starred")
            ]
        )

        let pluginDir = tempDir.appendingPathComponent("feishu-docs", isDirectory: true)
        try loader.saveManifest(manifest, in: pluginDir)

        let loaded = loader.loadWorkflows()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].manifest, manifest)
        XCTAssertFalse(loaded[0].manifest.triggers[0].requireSpace)
        XCTAssertFalse(loaded[0].manifest.triggers[0].preserveOrder)
        XCTAssertNil(loaded[0].manifest.triggers[0].debounceMs)

        let triggerJSON = """
        {
          "keyword": "c",
          "title": "Tabs",
          "script": "python3 ./chrome.py tabs",
          "requireSpace": true,
          "debounceMs": 40,
          "preserveOrder": true
        }
        """
        let decodedTrigger = try JSONDecoder().decode(WorkflowTrigger.self, from: XCTUnwrap(triggerJSON.data(using: .utf8)))
        XCTAssertTrue(decodedTrigger.requireSpace)
        XCTAssertEqual(decodedTrigger.debounceMs, 40)
        XCTAssertTrue(decodedTrigger.preserveOrder)
    }

    func testScriptFilterParserModsCmdAndRunAction() {
        let json = """
        {
          "items": [
            {
              "title": "Architecture Spec",
              "subtitle": "Alice • 2026-12-11",
              "arg": "https://example.com/wiki/abc",
              "url": "https://example.com/wiki/abc",
              "icon": "doc.richtext",
              "mods": {
                "cmd": {
                  "arg": "https://example.com/wiki/abc",
                  "subtitle": "Copy link",
                  "action": "copy"
                }
              }
            },
            {
              "title": "Login",
              "subtitle": "Authenticate in Chrome",
              "action": "run",
              "dismissImmediately": true,
              "runCommand": "node ./feishu-docs.mjs login",
              "icon": "person.crop.circle.badge.checkmark"
            }
          ]
        }
        """

        let items = ScriptFilterParser.parse(output: json)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].icon, "doc.richtext")
        XCTAssertEqual(items[0].cmdArg, "https://example.com/wiki/abc")
        XCTAssertEqual(items[0].cmdSubtitle, "Copy link")
        XCTAssertEqual(items[0].cmdAction, "copy")
        XCTAssertEqual(items[1].action, "run")
        XCTAssertEqual(items[1].runCommand, "node ./feishu-docs.mjs login")
        XCTAssertFalse(items[0].dismissImmediately)
        XCTAssertTrue(items[1].dismissImmediately)
    }
}
