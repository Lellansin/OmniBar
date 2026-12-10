import Foundation

public enum WindowAction: String, Codable, CaseIterable, Identifiable, Sendable {
    case moveToLeftHalf = "MoveToLeftHalf"
    case moveToRightHalf = "MoveToRightHalf"
    case moveToTopHalf = "MoveToTopHalf"
    case moveToBottomHalf = "MoveToBottomHalf"
    case moveToFullscreen = "MoveToFullscreen"
    case moveToCenter = "MoveToCenter"
    case moveToUpperLeft = "MoveToUpperLeft"
    case moveToUpperRight = "MoveToUpperRight"
    case moveToLowerLeft = "MoveToLowerLeft"
    case moveToLowerRight = "MoveToLowerRight"
    case moveToNextThird = "MoveToNextThird"
    case moveToPreviousThird = "MoveToPreviousThird"
    case moveToNextDisplay = "MoveToNextDisplay"
    case moveToPreviousDisplay = "MoveToPreviousDisplay"
    case makeLarger = "MakeLarger"
    case makeSmaller = "MakeSmaller"
    case undoLastMove = "UndoLastMove"
    case redoLastMove = "RedoLastMove"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .moveToLeftHalf: return "Left Half"
        case .moveToRightHalf: return "Right Half"
        case .moveToTopHalf: return "Top Half"
        case .moveToBottomHalf: return "Bottom Half"
        case .moveToFullscreen: return "Fullscreen"
        case .moveToCenter: return "Center"
        case .moveToUpperLeft: return "Upper Left"
        case .moveToUpperRight: return "Upper Right"
        case .moveToLowerLeft: return "Lower Left"
        case .moveToLowerRight: return "Lower Right"
        case .moveToNextThird: return "Next Third"
        case .moveToPreviousThird: return "Previous Third"
        case .moveToNextDisplay: return "Next Display"
        case .moveToPreviousDisplay: return "Previous Display"
        case .makeLarger: return "Make Larger"
        case .makeSmaller: return "Make Smaller"
        case .undoLastMove: return "Undo Last Move"
        case .redoLastMove: return "Redo Last Move"
        }
    }
}

public struct WindowShortcut: Codable, Identifiable, Equatable, Sendable {
    public var id: WindowAction { action }
    public var action: WindowAction
    public var keyCode: Int?
    public var modifierFlags: Int?
    public var keyDisplay: String?

    public init(
        action: WindowAction,
        keyCode: Int? = nil,
        modifierFlags: Int? = nil,
        keyDisplay: String? = nil
    ) {
        self.action = action
        self.keyCode = keyCode
        self.modifierFlags = modifierFlags
        self.keyDisplay = keyDisplay
    }

    public var isBound: Bool {
        keyCode != nil && modifierFlags != nil
    }

    public var formattedShortcut: String {
        KeyCodeMap.formatShortcut(keyCode: keyCode, modifierFlags: modifierFlags, keyDisplay: keyDisplay)
    }
}

public struct WindowManagerConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var cycleHalvesToThirds: Bool
    public var shortcuts: [WindowShortcut]

    public static var defaultShortcuts: [WindowShortcut] {
        WindowAction.allCases.map { WindowShortcut(action: $0) }
    }

    public init(
        enabled: Bool = true,
        cycleHalvesToThirds: Bool = true,
        shortcuts: [WindowShortcut] = WindowManagerConfig.defaultShortcuts
    ) {
        self.enabled = enabled
        self.cycleHalvesToThirds = cycleHalvesToThirds
        self.shortcuts = shortcuts
    }
}
