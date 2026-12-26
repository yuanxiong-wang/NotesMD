import AppKit
import CoreGraphics

enum NotesWindowTracker {
    static func frontNotesFrame() -> CGRect? {
        guard let notesPID = NotesBridge.pid else { return nil }
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else {
            return nil
        }

        let notesWindows = info.compactMap { entry -> CGRect? in
            guard pid(from: entry[kCGWindowOwnerPID as String]) == notesPID else { return nil }
            let layer = intValue(entry[kCGWindowLayer as String]) ?? 0
            guard layer == 0 else { return nil }
            guard let rect = boundsRect(entry[kCGWindowBounds as String]) else { return nil }
            guard rect.width > 160, rect.height > 160 else { return nil }
            return rect
        }

        guard let quartz = notesWindows.first else { return nil }
        return AXBridge.quartzToCocoa(quartz)
    }

    static func dockedToolbarFrame(toolbarSize: CGSize) -> CGRect? {
        guard let notes = frontNotesFrame() else { return nil }
        let notesRect = notes
        let screen = NSScreen.screens.first { $0.frame.intersects(notesRect) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return nil }

        let gap: CGFloat = 10
        let y = max(visible.minY + 12, min(notesRect.maxY - toolbarSize.height - 12, notesRect.maxY - toolbarSize.height))
        let rightX = notesRect.maxX + gap
        let leftX = notesRect.minX - gap - toolbarSize.width

        let x: CGFloat
        if rightX + toolbarSize.width <= visible.maxX - 8 {
            x = rightX
        } else if leftX >= visible.minX + 8 {
            x = leftX
        } else {
            x = notesRect.maxX - toolbarSize.width - 16
        }

        return CGRect(x: x, y: y, width: toolbarSize.width, height: toolbarSize.height)
    }

    private static func pid(from raw: Any?) -> pid_t? {
        if let value = raw as? pid_t { return value }
        if let value = raw as? Int { return pid_t(value) }
        if let value = raw as? NSNumber { return pid_t(value.int32Value) }
        return nil
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let value = raw as? NSNumber { return value.intValue }
        return nil
    }

    private static func cgFloat(_ raw: Any?) -> CGFloat? {
        if let value = raw as? CGFloat { return value }
        if let value = raw as? Double { return CGFloat(value) }
        if let value = raw as? NSNumber { return CGFloat(truncating: value) }
        return nil
    }

    private static func boundsRect(_ raw: Any?) -> CGRect? {
        let dict: [String: Any]
        if let value = raw as? [String: Any] {
            dict = value
        } else if let value = raw as? NSDictionary {
            var converted: [String: Any] = [:]
            for (key, item) in value {
                if let key = key as? String {
                    converted[key] = item
                }
            }
            dict = converted
        } else {
            return nil
        }
        guard let x = cgFloat(dict["X"]),
              let y = cgFloat(dict["Y"]),
              let width = cgFloat(dict["Width"]),
              let height = cgFloat(dict["Height"]) else {
            return nil
        }
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
