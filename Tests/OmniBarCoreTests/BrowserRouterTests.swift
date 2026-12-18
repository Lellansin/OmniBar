import Foundation
import XCTest
@testable import OmniBarCore

final class BrowserRouterTests: XCTestCase {
    func testLegacyConfigDecodesDefaultBrowserRouter() throws {
        let json = """
        {
          "version": 1,
          "shortcuts": []
        }
        """
        let config = try JSONDecoder().decode(OmniBarConfig.self, from: XCTUnwrap(json.data(using: .utf8)))
        XCTAssertTrue(config.browserRouter.enabled)
        XCTAssertEqual(config.browserRouter.defaultBrowserName, "Google Chrome")
        XCTAssertTrue(config.browserRouter.rewrites.isEmpty)
        XCTAssertTrue(config.browserRouter.rules.isEmpty)
    }

    func testMatchHostExactWildcardAndRegex() {
        XCTAssertTrue(URLRouterEngine.matchHost("Sub.Example.COM", pattern: "*.example.com"))
        XCTAssertTrue(URLRouterEngine.matchHost("example.com", pattern: "*.example.com"))
        XCTAssertFalse(URLRouterEngine.matchHost("badexample.com", pattern: "*.example.com"))

        XCTAssertTrue(URLRouterEngine.matchHost("app.work.example.org", pattern: "/(^|\\.)work\\.example\\./"))
        XCTAssertTrue(URLRouterEngine.matchHost("work.example.org", pattern: "/(^|\\.)work\\.example\\./"))
        XCTAssertFalse(URLRouterEngine.matchHost("mywork.example.org", pattern: "/(^|\\.)work\\.example\\./"))

        XCTAssertTrue(URLRouterEngine.matchHost("api.example.net", pattern: "api.example.net"))
        XCTAssertFalse(URLRouterEngine.matchHost("web.example.net", pattern: "api.example.net"))
    }

    func testResolveAppliesRewritesThenMatchesSchemeOrHostThenFallback() throws {
        let rewrite = URLRewriteRule(
            name: "App Deep Link",
            hostPatterns: ["applink.example.com", "links.example.org"],
            pathPrefix: "/client/",
            replaceScheme: "demoapp",
            replaceHost: "applink.example.org"
        )
        let schemeRule = BrowserRouteRule(
            name: "DemoApp Scheme",
            schemes: ["demoapp"],
            browserName: "DemoApp",
            browserPath: "/Applications/DemoApp.app"
        )
        let workRule = BrowserRouteRule(
            name: "Work Chrome",
            hostPatterns: ["/(^|\\.)work\\.example\\./", "*.corp.example.net"],
            browserName: "Google Chrome",
            browserBundleID: "com.google.Chrome",
            browserPath: "/Applications/Google Chrome.app",
            profileDirectory: "Profile 2"
        )
        let routerConfig = BrowserRouterConfig(
            enabled: true,
            defaultBrowserName: "Google Chrome",
            defaultBrowserBundleID: "com.google.Chrome",
            defaultBrowserPath: "/Applications/Google Chrome.app",
            defaultProfileDirectory: "Default",
            rewrites: [rewrite],
            rules: [schemeRule, workRule]
        )

        // 1. Rewrite + scheme handler preserves path & query
        let deepURL = try XCTUnwrap(URL(string: "https://applink.example.com/client/doc?id=42#top"))
        let res1 = URLRouterEngine.resolve(deepURL, config: routerConfig)
        XCTAssertEqual(res1.finalURL.absoluteString, "demoapp://applink.example.org/client/doc?id=42#top")
        XCTAssertEqual(res1.browserName, "DemoApp")
        XCTAssertEqual(res1.matchedRuleName, "DemoApp Scheme")

        // 2. Host regex matches work Chrome profile
        let workURL = try XCTUnwrap(URL(string: "https://portal.work.example.org/dashboard"))
        let res2 = URLRouterEngine.resolve(workURL, config: routerConfig)
        XCTAssertEqual(res2.browserName, "Google Chrome")
        XCTAssertEqual(res2.profileDirectory, "Profile 2")

        // 3. Unmatched https URL falls back to default browser & profile
        let normalURL = try XCTUnwrap(URL(string: "https://news.ycombinator.com/"))
        let res3 = URLRouterEngine.resolve(normalURL, config: routerConfig)
        XCTAssertNil(res3.matchedRuleName)
        XCTAssertEqual(res3.browserName, "Google Chrome")
        XCTAssertEqual(res3.profileDirectory, "Default")
    }

