import Foundation

public struct KarabinerImportResult: Sendable {
    public let config: KeyRemapperConfig
    public let profileName: String
    public let globalHIDCount: Int
    public let deviceHIDCount: Int
    public let complexRuleCount: Int

    public init(
        config: KeyRemapperConfig,
        profileName: String,
        globalHIDCount: Int,
        deviceHIDCount: Int,
        complexRuleCount: Int
    ) {
        self.config = config
        self.profileName = profileName
        self.globalHIDCount = globalHIDCount
        self.deviceHIDCount = deviceHIDCount
        self.complexRuleCount = complexRuleCount
    }
}

public enum KarabinerImportError: Error, LocalizedError {
    case fileNotFound(URL)
    case noProfileFound

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return "Karabiner config not found at \(url.path)"
        case .noProfileFound:
            return "No profile found in Karabiner config"
        }
    }
}

public enum KarabinerImporter {
    public static var defaultConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/karabiner/karabiner.json")
    }

    public static func importConfiguration(from url: URL = defaultConfigURL) throws -> KarabinerImportResult {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw KarabinerImportError.fileNotFound(url)
        }
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> KarabinerImportResult {
        let root = try JSONDecoder().decode(RawKarabinerRoot.self, from: data)
        guard let profile = root.profiles?.first(where: { $0.selected == true }) ?? root.profiles?.first else {
            throw KarabinerImportError.noProfileFound
        }

        var hidMappings: [HIDKeyMapping] = []
        var globalHIDCount = 0

        if let simpleMods = profile.simpleModifications {
            for mod in simpleMods {
                guard let fromKey = mod.from?.effectiveKey,
                      let toKey = mod.to?.first?.effectiveKey,
                      fromKey.caseInsensitiveCompare(toKey) != .orderedSame
                else {
                    continue
                }
                hidMappings.append(
                    HIDKeyMapping(
                        enabled: true,
                        fromKey: fromKey,
                        toKey: toKey
                    )
                )
                globalHIDCount += 1
            }
        }

        struct DeviceDedupeKey: Hashable {
            let vendorID: Int
            let productID: Int
            let fromKey: String
        }
        var seenDeviceKeys: Set<DeviceDedupeKey> = []
        var deviceHIDCount = 0

        if let devices = profile.devices {
            for dev in devices {
                guard let vid = dev.identifiers?.vendorID,
                      let pid = dev.identifiers?.productID,
                      let simpleMods = dev.simpleModifications
                else {
                    continue
                }
                let deviceLabel = String(format: "VID 0x%04x / PID 0x%04x", vid, pid)
                for mod in simpleMods {
                    guard let fromKey = mod.from?.effectiveKey,
                          let toKey = mod.to?.first?.effectiveKey,
                          fromKey.caseInsensitiveCompare(toKey) != .orderedSame
                    else {
                        continue
                    }
                    let dedupe = DeviceDedupeKey(
                        vendorID: vid,
                        productID: pid,
                        fromKey: fromKey.lowercased()
                    )
                    guard seenDeviceKeys.insert(dedupe).inserted else {
                        continue
                    }
                    hidMappings.append(
                        HIDKeyMapping(
                            enabled: true,
                            fromKey: fromKey,
                            toKey: toKey,
                            vendorID: vid,
                            productID: pid,
                            deviceLabel: deviceLabel
                        )
                    )
                    deviceHIDCount += 1
                }
            }
        }

        var complexRules: [KeyRemapRule] = []
        if let rawRules = profile.complexModifications?.rules {
            for rawRule in rawRules {
                let ruleEnabled = rawRule.enabled ?? true
                let description = (rawRule.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let manipulators = rawRule.manipulators ?? []
                let basicManipulators = manipulators.filter { ($0.type ?? "basic") == "basic" }

                for manip in basicManipulators {
                    guard let fromKey = manip.from?.keyCode,
                          let firstTo = manip.to?.first,
                          let toKey = firstTo.keyCode
                    else {
                        continue
                    }

                    let mandatoryMods = (manip.from?.modifiers?.mandatory ?? [])
                        .compactMap { KeyModifierToken(karabinerName: $0) }
                    let optionalAny = manip.from?.modifiers?.optional?.contains(where: {
                        $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "any"
                    }) ?? false
                    let toMods = (firstTo.modifiers ?? [])
                        .compactMap { KeyModifierToken(karabinerName: $0) }

                    var bundlePatterns: [String] = []
                    var negateBundles = false
                    if let conditions = manip.conditions {
                        for cond in conditions {
                            if cond.type == "frontmost_application_if", let ids = cond.bundleIdentifiers {
                                bundlePatterns.append(contentsOf: ids)
                            } else if cond.type == "frontmost_application_unless", let ids = cond.bundleIdentifiers {
                                bundlePatterns.append(contentsOf: ids)
                                negateBundles = true
                            }
                        }
                    }

                    let ruleName: String
                    if basicManipulators.count <= 1 && !description.isEmpty {
                        ruleName = description
                    } else {
                        let fromPrefix = mandatoryMods.map(\.displayLabel).joined()
                        let toPrefix = toMods.map(\.displayLabel).joined()
                        let fromLabel = fromPrefix + KeyRemapperEngine.displayKeyName(fromKey)
                        let toLabel = toPrefix + KeyRemapperEngine.displayKeyName(toKey)
                        if description.isEmpty {
                            ruleName = "\(fromLabel) → \(toLabel)"
                        } else {
                            ruleName = "\(fromLabel) → \(toLabel) (\(description))"
                        }
                    }

                    complexRules.append(
                        KeyRemapRule(
                            enabled: ruleEnabled,
                            name: ruleName,
                            fromKey: fromKey,
                            mandatoryModifiers: mandatoryMods,
                            optionalAnyModifier: optionalAny,
                            toKey: toKey,
                            toModifiers: toMods,
                            bundleIDPatterns: bundlePatterns,
                            negateBundleIDPatterns: negateBundles
                        )
                    )
                }
            }
        }

        let config = KeyRemapperConfig(
            enabled: true,
            hidMappings: hidMappings,
            complexRules: complexRules
        )
        return KarabinerImportResult(
            config: config,
            profileName: profile.name ?? "Default profile",
            globalHIDCount: globalHIDCount,
            deviceHIDCount: deviceHIDCount,
            complexRuleCount: complexRules.count
        )
    }
}

