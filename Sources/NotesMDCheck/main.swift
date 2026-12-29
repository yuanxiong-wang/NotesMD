import Foundation
import NotesMDCore

@main
enum NotesMDCheck {
    static func main() {
        var failed = 0

        func expect(_ name: String, _ ok: Bool, _ detail: String = "") {
            if ok {
                print("ok   \(name)")
            } else {
                failed += 1
                print("FAIL \(name) \(detail)")
            }
        }

        let headings = NotesMarkdown.markdownToHTML("# Title\n## Heading\n### Sub")
        expect("headings html", headings.contains("<h1>Title</h1>") && headings.contains("<h2>Heading</h2>"))

        let inline = NotesMarkdown.markdownToHTML("Hello **world** and *it*")
        expect("inline html", inline.contains("<b>world</b>") && inline.contains("<i>it</i>"), inline)

        let list = NotesMarkdown.markdownToHTML("- one\n- two\n\nSee [Notes](https://example.com)")
        expect("list/link html", list.contains("<ul>") && list.contains("<li>one</li>") && list.contains("<a href=\"https://example.com\">Notes</a>"), list)

        let md = NotesMarkdown.htmlToMarkdown("<div><h1>Title</h1></div><div>Hello <b>world</b> and <i>it</i></div>")
        expect("html to md", md.contains("# Title") && md.contains("**world**") && md.contains("*it*"), md)

        expect("looks like md", NotesMarkdown.looksLikeMarkdown("## Hello\n- item"))
        expect("not md", !NotesMarkdown.looksLikeMarkdown("just a sentence"))

        expect("plan heading", MarkdownPlanner.plan(for: "## Hello") == .applyParagraph(.heading, replacement: "Hello"))
        expect("plan bold", MarkdownPlanner.plan(for: "**Hello**") == .applyInline(.bold, replacement: "Hello"))
        expect("plan unchecked task", MarkdownPlanner.plan(for: "- [ ] Buy milk") == .applyChecklist(replacement: "Buy milk", checked: false))
        expect("plan checked task", MarkdownPlanner.plan(for: "- [x] Done") == .applyChecklist(replacement: "Done", checked: true))

        if case .pasteHTML(let html) = MarkdownPlanner.plan(for: "# Title\n\n**bold**\n") {
            expect("plan document", html.contains("<h1>Title</h1>") && html.contains("<b>bold</b>"))
        } else {
            expect("plan document", false)
        }

        let escaped = NotesMarkdown.markdownToHTML("use <script>alert(1)</script>")
        expect("escape html", !escaped.contains("<script>") && escaped.contains("&lt;script&gt;"), escaped)

        expect("unescape keeps encoded lt", NotesMarkdown.unescapeHTML("&amp;lt;") == "&lt;")
        expect("unescape amp last", NotesMarkdown.unescapeHTML("A &amp; B") == "A & B")

        let blockedLink = NotesMarkdown.markdownToHTML("[click](javascript:alert(1))")
        expect("javascript link blocked", blockedLink.contains("href=\"#\"") && !blockedLink.contains("javascript:"), blockedLink)
        let safeLink = NotesMarkdown.markdownToHTML("[Notes](https://example.com)")
        expect("https link kept", safeLink.contains("href=\"https://example.com\""), safeLink)
        let blockedImage = NotesMarkdown.markdownToHTML("![x](javascript:alert(1))")
        expect("javascript image blocked", blockedImage.contains("src=\"#\"") && !blockedImage.contains("javascript:"), blockedImage)

        let outline = MarkdownTyping.headings(inHTML: "<div><h1>A</h1></div><div><h2>B</h2></div>")
        expect("toc", outline.map(\.text) == ["A", "B"] && outline.map(\.level) == [1, 2], "\(outline)")
        let duplicate = MarkdownTyping.headings(inHTML: "<div><h1>Same</h1></div><div><h1>Same</h1></div>")
        expect("toc duplicate ids", Set(duplicate.map(\.id)).count == 2, "\(duplicate.map(\.id))")

        expect("heading aliases include Japanese", NativeParagraphStyle.heading.menuAliases.contains("見出し"))
        expect("title aliases include Traditional Chinese", NativeParagraphStyle.title.menuAliases.contains("標題"))

        let tableMD = """
        | Name | Qty |
        | --- | --- |
        | Apples | 3 |
        | Pears | 2 |
        """
        let tableHTML = NotesMarkdown.markdownToHTML(tableMD)
        expect("md table html", tableHTML.contains("<table>") && tableHTML.contains("<th>Name</th>") && tableHTML.contains("<td>Apples</td>"), tableHTML)
        let tableBack = NotesMarkdown.htmlToMarkdown(tableHTML)
        expect("table round-trip header", tableBack.contains("| Name | Qty |"), tableBack)
        expect("table round-trip sep", tableBack.contains("| --- | --- |"), tableBack)
        expect("table round-trip rows", tableBack.contains("| Apples | 3 |") && tableBack.contains("| Pears | 2 |"), tableBack)

        let emptyEdgeTable = NotesMarkdown.markdownToHTML("| | Middle | |\n| --- | --- | --- |\n| | Value | |")
        expect(
            "table preserves empty edge cells",
            emptyEdgeTable.contains("<tr><th></th><th>Middle</th><th></th></tr>")
                && emptyEdgeTable.contains("<tr><td></td><td>Value</td><td></td></tr>"),
            emptyEdgeTable
        )

        let notesTable = """
        <div><table>
        <tr><td><div>Name</div></td><td><div>Qty</div></td></tr>
        <tr><td><div>Apples</div></td><td><div><b>3</b></div></td></tr>
        </table></div>
        """
        let fromNotes = NotesMarkdown.htmlToMarkdown(notesTable)
        expect("notes table header", fromNotes.contains("| Name | Qty |"), fromNotes)
        expect("notes table sep", fromNotes.contains("| --- | --- |"), fromNotes)
        expect("notes table cell", fromNotes.contains("| Apples | **3** |"), fromNotes)
        let notesRound = NotesMarkdown.htmlToMarkdown(NotesMarkdown.markdownToHTML(fromNotes))
        expect("notes table round-trip", notesRound.contains("| Name | Qty |") && notesRound.contains("| Apples | **3** |"), notesRound)
        expect("native table attachment allowed", NotesMarkdown.hasOnlyTableAttachments(inHTML: notesTable, attachmentCount: 1))
        expect("mixed attachments blocked", !NotesMarkdown.hasOnlyTableAttachments(inHTML: notesTable, attachmentCount: 2))

        expect("pane before 27", ControlPermissionPane(major: 26, minor: 5) == .accessibility)
        expect("pane 27.0", ControlPermissionPane(major: 27, minor: 0) == .deviceControl)
        expect("pane 27.2", ControlPermissionPane(major: 27, minor: 2) == .deviceControl)
        expect("pane 27.3", ControlPermissionPane(major: 27, minor: 3) == .protectionOverride)
        expect("pane 28", ControlPermissionPane(major: 28, minor: 0).supportsPerAppAccess)
        expect("access none", ControlAccess.resolve(allApps: false, notes: false) == .none)
        expect("access notes only", ControlAccess.resolve(allApps: false, notes: true) == .notesOnly)
        expect("access all apps", ControlAccess.resolve(allApps: true, notes: true) == .allApps)
        expect("tap session", KeyTapTarget.resolve(access: .allApps, notesPID: nil) == .session)
        expect("tap notes process", KeyTapTarget.resolve(access: .notesOnly, notesPID: 42) == .process(42))
        expect("tap waits for notes", KeyTapTarget.resolve(access: .notesOnly, notesPID: nil) == .none)
        expect("tap without access", KeyTapTarget.resolve(access: .none, notesPID: 42) == .none)
        let fallbackLabels = PermissionLabels(pane: .protectionOverride, table: nil, localizations: [])
        expect("labels fallback", fallbackLabels.pane == "System & App Protection Override" && fallbackLabels.always == "Always")
        let table: [String: Any] = [
            "en": ["ACCESSIBILITY": "Override", "ACCESSIBILITY_DESTINATION_ALLOWED": "Always"],
            "fr": ["ACCESSIBILITY": "覆盖", "ACCESSIBILITY_ADD_CHOOSE_APPS": ["NSStringDeviceSpecificRuleType": ["mac": "选取"]]],
        ]
        let localized = PermissionLabels(pane: .protectionOverride, table: table, localizations: ["fr"])
        expect("labels localized", localized.pane == "覆盖" && localized.chooseApps == "选取")
        expect("labels missing key", localized.always == "Always")

        if failed == 0 {
            print("All checks passed.")
        } else {
            print("\(failed) checks failed.")
            exit(1)
        }
    }
}