    func testFinickyImporterParsesJSRewritesAndHandlers() {
        let finickyJS = #"""
        export default {
          defaultBrowser: "Google Chrome",
          rewrite: [
            {
              match: (url) =>
                ["applink.example.com", "applink.example.net"].includes(
                  url.hostname
                ) && url.pathname.startsWith("/client/"),
              url: (url) =>
                `demoapp://applink.example.org${url.pathname}${url.search}${url.hash}`,
            },
          ],
          handlers: [
            {
              match: (url) => url.protocol === "demoapp:",
              browser: "DemoApp",
            },
            {
              match: (url) =>
                [
                  /(^|\.)work\.example\./,
                  /(^|\.)cloud\.example\.org$/,
                ].some((re) => re.test(url.hostname)),
              browser: {
                name: "Google Chrome",
                profile: "Profile 2",
              },
            },
            {
              match: (url) =>
                [
                  /(^|\.)personal\.example\.com$/,
                ].some((re) => re.test(url.hostname)),
              browser: {
                name: "Google Chrome",
                profile: "Default",
              },
            },
          ],
        };
        """#

        let parsed = FinickyImporter.parse(content: finickyJS)
        XCTAssertEqual(parsed.defaultBrowserName, "Google Chrome")
        XCTAssertEqual(parsed.rewrites.count, 1)
        XCTAssertEqual(parsed.rewrites[0].hostPatterns, ["applink.example.com", "applink.example.net"])
        XCTAssertEqual(parsed.rewrites[0].pathPrefix, "/client/")
        XCTAssertEqual(parsed.rewrites[0].replaceScheme, "demoapp")
        XCTAssertEqual(parsed.rewrites[0].replaceHost, "applink.example.org")

        XCTAssertEqual(parsed.rules.count, 3)
        XCTAssertEqual(parsed.rules[0].schemes, ["demoapp"])
        XCTAssertEqual(parsed.rules[0].browserName, "DemoApp")

        XCTAssertEqual(parsed.rules[1].hostPatterns, ["/(^|\\.)work\\.example\\./", "/(^|\\.)cloud\\.example\\.org$/"])
        XCTAssertEqual(parsed.rules[1].browserName, "Google Chrome")
        XCTAssertEqual(parsed.rules[1].profileDirectory, "Profile 2")

        XCTAssertEqual(parsed.rules[2].hostPatterns, ["/(^|\\.)personal\\.example\\.com$/"])
        XCTAssertEqual(parsed.rules[2].profileDirectory, "Default")
    }

    func testBrowserRouterConfigDefaultsReuseExistingChromeTabWhenMissingInJSON() throws {
        let legacyJSON = #"""
        {
          "enabled": true,
          "defaultBrowserName": "Google Chrome",
          "defaultBrowserBundleID": "com.google.Chrome",
          "defaultBrowserPath": "/Applications/Google Chrome.app",
          "defaultProfileDirectory": "Default",
          "rewrites": [],
          "rules": []
        }
        """#
        let data = try XCTUnwrap(legacyJSON.data(using: .utf8))
        let decoded = try JSONDecoder().decode(BrowserRouterConfig.self, from: data)
        XCTAssertTrue(decoded.reuseExistingChromeTab)
    }

    func testURLsMatchForTabReuse() throws {
        let base = try XCTUnwrap(URL(string: "https://Example.COM/docs/guide/"))
        XCTAssertTrue(URLRouterEngine.urlsMatchForTabReuse(base, openTabURL: "https://example.com/docs/guide"))
        XCTAssertTrue(URLRouterEngine.urlsMatchForTabReuse(base, openTabURL: "https://example.com:443/docs/guide/"))

        let withAnchor = try XCTUnwrap(URL(string: "https://example.com/docs/guide#section-2"))
        XCTAssertTrue(URLRouterEngine.urlsMatchForTabReuse(withAnchor, openTabURL: "https://example.com/docs/guide#section-1"))
        XCTAssertTrue(URLRouterEngine.urlsMatchForTabReuse(withAnchor, openTabURL: "https://example.com/docs/guide"))

        let withQuery = try XCTUnwrap(URL(string: "https://example.com/search?a=1&b=2"))
        XCTAssertTrue(URLRouterEngine.urlsMatchForTabReuse(withQuery, openTabURL: "https://example.com/search?b=2&a=1"))
        XCTAssertFalse(URLRouterEngine.urlsMatchForTabReuse(withQuery, openTabURL: "https://example.com/search?a=1&b=3"))

        let spaRouteA = try XCTUnwrap(URL(string: "https://example.com/#/settings"))
        XCTAssertTrue(URLRouterEngine.urlsMatchForTabReuse(spaRouteA, openTabURL: "https://example.com/#/settings"))
        XCTAssertFalse(URLRouterEngine.urlsMatchForTabReuse(spaRouteA, openTabURL: "https://example.com/#/profile"))
        XCTAssertFalse(URLRouterEngine.urlsMatchForTabReuse(spaRouteA, openTabURL: "https://example.com/"))

        let httpURL = try XCTUnwrap(URL(string: "http://example.com/docs/guide"))
        XCTAssertFalse(URLRouterEngine.urlsMatchForTabReuse(httpURL, openTabURL: "https://example.com/docs/guide"))
    }

    func testWindowTitleMatchesProfile() {
        XCTAssertTrue(
            URLRouterEngine.windowTitleMatchesProfile(
                "Quarterly Review\u{200B} - Google Chrome - Alex (Work)",
                candidates: ["Alex (Work)", "Work"]
            )
        )
        XCTAssertFalse(
            URLRouterEngine.windowTitleMatchesProfile(
                "Personal Inbox - Google Chrome - Personal",
                candidates: ["Alex (Work)"]
            )
        )
        XCTAssertFalse(
            URLRouterEngine.windowTitleMatchesProfile(
                "Untitled",
                candidates: ["Personal"]
            )
        )
    }
}