private struct RawKarabinerRoot: Decodable {
    let profiles: [RawProfile]?
}

private struct RawProfile: Decodable {
    let name: String?
    let selected: Bool?
    let simpleModifications: [RawSimpleModification]?
    let complexModifications: RawComplexModifications?
    let devices: [RawDevice]?

    enum CodingKeys: String, CodingKey {
        case name
        case selected
        case simpleModifications = "simple_modifications"
        case complexModifications = "complex_modifications"
        case devices
    }
}

private struct RawDevice: Decodable {
    let identifiers: RawDeviceIdentifiers?
    let simpleModifications: [RawSimpleModification]?

    enum CodingKeys: String, CodingKey {
        case identifiers
        case simpleModifications = "simple_modifications"
    }
}

private struct RawDeviceIdentifiers: Decodable {
    let vendorID: Int?
    let productID: Int?

    enum CodingKeys: String, CodingKey {
        case vendorID = "vendor_id"
        case productID = "product_id"
    }
}

private struct RawSimpleModification: Decodable {
    let from: RawSimpleKey?
    let to: [RawSimpleKey]?
}

private struct RawSimpleKey: Decodable {
    let keyCode: String?
    let consumerKeyCode: String?

    enum CodingKeys: String, CodingKey {
        case keyCode = "key_code"
        case consumerKeyCode = "consumer_key_code"
    }

    var effectiveKey: String? {
        if let keyCode, !keyCode.isEmpty { return keyCode }
        if let consumerKeyCode, !consumerKeyCode.isEmpty { return consumerKeyCode }
        return nil
    }
}

private struct RawComplexModifications: Decodable {
    let rules: [RawComplexRule]?
}

private struct RawComplexRule: Decodable {
    let description: String?
    let enabled: Bool?
    let manipulators: [RawManipulator]?
}

private struct RawManipulator: Decodable {
    let type: String?
    let from: RawManipulatorFrom?
    let to: [RawManipulatorTo]?
    let conditions: [RawCondition]?
}

private struct RawManipulatorFrom: Decodable {
    let keyCode: String?
    let modifiers: RawFromModifiers?

    enum CodingKeys: String, CodingKey {
        case keyCode = "key_code"
        case modifiers
    }
}

private struct RawFromModifiers: Decodable {
    let mandatory: [String]?
    let optional: [String]?
}

private struct RawManipulatorTo: Decodable {
    let keyCode: String?
    let modifiers: [String]?

    enum CodingKeys: String, CodingKey {
        case keyCode = "key_code"
        case modifiers
    }
}

private struct RawCondition: Decodable {
    let type: String?
    let bundleIdentifiers: [String]?

    enum CodingKeys: String, CodingKey {
        case type
        case bundleIdentifiers = "bundle_identifiers"
    }
}
