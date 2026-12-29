import Foundation

/// Where macOS keeps the permission NotesMD needs to work with Notes.
public enum ControlPermissionPane: Equatable {
    case accessibility
    case deviceControl
    case protectionOverride

    public init(major: Int, minor: Int) {
        if major > 27 || (major == 27 && minor >= 3) {
            self = .protectionOverride
        } else if major == 27 {
            self = .deviceControl
        } else {
            self = .accessibility
        }
    }

    public static var current: ControlPermissionPane {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return ControlPermissionPane(major: version.majorVersion, minor: version.minorVersion)
    }

    public var name: String {
        switch self {
        case .accessibility: return "Accessibility"
        case .deviceControl: return "Device Control and Data Access"
        case .protectionOverride: return "System & App Protection Override"
        }
    }

    /// macOS 27.3 and later can limit the permission to chosen apps.
    public var supportsPerAppAccess: Bool {
        self == .protectionOverride
    }
}

/// How much control macOS has granted NotesMD.
public enum ControlAccess: Equatable {
    case none
    /// Only Notes is allowed. Keyboard input must be routed to the Notes process.
    case notesOnly
    case allApps

    public static func resolve(allApps: Bool, notes: Bool) -> ControlAccess {
        if allApps { return .allApps }
        return notes ? .notesOnly : .none
    }

    public var isGranted: Bool {
        self != .none
    }
}

/// Which keyboard events the shortcut listener watches.
public enum KeyTapTarget: Equatable {
    case none
    case session
    case process(Int32)

    public static func resolve(access: ControlAccess, notesPID: Int32?) -> KeyTapTarget {
        switch access {
        case .none:
            return .none
        case .allApps:
            return .session
        case .notesOnly:
            guard let notesPID else { return .none }
            return .process(notesPID)
        }
    }
}

/// Names System Settings shows for the permission, in the language it uses.
public struct PermissionLabels: Equatable {
    public var pane: String
    public var chooseApps: String
    public var always: String
    public var askFirst: String

    /// `localizations` are keys of `table`, most preferred first.
    public init(pane: ControlPermissionPane, table: [String: Any]?, localizations: [String]) {
        let tables = (localizations + ["en"]).compactMap { table?[$0] as? [String: Any] }

        func label(_ key: String, _ fallback: String) -> String {
            for strings in tables {
                if let text = Self.text(strings[key]), !text.isEmpty { return text }
            }
            return fallback
        }

        self.pane = label("ACCESSIBILITY", pane.name)
        chooseApps = label("ACCESSIBILITY_ADD_CHOOSE_APPS", "Choose Apps")
        always = label("ACCESSIBILITY_DESTINATION_ALLOWED", "Always")
        askFirst = label("ACCESSIBILITY_DESTINATION_ASK", "Ask First")
    }

    private static func text(_ entry: Any?) -> String? {
        if let text = entry as? String { return text }
        let variants = (entry as? [String: Any])?["NSStringDeviceSpecificRuleType"] as? [String: Any]
        return variants?["mac"] as? String ?? variants?["other"] as? String
    }
}
