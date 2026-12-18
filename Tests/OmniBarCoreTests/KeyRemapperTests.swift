import XCTest
@testable import OmniBarCore

final class KeyRemapperTests: XCTestCase {
    func testLegacyOmniBarConfigDecodesDefaultKeyRemapperDisabled() throws {
        let json = """
        {
          "version": 1,
          "appSwitcherEnabled": true,
          "shortcuts": []
        }
        """
        let data = try XCTUnwrap(json.data(using: .utf8))
        let config = try JSONDecoder().decode(OmniBarConfig.self, from: data)
        XCTAssertFalse(config.keyRemapper.enabled)
        XCTAssertTrue(config.keyRemapper.hidMappings.isEmpty)
        XCTAssertTrue(config.keyRemapper.complexRules.isEmpty)
        XCTAssertFalse(config.importedFromKarabiner)
    }

    func testKarabinerImporterParsesGlobalDeviceAndComplexRules() throws {
        let karabinerJSON = #"""
        {
          "profiles": [
            {
              "name": "Default profile",
              "selected": true,
              "simple_modifications": [
                {
                  "from": { "key_code": "caps_lock" },
                  "to": [{ "key_code": "left_control" }]
                }
              ],
              "devices": [
                {
                  "identifiers": { "is_keyboard": true, "vendor_id": 1133, "product_id": 50000 },
                  "simple_modifications": [
                    { "from": { "key_code": "f2" }, "to": [{ "key_code": "f2" }] },
                    { "from": { "key_code": "left_command" }, "to": [{ "key_code": "left_option" }] },
                    { "from": { "key_code": "left_option" }, "to": [{ "key_code": "left_command" }] }
                  ]
                },
                {
                  "identifiers": { "vendor_id": 1133, "product_id": 50000 },
                  "simple_modifications": [
                    { "from": { "key_code": "left_command" }, "to": [{ "key_code": "left_option" }] }
                  ]
                }
              ],
              "complex_modifications": {
                "rules": [
                  {
                    "description": "Editor Emacs Keys",
                    "enabled": true,
                    "manipulators": [
                      {
                        "type": "basic",
                        "conditions": [
                          { "type": "frontmost_application_if", "bundle_identifiers": ["^com\\.example\\.editor$"] }
                        ],
                        "from": {
                          "key_code": "b",
                          "modifiers": { "mandatory": ["option"], "optional": ["any"] }
                        },
                        "to": [
                          { "key_code": "left_arrow", "modifiers": ["option"] }
                        ]
                      },
                      {
                        "type": "basic",
                        "conditions": [
                          { "type": "frontmost_application_if", "bundle_identifiers": ["^com\\.example\\.editor$"] }
                        ],
                        "from": {
                          "key_code": "n",
                          "modifiers": { "mandatory": ["control"], "optional": ["any"] }
                        },
                        "to": [
                          { "key_code": "down_arrow" }
                        ]
                      }
                    ]
                  },
                  {
                    "description": "Right Cmd + hjkl to arrows",
                    "manipulators": [
                      {
                        "type": "basic",
                        "from": {
                          "key_code": "h",
                          "modifiers": { "mandatory": ["right_command"], "optional": ["any"] }
                        },
                        "to": [
                          { "key_code": "left_arrow" }
                        ]
                      }
                    ]
                  },
                  {
                    "description": "Terminal Extra",
                    "enabled": false,
                    "manipulators": [
                      {
                        "type": "basic",
                        "conditions": [
                          { "type": "frontmost_application_if", "bundle_identifiers": ["^com\\.example\\.terminal$"] }
                        ],
                        "from": {
                          "key_code": "f",
                          "modifiers": { "mandatory": ["control"], "optional": ["any"] }
                        },
                        "to": [
                          { "key_code": "right_arrow" }
                        ]
                      }
                    ]
                  }
                ]
              }
            }
          ]
        }
        """#

        let data = try XCTUnwrap(karabinerJSON.data(using: .utf8))
        let result = try KarabinerImporter.parse(data: data)

        XCTAssertEqual(result.profileName, "Default profile")
        XCTAssertEqual(result.globalHIDCount, 1)
        XCTAssertEqual(result.deviceHIDCount, 2)
        XCTAssertEqual(result.complexRuleCount, 4)
        XCTAssertEqual(result.config.hidMappings.count, 3)

        let devMapping = try XCTUnwrap(result.config.hidMappings.first { $0.vendorID == 1133 })
        XCTAssertEqual(devMapping.deviceLabel, "VID 0x046d / PID 0xc350")

        let enabledComplex = result.config.complexRules.filter(\.enabled)
        let disabledComplex = result.config.complexRules.filter { !$0.enabled }
        XCTAssertEqual(enabledComplex.count, 3)
        XCTAssertEqual(disabledComplex.count, 1)
        XCTAssertEqual(disabledComplex[0].bundleIDPatterns, ["^com\\.example\\.terminal$"])
    }

    func testHIDPlanMergesGlobalAndPerDeviceOverrides() {
        let mappings = [
            HIDKeyMapping(fromKey: "caps_lock", toKey: "left_control"),
            HIDKeyMapping(fromKey: "f2", toKey: "f2"), // identity skipped
            HIDKeyMapping(fromKey: "left_command", toKey: "left_option", vendorID: 1133, productID: 50000),
            HIDKeyMapping(fromKey: "caps_lock", toKey: "escape", vendorID: 1133, productID: 50000),
            HIDKeyMapping(enabled: false, fromKey: "a", toKey: "b")
        ]

        let plan = KeyRemapperEngine.buildHIDPlan(from: mappings)
        XCTAssertEqual(plan.global.count, 1)
        XCTAssertEqual(plan.global[0], HIDMappingPair(src: 0x700000039, dst: 0x7000000E0))

        XCTAssertEqual(plan.perDevice.count, 1)
        let dev = plan.perDevice[0]
        XCTAssertEqual(dev.vendorID, 1133)
        XCTAssertEqual(dev.productID, 50000)
        // Global caps_lock overridden by device-specific escape, plus left_command -> left_option
        XCTAssertEqual(dev.pairs.count, 2)
        XCTAssertEqual(dev.pairs[0], HIDMappingPair(src: 0x700000039, dst: 0x700000029))
        XCTAssertEqual(dev.pairs[1], HIDMappingPair(src: 0x7000000E3, dst: 0x7000000E2))
    }

    func testComplexRuleMatchesAppScopedAndPreservesOptionalModifiers() throws {
        let rules = [
            KeyRemapRule(
                name: "Opt+b",
                fromKey: "b",
                mandatoryModifiers: [.option],
                optionalAnyModifier: true,
                toKey: "left_arrow",
                toModifiers: [.option],
                bundleIDPatterns: ["^com\\.example\\.editor$"]
            ),
            KeyRemapRule(
                name: "Ctrl+n",
                fromKey: "n",
                mandatoryModifiers: [.control],
                optionalAnyModifier: true,
                toKey: "down_arrow",
                toModifiers: [],
                bundleIDPatterns: ["^com\\.example\\.editor$"]
            )
        ]

        let keyB = try XCTUnwrap(KeyRemapperEngine.virtualKeyCode(forKeyName: "b"))
        let keyN = try XCTUnwrap(KeyRemapperEngine.virtualKeyCode(forKeyName: "n"))

        // Option + b in editor -> Option + Left Arrow
        let optFlags = KeyRemapperEngine.maskAlternate | KeyRemapperEngine.deviceLeftOption
        let matchOptB = try XCTUnwrap(
            KeyRemapperEngine.matchComplexRule(
                keyCode: keyB,
                rawCGFlags: optFlags,
                frontmostBundleID: "com.example.editor",
                rules: rules
            )
        )
        XCTAssertEqual(matchOptB.toKeyCode, 123)
        XCTAssertNotEqual(matchOptB.outCGFlags & KeyRemapperEngine.maskAlternate, 0)
        XCTAssertNotEqual(matchOptB.outCGFlags & KeyRemapperEngine.maskNumericPad, 0)

        // Ignored in another app
        XCTAssertNil(
            KeyRemapperEngine.matchComplexRule(
                keyCode: keyB,
                rawCGFlags: optFlags,
                frontmostBundleID: "com.example.browser",
                rules: rules
            )
        )

        // Ctrl + Shift + n -> Shift + Down Arrow (control stripped, shift preserved)
        let ctrlShiftFlags = KeyRemapperEngine.maskControl
            | KeyRemapperEngine.deviceLeftControl
            | KeyRemapperEngine.maskShift
            | KeyRemapperEngine.deviceLeftShift
        let matchCtrlShiftN = try XCTUnwrap(
            KeyRemapperEngine.matchComplexRule(
                keyCode: keyN,
                rawCGFlags: ctrlShiftFlags,
                frontmostBundleID: "com.example.editor",
                rules: rules
            )
        )
        XCTAssertEqual(matchCtrlShiftN.toKeyCode, 125)
        XCTAssertEqual(matchCtrlShiftN.outCGFlags & KeyRemapperEngine.maskControl, 0)
        XCTAssertNotEqual(matchCtrlShiftN.outCGFlags & KeyRemapperEngine.maskShift, 0)
    }

    func testComplexRuleDistinguishesRightCommandFromLeftCommand() throws {
        let rule = KeyRemapRule(
            name: "Right Cmd + h -> Left Arrow",
            fromKey: "h",
            mandatoryModifiers: [.rightCommand],
            optionalAnyModifier: true,
            toKey: "left_arrow",
            toModifiers: []
        )
        let keyH = try XCTUnwrap(KeyRemapperEngine.virtualKeyCode(forKeyName: "h"))

        // Left Command + h must NOT match
        let leftCmdFlags = KeyRemapperEngine.maskCommand | KeyRemapperEngine.deviceLeftCommand
        XCTAssertNil(
            KeyRemapperEngine.matchComplexRule(
                keyCode: keyH,
                rawCGFlags: leftCmdFlags,
                frontmostBundleID: "com.apple.TextEdit",
                rules: [rule]
            )
        )

        // Right Command + h MUST match and strip Command
        let rightCmdFlags = KeyRemapperEngine.maskCommand | KeyRemapperEngine.deviceRightCommand
        let matchRight = try XCTUnwrap(
            KeyRemapperEngine.matchComplexRule(
                keyCode: keyH,
                rawCGFlags: rightCmdFlags,
                frontmostBundleID: "com.apple.TextEdit",
                rules: [rule]
            )
        )
        XCTAssertEqual(matchRight.toKeyCode, 123)
        XCTAssertEqual(matchRight.outCGFlags & KeyRemapperEngine.maskCommand, 0)
        XCTAssertEqual(matchRight.outCGFlags & KeyRemapperEngine.deviceRightCommand, 0)

        // Right Command + Shift + h MUST match and preserve Shift while stripping Right Command
        let rightCmdShiftFlags = rightCmdFlags | KeyRemapperEngine.maskShift | KeyRemapperEngine.deviceLeftShift
        let matchRightShift = try XCTUnwrap(
            KeyRemapperEngine.matchComplexRule(
                keyCode: keyH,
                rawCGFlags: rightCmdShiftFlags,
                frontmostBundleID: "com.apple.TextEdit",
                rules: [rule]
            )
        )
        XCTAssertEqual(matchRightShift.toKeyCode, 123)
        XCTAssertEqual(matchRightShift.outCGFlags & KeyRemapperEngine.maskCommand, 0)
        XCTAssertNotEqual(matchRightShift.outCGFlags & KeyRemapperEngine.maskShift, 0)
    }
}
