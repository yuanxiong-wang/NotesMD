import AppKit
import Carbon
import NotesMDCore


enum FormatActions {
    static let formatMenuAliases = ["Format", "格式", "フォーマット", "Formatierung", "Formatage"]
    static let fontMenuAliases = ["Font", "字体", "字體", "フォント", "Schrift", "Police"]

    private static var pasteGeneration = 0
    private static var pasteBusy = false
    private static var pasteQueue: [() -> Void] = []

    static func applyParagraph(_ style: NativeParagraphStyle, activate: Bool = true) {
        if activate { NotesBridge.activate() }
        pause(activate ? 80_000 : 30_000)
        if let shortcut = paragraphShortcut(for: style) {
            postKey(shortcut.0, flags: shortcut.1)
            return
        }
        _ = AXBridge.clickMenu(path: [formatMenuAliases, style.menuAliases])
    }

    static func markChecklistChecked() {
        NotesBridge.activate()
        pause(40_000)
        postKey(CGKeyCode(kVK_ANSI_U), flags: [.maskCommand, .maskShift])
    }

    static func selectToLineStart() {
        postKey(CGKeyCode(kVK_LeftArrow), flags: [.maskCommand, .maskShift])
    }

    static func selectCurrentLine() {
        if AXBridge.selectCurrentLine() { return }
        postKey(CGKeyCode(kVK_LeftArrow), flags: .maskCommand)
        pause(30_000)
        postKey(CGKeyCode(kVK_RightArrow), flags: [.maskCommand, .maskShift])
    }

    static func collapseToEnd() {
        postKey(CGKeyCode(kVK_RightArrow), flags: [])
    }

    static func deleteSelection() {
        postKey(CGKeyCode(kVK_Delete), flags: [])
    }

    static func findInNote(_ text: String) {
        NotesBridge.activate()
        pause(80_000)
        postKey(CGKeyCode(kVK_ANSI_F), flags: .maskCommand)
        pause(120_000)
        pastePlain(text) {
            pause(180_000)
            postKey(CGKeyCode(kVK_Return), flags: [])
            pause(80_000)
            postKey(CGKeyCode(kVK_Escape), flags: [])
        }
    }

    static func applyInline(_ style: NativeInlineStyle) {
        NotesBridge.activate()
        pause(80_000)
        if let key = keystroke(for: style) {
            postKey(key.0, flags: key.1)
            return
        }
        if style == .link {
            postKey(CGKeyCode(kVK_ANSI_K), flags: .maskCommand)
            return
        }
        _ = AXBridge.clickMenu(path: [formatMenuAliases, fontMenuAliases, style.menuAliases])
            || AXBridge.clickMenu(path: [formatMenuAliases, style.menuAliases])
    }

    static func pasteHTML(_ html: String, completion: (() -> Void)? = nil) {
        enqueuePaste {
            borrowPasteboard(write: { NSPasteboard.general.writeHTML(html) }, completion: completion)
        }
    }

    static func pastePlain(_ text: String, completion: (() -> Void)? = nil) {
        enqueuePaste {
            borrowPasteboard(write: {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
            }, completion: completion)
        }
    }

