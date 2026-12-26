import AppKit

@main
enum PasteboardCheck {
    static func main() {
        func expect(_ ok: Bool, _ message: String) {
            if !ok {
                print("FAIL \(message)")
                exit(1)
            }
        }

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let first = NSPasteboardItem()
        first.setString("first", forType: .string)
        first.setString("file:///tmp/first.txt", forType: .fileURL)
        let second = NSPasteboardItem()
        second.setString("second", forType: .string)
        let binaryType = NSPasteboard.PasteboardType("app.notesmd.test-binary")
        let binary = Data([0, 1, 255])
        second.setData(binary, forType: binaryType)
        expect(pasteboard.writeObjects([first, second]), "Could not set up test clipboard")

        let backup = pasteboard.backup()
        pasteboard.clearContents()
        pasteboard.setString("temporary paste", forType: .string)
        expect(backup.complete, "Backup dropped a readable clipboard type")
        expect(backup.restore(to: pasteboard), "Could not restore clipboard items")

        let restored = pasteboard.pasteboardItems ?? []
        expect(restored.compactMap { $0.string(forType: .string) } == ["first", "second"], "Clipboard items or order changed")
        expect(restored.first?.string(forType: .fileURL) == "file:///tmp/first.txt", "File URL representation was lost")
        expect(restored.last?.data(forType: binaryType) == binary, "Binary representation was lost")

        pasteboard.clearContents()
        let empty = pasteboard.backup()
        pasteboard.setString("temporary paste", forType: .string)

        expect(empty.restore(to: pasteboard), "Could not restore an empty clipboard")

        expect(pasteboard.pasteboardItems?.isEmpty ?? true, "Empty clipboard was not restored")
        print("All clipboard checks passed.")
    }
}
