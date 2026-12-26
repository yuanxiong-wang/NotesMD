import Foundation

public struct NoteHeading: Equatable, Sendable, Identifiable {
    public var index: Int
    public var level: Int
    public var text: String
    public var id: String { "\(index)-\(level)-\(text)" }

    public init(index: Int = 0, level: Int, text: String) {
        self.index = index
        self.level = level
        self.text = text
    }
}

public enum MarkdownTyping {
    public static func headings(inHTML html: String) -> [NoteHeading] {
        let tokens = HTMLTokenizer.tokenize(html)
        var result: [NoteHeading] = []
        var i = 0
        while i < tokens.count {
            if case .open(let name, _) = tokens[i], let level = headingLevel(name) {
                i += 1
                var text = ""
                while i < tokens.count {
                    if case .close(let n) = tokens[i], headingLevel(n) == level { break }
                    if case .text(let t) = tokens[i] { text += t }
                    i += 1
                }
                let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    result.append(NoteHeading(index: result.count, level: level, text: cleaned))
                }
            }
            i += 1
        }
        return result
    }

    public static func currentDateTime() -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: Date())
    }

    private static func headingLevel(_ name: String) -> Int? {
        switch name {
        case "h1": return 1
        case "h2": return 2
        case "h3": return 3
        default: return nil
        }
    }
}