    static func copyPlain(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func applyPlan(_ plan: MarkdownPlan) {
        switch plan {
        case .noChange:
            break
        case .applyParagraph(let style, let replacement):
            replaceThenApply(replacement) {
                applyParagraph(style)
            }
        case .applyChecklist(let replacement, let checked):
            replaceThenApply(replacement) {
                applyParagraph(.checklist)
                if checked {
                    markChecklistChecked()
                }
            }
        case .applyInline(let style, let replacement):
            replaceThenApply(replacement) {
                applyInline(style)
            }
        case .pasteHTML(let html):
            pasteHTML(html)
        }
    }

    static func postKey(_ key: CGKeyCode, flags: CGEventFlags) {
        let notesOnly = AXBridge.usesNotesOnlyInput
        let notesPID = notesOnly ? NotesBridge.pid : nil
        if notesOnly && notesPID == nil { return }
        let source = CGEventSource(stateID: .hidSystemState)
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: keyDown) else {
                continue
            }
            event.flags = flags
            if let notesPID {
                event.setIntegerValueField(.eventSourceUserData, value: KeyEventTap.syntheticMarker)
                event.postToPid(notesPID)
            } else {
                event.post(tap: .cghidEventTap)
            }
        }
    }

    static func pause(_ microseconds: UInt32) {
        let interval = TimeInterval(microseconds) / 1_000_000
        if Thread.isMainThread {
            RunLoop.current.run(until: Date().addingTimeInterval(interval))
        } else {
            Thread.sleep(forTimeInterval: interval)
        }
    }

    private static func replaceThenApply(_ replacement: String, apply: @escaping () -> Void) {
        if AXBridge.replaceSelectedText(replacement) {
            apply()
            return
        }
        pastePlain(replacement) {
            pause(180_000)
            apply()
        }
    }

    private static func enqueuePaste(_ work: @escaping () -> Void) {
        if pasteBusy {
            pasteQueue.append(work)
            return
        }
        pasteBusy = true
        work()
    }

    private static func finishPaste() {
        if pasteQueue.isEmpty {
            pasteBusy = false
            return
        }
        let next = pasteQueue.removeFirst()
        next()
    }

    private static func borrowPasteboard(write: () -> Void, completion: (() -> Void)?) {
        let pasteboard = NSPasteboard.general
        let previous = pasteboard.backup()
        write()
        let borrowedChangeCount = pasteboard.changeCount
        pasteGeneration += 1
        let generation = pasteGeneration
        NotesBridge.activate()
        pause(100_000)
        postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if generation == pasteGeneration, pasteboard.changeCount == borrowedChangeCount {
                previous.restore(to: pasteboard)
            }
            completion?()
            finishPaste()
        }
    }

    private static func paragraphShortcut(for style: NativeParagraphStyle) -> (CGKeyCode, CGEventFlags)? {
        let shiftCommand: CGEventFlags = [.maskCommand, .maskShift]
        switch style {
        case .title: return (CGKeyCode(kVK_ANSI_T), shiftCommand)
        case .heading: return (CGKeyCode(kVK_ANSI_H), shiftCommand)
        case .subheading: return (CGKeyCode(kVK_ANSI_J), shiftCommand)
        case .body: return (CGKeyCode(kVK_ANSI_B), shiftCommand)
        case .monostyled: return (CGKeyCode(kVK_ANSI_M), shiftCommand)
        case .bulleted: return (CGKeyCode(kVK_ANSI_7), shiftCommand)
        case .dashed: return (CGKeyCode(kVK_ANSI_8), shiftCommand)
        case .numbered: return (CGKeyCode(kVK_ANSI_9), shiftCommand)
        case .checklist: return (CGKeyCode(kVK_ANSI_L), shiftCommand)
        case .blockQuote: return (CGKeyCode(kVK_ANSI_Quote), .maskCommand)
        }
    }

    private static func keystroke(for style: NativeInlineStyle) -> (CGKeyCode, CGEventFlags)? {
        switch style {
        case .bold: return (CGKeyCode(kVK_ANSI_B), .maskCommand)
        case .italic: return (CGKeyCode(kVK_ANSI_I), .maskCommand)
        case .underline: return (CGKeyCode(kVK_ANSI_U), .maskCommand)
        default: return nil
        }
    }
}

extension NSPasteboard {
    func writeHTML(_ html: String) {
        let document = """
        <html><head><meta charset="utf-8"></head><body>\(html)</body></html>
        """
        clearContents()
        if let data = document.data(using: .utf8) {
            setData(data, forType: .html)
        }
        let plain = NotesMarkdown.htmlToMarkdown(html)
        setString(plain, forType: .string)
        if let attr = try? NSAttributedString(
            data: document.data(using: .utf8) ?? Data(),
            options: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue
            ],
            documentAttributes: nil
        ) {
            let rtf = attr.rtf(from: NSRange(location: 0, length: attr.length))
            if let rtf {
                setData(rtf, forType: .rtf)
            }
        }
    }
}
