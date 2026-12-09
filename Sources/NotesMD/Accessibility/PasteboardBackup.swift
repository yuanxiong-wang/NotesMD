import AppKit

struct PasteboardBackup {
    var items: [[String: Data]]

    func restore(to pasteboard: NSPasteboard) {
        let restoredItems = items.map { item in
            let restored = NSPasteboardItem()
            for (type, data) in item {
                restored.setData(data, forType: NSPasteboard.PasteboardType(type))
            }
            return restored
        }
        pasteboard.clearContents()
        pasteboard.writeObjects(restoredItems)
    }
}

extension NSPasteboard {
    func backup() -> PasteboardBackup {
        let items: [[String: Data]] = (pasteboardItems ?? []).map { item in
            var dict: [String: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type.rawValue] = data
                }
            }
            return dict
        }
        return PasteboardBackup(items: items)
    }
}
