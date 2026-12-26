import AppKit

struct PasteboardBackup {
    var items: [[String: Data]]
    var complete: Bool

    @discardableResult
    func restore(to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        guard !items.isEmpty else { return true }
        let restoredItems = items.map { item in
            let restored = NSPasteboardItem()
            for (type, data) in item {
                restored.setData(data, forType: NSPasteboard.PasteboardType(type))
            }
            return restored
        }
        if pasteboard.writeObjects(restoredItems) {
            return true
        }
        return pasteboard.writeObjects(restoredItems)
    }
}

extension NSPasteboard {
    func backup() -> PasteboardBackup {
        var complete = true
        let items: [[String: Data]] = (pasteboardItems ?? []).map { item in
            var dict: [String: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type.rawValue] = data
                } else {
                    complete = false
                }
            }
            return dict
        }
        return PasteboardBackup(items: items, complete: complete)
    }
}
