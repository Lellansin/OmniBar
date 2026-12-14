import XCTest
@testable import OmniBarCore

final class LauncherTests: XCTestCase {
    func testParseQuery() {
        let a = LauncherMatcher.parseQuery("  g   swift macos  ")
        XCTAssertEqual(a.keyword, "g")
        XCTAssertEqual(a.argument, "swift macos")

        let b = LauncherMatcher.parseQuery("ip")
        XCTAssertEqual(b.keyword, "ip")
        XCTAssertEqual(b.argument, "")
    }

    func testFuzzyScoreRanking() {
        let exact = LauncherMatcher.fuzzyScore(query: "safari", target: "Safari")
        let prefix = LauncherMatcher.fuzzyScore(query: "saf", target: "Safari")
        let acronym = LauncherMatcher.fuzzyScore(query: "vsc", target: "Visual Studio Code")
        let subseq = LauncherMatcher.fuzzyScore(query: "itrm", target: "iTerm")
        let miss = LauncherMatcher.fuzzyScore(query: "xyz", target: "Safari")

        XCTAssertNotNil(exact)
        XCTAssertNotNil(prefix)
        XCTAssertNotNil(acronym)
        XCTAssertNotNil(subseq)
        XCTAssertNil(miss)
        XCTAssertGreaterThan(exact!, prefix!)
        XCTAssertGreaterThan(prefix!, acronym!)
    }

    func testSubstituteQuery() {
        let url = LauncherMatcher.substituteQuery(
            template: "https://www.google.com/search?q={query}",
            query: "hello world&more",
            urlEncode: true
        )
        XCTAssertEqual(url, "https://www.google.com/search?q=hello%20world%26more")

        let shell = LauncherMatcher.substituteQuery(
            template: "echo {query}",
            query: "abc",
            urlEncode: false
        )
        XCTAssertEqual(shell, "echo abc")
    }

    func testEvaluateMath() {
        XCTAssertEqual(LauncherMatcher.evaluateMath("2 + 3 * 4"), "14")
        XCTAssertEqual(LauncherMatcher.evaluateMath("(10 + 5) / 2"), "7.5")
        XCTAssertEqual(LauncherMatcher.evaluateMath("= 100 - 37"), "63")
        XCTAssertNil(LauncherMatcher.evaluateMath("12345"))
        XCTAssertNil(LauncherMatcher.evaluateMath("1 / 0"))
        XCTAssertNil(LauncherMatcher.evaluateMath("((1+2"))
        XCTAssertNil(LauncherMatcher.evaluateMath("safari"))
    }

    func testLegacyConfigDecodesDefaultLauncher() throws {
        let legacyJSON = """
        {
          "version": 1,
          "shortcuts": []
        }
        """
        let decoded = try JSONDecoder().decode(OmniBarConfig.self, from: XCTUnwrap(legacyJSON.data(using: .utf8)))
        XCTAssertTrue(decoded.launcher.enabled)
        XCTAssertEqual(decoded.launcher.toggleKeyCode, 49)
        XCTAssertEqual(decoded.launcher.toggleModifierFlags, KeyCodeMap.nsCommandMask)
        XCTAssertEqual(decoded.launcher.formattedShortcut, "⌘Space")
        XCTAssertEqual(decoded.launcher.customCommands.count, 5)
    }

    func testScriptFilterParserJSONArray() {
        let json = """
        [
          { "name": "trade-operator", "kind": "service", "domain": "commerce" },
          { "name": "billing-api", "kind": "worker", "domain": "payments", "owner": "core" }
        ]
        """
        let items = ScriptFilterParser.parse(output: json)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].title, "trade-operator")
        XCTAssertEqual(items[0].value, "trade-operator")
        XCTAssertEqual(items[0].subtitle, "service • commerce")
        XCTAssertEqual(items[1].subtitle, "worker • payments • core")
    }

    func testScriptFilterParserAlfredItemsAndPlainLines() {
        let alfredJSON = """
        {
          "items": [
            { "title": "My App", "subtitle": "Production", "arg": "my-app", "url": "https://example.com/my-app" }
          ]
        }
        """
        let items = ScriptFilterParser.parse(output: alfredJSON)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].value, "my-app")
        XCTAssertEqual(items[0].url, "https://example.com/my-app")

        let lines = ScriptFilterParser.parse(output: "alpha\nbeta\n")
        XCTAssertEqual(lines.map(\.value), ["alpha", "beta"])
    }

    func testResolveActionURL() {
        let resolved = ScriptFilterParser.resolveActionURL(
            template: "https://example.com/app/{item}/",
            value: "trade-operator"
        )
        XCTAssertEqual(resolved, "https://example.com/app/trade-operator/")
    }

    func testLegacyCustomCommandDecodesWithoutActionURLTemplate() throws {
        let json = """
        {
          "title": "Google Search",
          "keyword": "g",
          "kind": "url",
          "payload": "https://www.google.com/search?q={query}"
        }
        """
        let cmd = try JSONDecoder().decode(CustomCommand.self, from: XCTUnwrap(json.data(using: .utf8)))
        XCTAssertNil(cmd.actionURLTemplate)
        XCTAssertEqual(cmd.iconName, "globe")
    }

    func testScriptFilterRankExactMatchFirst() {
        let names = ["drone-server", "drone-ui", "one-gateway", "service-one", "one"]
        let items = names.enumerated().map { idx, name in
            ScriptFilterItem(id: "\(idx)", title: name, subtitle: "", value: name)
        }
        let ranked = ScriptFilterParser.rank(items, query: "one")
        XCTAssertEqual(ranked.map(\.value), ["one", "one-gateway", "service-one", "drone-server", "drone-ui"])
    }

    func testLauncherUsageBoostsRepeatedQuerySelectionAndPersists() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnibar-usage-tests-(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = LauncherUsageStore(baseDirectory: tempDir)
        var data = LauncherUsageData()
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // Transient IDs must be ignored
        data.recordSelection(itemID: "calc-42", query: "40+2", now: now)
        data.recordSelection(itemID: "fallback-google", query: "we", now: now)
        XCTAssertTrue(data.itemStats.isEmpty)

        // Selecting WeChat for "we" builds both per-query and global boost
        data.recordSelection(itemID: "app-/Applications/WeChat.app", query: "we", now: now)
        data.recordSelection(itemID: "app-/Applications/WeChat.app", query: "WE", now: now.addingTimeInterval(30))

        let wechatBoostForWe = data.boost(for: "app-/Applications/WeChat.app", query: "we", now: now.addingTimeInterval(60))
        let otherBoostForWe = data.boost(for: "app-/Applications/WebStorm.app", query: "we", now: now.addingTimeInterval(60))
        XCTAssertGreaterThan(wechatBoostForWe, 400)
        XCTAssertEqual(otherBoostForWe, 0)

        // Global frecency boost also carries across different queries
        let wechatBoostForWc = data.boost(for: "app-/Applications/WeChat.app", query: "wc", now: now.addingTimeInterval(60))
        XCTAssertGreaterThan(wechatBoostForWc, 0)
        XCTAssertGreaterThan(wechatBoostForWe, wechatBoostForWc)

        try store.save(data)
        let loaded = store.load()
        XCTAssertEqual(loaded, data)
    }
}
