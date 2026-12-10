import Foundation

public struct MenuBarConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var startCollapsed: Bool
    public var autoHide: Bool
    public var autoHideDelay: Double
    public var togglePreferredPosition: Double?
    public var separatorPreferredPosition: Double?

    public init(
        enabled: Bool = true,
        startCollapsed: Bool = true,
        autoHide: Bool = true,
        autoHideDelay: Double = 8.0,
        togglePreferredPosition: Double? = nil,
        separatorPreferredPosition: Double? = nil
    ) {
        self.enabled = enabled
        self.startCollapsed = startCollapsed
        self.autoHide = autoHide
        self.autoHideDelay = autoHideDelay
        self.togglePreferredPosition = togglePreferredPosition
        self.separatorPreferredPosition = separatorPreferredPosition
    }
}
