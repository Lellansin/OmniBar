import OmniBarCore
import SwiftUI

struct KeyRemapperSettingsPane: View {
    @ObservedObject var appState: OmniBarAppState
    @ObservedObject var keyRemapperManager: KeyRemapperManager

    @State private var isAddingHIDMapping = false
    @State private var isAddingComplexRule = false

    var body: some View {
        SettingsPageContainer(
            title: "Key Remapper",
            subtitle: "System HID remapping and app-scoped complex key rules (Karabiner-Elements replacement)"
        ) {
            Button("Import Karabiner-Elements...") {
                appState.importFromKarabiner()
            }
        } content: {
            if keyRemapperManager.isKarabinerRunning {
                SettingsCard {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Karabiner-Elements is currently running")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Quit Karabiner-Elements before enabling OmniBar Key Remapper to avoid double remapping.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Refresh") {
                            keyRemapperManager.refreshKarabinerStatus()
                        }
                    }
                }
            }

            SettingsCard("Status & Control") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: keyRemapperManager.isTapActive ? "checkmark.circle.fill" : "keyboard")
                            .font(.system(size: 16))
                            .foregroundStyle(
                                keyRemapperManager.isTapActive
                                ? .green
                                : (appState.isAccessibilityTrusted ? .secondary : .orange)
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Complex Rule Event Tap")
                                .font(.system(size: 13, weight: .medium))
                            Text(statusSubtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if !appState.isAccessibilityTrusted {
                            Button("Grant Access") {
                                appState.requestAccessibilityPermission()
                            }
                        }

                        Button("Refresh") {
                            appState.refreshAccessibilityStatus()
                            keyRemapperManager.refreshKarabinerStatus()
                        }
                    }

                    Divider()

                    Toggle("Enable Key Remapper", isOn: $appState.config.keyRemapper.enabled)
                        .onChange(of: appState.config.keyRemapper.enabled) { _, _ in
                            appState.saveAndApplyConfig()
                        }

                    HStack(spacing: 10) {
                        if appState.config.keyRemapper.enabled {
                            Button("Re-apply HID Mappings") {
                                keyRemapperManager.reapplyHIDMappings()
                            }
                        }
                        if let summary = keyRemapperManager.lastHIDApplySummary {
                            Text(summary)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let status = appState.keyRemapperStatusMessage {
                        Text(status)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            SettingsCard("Simple Key Mappings (HID Layer)") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Global & per-device hardware key swaps (auto-reapplied on wake & keyboard connect)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Add HID Mapping") {
                            isAddingHIDMapping = true
                        }
                    }

                    if appState.config.keyRemapper.hidMappings.isEmpty {
                        Text("No HID mappings configured yet.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(Array(appState.config.keyRemapper.hidMappings.enumerated()), id: \.element.id) { idx, mapping in
                            if idx > 0 {
                                Divider()
                            }
                            HStack(spacing: 10) {
                                Toggle(
                                    "",
                                    isOn: Binding(
                                        get: { mapping.enabled },
                                        set: { newValue in
                                            guard appState.config.keyRemapper.hidMappings.indices.contains(idx) else { return }
                                            appState.config.keyRemapper.hidMappings[idx].enabled = newValue
                                            appState.saveAndApplyConfig()
                                        }
                                    )
                                )
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(KeyRemapperEngine.displayKeyName(mapping.fromKey))  →  \(KeyRemapperEngine.displayKeyName(mapping.toKey))")
                                        .font(.system(size: 13, weight: .medium))
                                    Text(hidScopeLabel(mapping))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Button(role: .destructive) {
                                    guard appState.config.keyRemapper.hidMappings.indices.contains(idx) else { return }
                                    appState.config.keyRemapper.hidMappings.remove(at: idx)
                                    appState.saveAndApplyConfig()
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }

            SettingsCard("Complex Key Rules (CGEventTap)") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("App-scoped and left/right-modifier shortcuts (note: macOS blocks event taps inside secure password fields)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Add Complex Rule") {
                            isAddingComplexRule = true
                        }
                    }

                    if appState.config.keyRemapper.complexRules.isEmpty {
                        Text("No complex key rules configured yet.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(Array(appState.config.keyRemapper.complexRules.enumerated()), id: \.element.id) { idx, rule in
                            if idx > 0 {
                                Divider()
                            }
                            HStack(spacing: 10) {
                                Toggle(
                                    "",
                                    isOn: Binding(
                                        get: { rule.enabled },
                                        set: { newValue in
                                            guard appState.config.keyRemapper.complexRules.indices.contains(idx) else { return }
                                            appState.config.keyRemapper.complexRules[idx].enabled = newValue
                                            appState.saveAndApplyConfig()
                                        }
                                    )
                                )
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rule.name.isEmpty ? formattedRuleCombo(rule) : rule.name)
                                        .font(.system(size: 13, weight: .medium))
                                    HStack(spacing: 8) {
                                        Text(formattedRuleCombo(rule))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                        Text(bundleScopeLabel(rule))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                Button(role: .destructive) {
                                    guard appState.config.keyRemapper.complexRules.indices.contains(idx) else { return }
                                    appState.config.keyRemapper.complexRules.remove(at: idx)
                                    appState.saveAndApplyConfig()
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $isAddingHIDMapping) {
            AddHIDMappingSheet { newMapping in
                appState.config.keyRemapper.hidMappings.append(newMapping)
                appState.saveAndApplyConfig()
            }
        }
        .sheet(isPresented: $isAddingComplexRule) {
            AddComplexRuleSheet { newRule in
                appState.config.keyRemapper.complexRules.append(newRule)
                appState.saveAndApplyConfig()
            }
        }
    }

    private var statusSubtitle: String {
        if !appState.config.keyRemapper.enabled {
            return "Key Remapper is disabled"
        }
        if !appState.isAccessibilityTrusted {
            return "Accessibility permission required for complex rules"
        }
        if keyRemapperManager.isTapActive {
            return "Active — intercepting app-scoped & modifier rules"
        }
        let hasEnabledComplex = appState.config.keyRemapper.complexRules.contains(where: \.enabled)
        return hasEnabledComplex ? "Event tap inactive" : "No enabled complex rules (HID-only mode)"
    }

    private func hidScopeLabel(_ mapping: HIDKeyMapping) -> String {
        if let label = mapping.deviceLabel, !label.isEmpty {
            return label
        }
        if let vid = mapping.vendorID, let pid = mapping.productID {
            return String(format: "VID 0x%04x / PID 0x%04x", vid, pid)
        }
        return "All Keyboards"
    }

    private func formattedRuleCombo(_ rule: KeyRemapRule) -> String {
        let fromMods = rule.mandatoryModifiers.map(\.displayLabel).joined()
        let toMods = rule.toModifiers.map(\.displayLabel).joined()
        return "\(fromMods)\(KeyRemapperEngine.displayKeyName(rule.fromKey)) → \(toMods)\(KeyRemapperEngine.displayKeyName(rule.toKey))"
    }

    private func bundleScopeLabel(_ rule: KeyRemapRule) -> String {
        guard !rule.bundleIDPatterns.isEmpty else { return "All Apps" }
        let prefix = rule.negateBundleIDPatterns ? "Except: " : "Apps: "
        return prefix + rule.bundleIDPatterns.joined(separator: ", ")
    }
}

private struct AddHIDMappingSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var fromKey: String = "caps_lock"
    @State private var toKey: String = "left_control"
    @State private var vendorIDText: String = ""
    @State private var productIDText: String = ""
    @State private var deviceLabel: String = ""

    let onSave: (HIDKeyMapping) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add HID Key Mapping")
                .font(.system(size: 16, weight: .semibold))

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("From Key")
                        .frame(width: 90, alignment: .trailing)
                    Picker("", selection: $fromKey) {
                        ForEach(KeyRemapperEngine.supportedHIDKeyNames, id: \.self) { name in
                            Text("\(KeyRemapperEngine.displayKeyName(name)) (\(name))").tag(name)
                        }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("To Key")
                        .frame(width: 90, alignment: .trailing)
                    Picker("", selection: $toKey) {
                        ForEach(KeyRemapperEngine.supportedHIDKeyNames, id: \.self) { name in
                            Text("\(KeyRemapperEngine.displayKeyName(name)) (\(name))").tag(name)
                        }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("Vendor ID")
                        .frame(width: 90, alignment: .trailing)
                    TextField("Optional (e.g. 0x046d or 1133)", text: $vendorIDText)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Product ID")
                        .frame(width: 90, alignment: .trailing)
                    TextField("Optional (e.g. 0xc31c or 49948)", text: $productIDText)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Device Label")
                        .frame(width: 90, alignment: .trailing)
                    TextField("Optional display label", text: $deviceLabel)
                        .textFieldStyle(.roundedBorder)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    let vid = Self.parseIntOrHex(vendorIDText)
                    let pid = Self.parseIntOrHex(productIDText)
                    let trimmedLabel = deviceLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalLabel: String?
                    if let vid, let pid {
                        finalLabel = trimmedLabel.isEmpty ? String(format: "VID 0x%04x / PID 0x%04x", vid, pid) : trimmedLabel
                    } else {
                        finalLabel = nil
                    }
                    onSave(
                        HIDKeyMapping(
                            fromKey: fromKey,
                            toKey: toKey,
                            vendorID: (vid != nil && pid != nil) ? vid : nil,
                            productID: (vid != nil && pid != nil) ? pid : nil,
                            deviceLabel: finalLabel
                        )
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(fromKey == toKey)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private static func parseIntOrHex(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("0x") {
            return Int(s.dropFirst(2), radix: 16)
        }
        return Int(s)
    }
}

private struct AddComplexRuleSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var fromKey: String = "h"
    @State private var selectedMandatory: Set<KeyModifierToken> = [.rightCommand]
    @State private var optionalAny: Bool = true
    @State private var toKey: String = "left_arrow"
    @State private var selectedToModifiers: Set<KeyModifierToken> = []
    @State private var bundlePattern: String = ""

    let onSave: (KeyRemapRule) -> Void

    private static let selectableModifiers: [KeyModifierToken] = [
        .control, .option, .shift, .command,
        .leftCommand, .rightCommand, .leftOption, .rightOption
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add Complex Key Rule")
                .font(.system(size: 16, weight: .semibold))

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Name")
                        .frame(width: 110, alignment: .trailing)
                    TextField("e.g. Right Cmd + h → Left Arrow", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("From Key")
                        .frame(width: 110, alignment: .trailing)
                    Picker("", selection: $fromKey) {
                        ForEach(KeyRemapperEngine.supportedVirtualKeyNames, id: \.self) { key in
                            Text("\(KeyRemapperEngine.displayKeyName(key)) (\(key))").tag(key)
                        }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("From Modifiers")
                        .frame(width: 110, alignment: .trailing)
                    modifierGrid(selection: $selectedMandatory)
                }
                GridRow {
                    Text("Extra Modifiers")
                        .frame(width: 110, alignment: .trailing)
                    Toggle("Allow additional modifiers (optional: any)", isOn: $optionalAny)
                }
                GridRow {
                    Text("To Key")
                        .frame(width: 110, alignment: .trailing)
                    Picker("", selection: $toKey) {
                        ForEach(KeyRemapperEngine.supportedVirtualKeyNames, id: \.self) { key in
                            Text("\(KeyRemapperEngine.displayKeyName(key)) (\(key))").tag(key)
                        }
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("To Modifiers")
                        .frame(width: 110, alignment: .trailing)
                    modifierGrid(selection: $selectedToModifiers)
                }
                GridRow {
                    Text("App Bundle Regex")
                        .frame(width: 110, alignment: .trailing)
                    TextField("Optional (e.g. ^md\\.obsidian$)", text: $bundlePattern)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    let orderedMandatory = Self.selectableModifiers.filter { selectedMandatory.contains($0) }
                    let orderedToMods = Self.selectableModifiers.filter { selectedToModifiers.contains($0) }
                    let trimmedPattern = bundlePattern.trimmingCharacters(in: .whitespacesAndNewlines)
                    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let fallbackName = "\(orderedMandatory.map(\.displayLabel).joined())\(KeyRemapperEngine.displayKeyName(fromKey)) → \(orderedToMods.map(\.displayLabel).joined())\(KeyRemapperEngine.displayKeyName(toKey))"
                    onSave(
                        KeyRemapRule(
                            name: trimmedName.isEmpty ? fallbackName : trimmedName,
                            fromKey: fromKey,
                            mandatoryModifiers: orderedMandatory,
                            optionalAnyModifier: optionalAny,
                            toKey: toKey,
                            toModifiers: orderedToMods,
                            bundleIDPatterns: trimmedPattern.isEmpty ? [] : [trimmedPattern]
                        )
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private func modifierGrid(selection: Binding<Set<KeyModifierToken>>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(Self.selectableModifiers, id: \.self) { mod in
                let isSelected = selection.wrappedValue.contains(mod)
                Button {
                    if isSelected {
                        selection.wrappedValue.remove(mod)
                    } else {
                        selection.wrappedValue.insert(mod)
                    }
                } label: {
                    Text(mod.displayLabel)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(isSelected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
