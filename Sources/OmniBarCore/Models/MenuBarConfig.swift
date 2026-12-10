import Foundation

public enum MenuBarSpacingPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemDefault
    case compact
    case ultraCompact

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .systemDefault: return "System Default"
        case .compact: return "Compact"
        case .ultraCompact: return "Ultra Compact"
        }
    }

    public var spacingValue: Int? {
        switch self {
        case .systemDefault: return nil
        case .compact: return 6
        case .ultraCompact: return 3
        }
    }

    public var selectionPaddingValue: Int? {
        switch self {
        case .systemDefault: return nil
        case .compact: return 4
        case .ultraCompact: return 2
        }
    }
}

public struct MenuBarConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var startCollapsed: Bool
    public var autoHide: Bool
    public var autoHideDelay: Double
    public var hideSeparatorWhenExpanded: Bool
    public var spacingPreset: MenuBarSpacingPreset
    public var togglePreferredPosition: Double?
    public var separatorPreferredPosition: Double?

    public init(
        enabled: Bool = true,
        startCollapsed: Bool = true,
        autoHide: Bool = true,
        autoHideDelay: Double = 8.0,
        hideSeparatorWhenExpanded: Bool = true,
        spacingPreset: MenuBarSpacingPreset = .systemDefault,
        togglePreferredPosition: Double? = nil,
        separatorPreferredPosition: Double? = nil
    ) {
        self.enabled = enabled
        self.startCollapsed = startCollapsed
        self.autoHide = autoHide
        self.autoHideDelay = autoHideDelay
        self.hideSeparatorWhenExpanded = hideSeparatorWhenExpanded
        self.spacingPreset = spacingPreset
        self.togglePreferredPosition = togglePreferredPosition
        self.separatorPreferredPosition = separatorPreferredPosition
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.startCollapsed = try container.decodeIfPresent(Bool.self, forKey: .startCollapsed) ?? true
        self.autoHide = try container.decodeIfPresent(Bool.self, forKey: .autoHide) ?? true
        self.autoHideDelay = try container.decodeIfPresent(Double.self, forKey: .autoHideDelay) ?? 8.0
        self.hideSeparatorWhenExpanded = try container.decodeIfPresent(Bool.self, forKey: .hideSeparatorWhenExpanded) ?? true
        self.spacingPreset = try container.decodeIfPresent(MenuBarSpacingPreset.self, forKey: .spacingPreset) ?? .systemDefault
        self.togglePreferredPosition = try container.decodeIfPresent(Double.self, forKey: .togglePreferredPosition)
        self.separatorPreferredPosition = try container.decodeIfPresent(Double.self, forKey: .separatorPreferredPosition)
    }
}
