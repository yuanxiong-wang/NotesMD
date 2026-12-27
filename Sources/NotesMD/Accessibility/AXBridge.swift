import AppKit
import ApplicationServices
import NotesMDCore

enum AXBridge {
    static let permissionPane = ControlPermissionPane.current

    static let permissionLabels: PermissionLabels = {
        let path = "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex/Contents/Resources/Localizable.loctable"
        let table = (try? Data(contentsOf: URL(fileURLWithPath: path))).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
        }
        let languages = CFPreferencesCopyAppValue(
            "AppleLanguages" as CFString,
            "com.apple.systempreferences" as CFString
        ) as? [String]
        let available = table.map { Array($0.keys) } ?? []
        let localizations = Bundle.preferredLocalizations(
            from: available,
            forPreferences: languages ?? Locale.preferredLanguages
        )
        return PermissionLabels(pane: permissionPane, table: table, localizations: localizations)
    }()

    // macOS 27.3 constants, looked up at run time so older SDKs can still build this.
    private static let targetKey = systemString(
        "kAXTrustedCheckOptionTargetBundleIdentifier",
        fallback: "AXTrustedCheckOptionTargetBundleIdentifier"
    )
    private static let allApplications = systemString("kAXTrustedCheckTargetAllApplications", fallback: "*")

    private static let accessLock = NSLock()
    private static var lastAccess: ControlAccess?

    static func isTrusted(prompt: Bool) -> Bool {
        let target = permissionPane.supportsPerAppAccess ? NotesBridge.bundleID : nil
        return check(prompt: prompt, target: target)
    }

    static func access() -> ControlAccess {
        let access: ControlAccess
        if permissionPane.supportsPerAppAccess {
            let allApps = check(prompt: false, target: allApplications)
            let notes = allApps || check(prompt: false, target: NotesBridge.bundleID)
            access = ControlAccess.resolve(allApps: allApps, notes: notes)
        } else {
            access = check(prompt: false, target: nil) ? .allApps : .none
        }
        accessLock.lock()
        lastAccess = access
        accessLock.unlock()
        return access
    }

    /// True when system-wide keyboard events would be dropped.
    static var usesNotesOnlyInput: Bool {
        guard permissionPane.supportsPerAppAccess else { return false }
        accessLock.lock()
        let cached = lastAccess
        accessLock.unlock()
        return (cached ?? access()) != .allApps
    }

    private static func systemString(_ symbol: String, fallback: String) -> String {
        guard permissionPane.supportsPerAppAccess,
              let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), symbol),
              let value = address.load(as: Unmanaged<CFString>?.self) else {
            return fallback
        }
        return value.takeUnretainedValue() as String
    }

    private static func check(prompt: Bool, target: String?) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        var options: [String: Any] = [key: prompt]
        if let target {
            options[targetKey] = target
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func notesElement() -> AXUIElement? {
        guard let pid = NotesBridge.pid else { return nil }
        return AXUIElementCreateApplication(pid)
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        let status = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard status == .success else { return nil }
        return value
    }

    static func stringAttribute(_ element: AXUIElement, _ name: String) -> String? {
        attribute(element, name) as? String
    }

    static func children(_ element: AXUIElement) -> [AXUIElement] {
        guard let values = attribute(element, kAXChildrenAttribute as String) as? [AnyObject] else {
            return []
        }
        return values.compactMap(Self.asElement)
    }

    private static func asElement(_ raw: AnyObject?) -> AXUIElement? {
        guard let raw else { return nil }
        guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(raw, to: AXUIElement.self)
    }

    static func role(_ element: AXUIElement) -> String {
        stringAttribute(element, kAXRoleAttribute as String) ?? ""
    }

    static func title(_ element: AXUIElement) -> String {
        stringAttribute(element, kAXTitleAttribute as String)
            ?? stringAttribute(element, kAXDescriptionAttribute as String)
            ?? ""
    }

    static func press(_ element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    static func focusedElement() -> AXUIElement? {
        guard let app = notesElement() else { return nil }
        return asElement(attribute(app, kAXFocusedUIElementAttribute as String))
    }

    static func selectedText() -> String {
        selectedTextQuick()
    }

    /// Focused element only. Do not walk the AX tree on a timer.
    static func selectedTextQuick() -> String {
        guard let focused = focusedElement() else { return "" }
        return stringAttribute(focused, kAXSelectedTextAttribute as String) ?? ""
    }

    static func replaceSelectedText(_ text: String) -> Bool {
        guard let focused = focusedElement() else { return false }
        let status = AXUIElementSetAttributeValue(
            focused,
            kAXSelectedTextAttribute as CFString,
            text as CFTypeRef
        )
        return status == .success
    }

    /// Selects the caret's current line. Returns false if Notes does not expose line ranges.
    @discardableResult
    static func selectCurrentLine() -> Bool {
        guard let focused = focusedElement() else { return false }
        guard let rangeValue = attribute(focused, kAXSelectedTextRangeAttribute as String) else {
            return false
        }
        var selected = CFRange()
        let axRange = unsafeBitCast(rangeValue, to: AXValue.self)
        guard AXValueGetValue(axRange, .cfRange, &selected) else { return false }

        var lineRef: AnyObject?
        let index = NSNumber(value: selected.location)
        let lineStatus = AXUIElementCopyParameterizedAttributeValue(
            focused,
            kAXLineForIndexParameterizedAttribute as CFString,
            index,
            &lineRef
        )
        guard lineStatus == .success, let lineNumber = lineRef as? NSNumber else { return false }

        var lineRangeRef: AnyObject?
        let rangeStatus = AXUIElementCopyParameterizedAttributeValue(
            focused,
            kAXRangeForLineParameterizedAttribute as CFString,
            lineNumber,
            &lineRangeRef
        )
        guard rangeStatus == .success, let lineRangeRaw = lineRangeRef else { return false }
        let lineRangeValue = unsafeBitCast(lineRangeRaw, to: AXValue.self)
        return AXUIElementSetAttributeValue(
            focused,
            kAXSelectedTextRangeAttribute as CFString,
            lineRangeValue
        ) == .success
    }

    private static var didEnableEnhanced = false

    static func enableEnhancedAccessibility() {
        guard !didEnableEnhanced, let app = notesElement() else { return }
        AXUIElementSetAttributeValue(
            app,
            "AXEnhancedUserInterface" as CFString,
            kCFBooleanTrue
        )
        didEnableEnhanced = true
    }

    static func selectionBounds() -> CGRect? {
        boundsForSelectedRange(of: focusedElement())
    }

    private static func boundsForSelectedRange(of element: AXUIElement?) -> CGRect? {
        guard let element else { return nil }
        if let rangeValue = attribute(element, kAXSelectedTextRangeAttribute as String) {
            var boundsRef: AnyObject?
            let status = AXUIElementCopyParameterizedAttributeValue(
                element,
                kAXBoundsForRangeParameterizedAttribute as CFString,
                rangeValue,
                &boundsRef
            )
            if status == .success, let rect = cgRect(from: boundsRef), rect.width >= 0, rect.height > 1 {
                return quartzToCocoa(rect)
            }
        }
        return nil
    }

    private static func cgRect(from raw: AnyObject?) -> CGRect? {
        guard let raw else { return nil }
        var rect = CGRect.zero
        let ax = unsafeBitCast(raw, to: AXValue.self)
        guard AXValueGetValue(ax, .cgRect, &rect) else { return nil }
        return rect
    }

    static func quartzToCocoa(_ rect: CGRect) -> CGRect {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        return CGRect(
            x: rect.origin.x,
            y: height - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }

    static func clickMenu(path aliases: [[String]]) -> Bool {
        guard let app = notesElement() else { return false }
        guard let menuBar = asElement(attribute(app, kAXMenuBarAttribute as String)) else {
            return false
        }
        return click(from: menuBar, remaining: aliases)
    }

    private static func click(from node: AXUIElement, remaining: [[String]]) -> Bool {
        guard let names = remaining.first else { return press(node) }
        for child in children(node) {
            let t = title(child)
            if names.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) {
                let rest = Array(remaining.dropFirst())
                if rest.isEmpty {
                    return press(child)
                }
                let menus = children(child)
                let nextRoot = menus.first(where: { role($0) == kAXMenuRole as String }) ?? child
                if click(from: nextRoot, remaining: rest) {
                    return true
                }
            }
            if role(child) == (kAXMenuRole as String) {
                if click(from: child, remaining: remaining) {
                    return true
                }
            }
        }
        return false
    }
}
