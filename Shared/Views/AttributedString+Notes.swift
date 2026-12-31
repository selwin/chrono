import Foundation

extension AttributedString {
    /// The text and links of an event's description, which Google sends as plain text, HTML or a mix of both.
    /// Renders the notes without loading remote resources, unlike `NSAttributedString`. Nil if there is no text.
    init?(notes: String) {
        var reader = NotesReader()
        var end = notes.startIndex
        // A quoted attribute can contain ">".
        for tag in notes.matches(of: /<(\/?)([a-zA-Z][a-zA-Z0-9:-]*)([\s\/](?:[^<>"']|"[^"]*"|'[^']*')*)?>/) {
            let name = tag.2.lowercased()
            // Anything else in angle brackets was typed as text, such as "<TBD>".
            guard NotesReader.tags.contains(name) else { continue }
            reader.add(notes[end..<tag.range.lowerBound])
            reader.apply(name, isClosing: !tag.1.isEmpty, attributes: tag.3 ?? "")
            end = tag.range.upperBound
        }
        reader.add(notes[end...])

        self = reader.text
        while let first = characters.first, first.isWhitespace { characters.removeFirst() }
        while let last = characters.last, last.isWhitespace { characters.removeLast() }
        if characters.isEmpty { return nil }
        linkAddresses()
    }

    private static let addressDetector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Links the addresses that were typed as text.
    private mutating func linkAddresses() {
        let string = String(characters)
        let matches = Self.addressDetector?.matches(in: string, range: NSRange(string.startIndex..., in: string)) ?? []
        for match in matches {
            guard let range = Range(match.range, in: self), let url = match.url, url.hasAllowedNotesScheme,
                self[range].runs.allSatisfy({ $0.link == nil })
            else { continue }
            self[range].link = url
        }
    }
}

/// Builds the text one tag at a time. Tags that only change the look are left out, but the text inside them stays.
private struct NotesReader {
    static let tags: Set = [
        "a", "b", "big", "blockquote", "body", "br", "center", "code", "del", "div", "em", "font", "h1", "h2", "h3",
        "h4", "h5", "h6", "hr", "html", "html-blob", "i", "img", "ins", "li", "o:p", "ol", "p", "pre", "s", "small",
        "span", "strike", "strong", "sub", "sup", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "u", "ul",
    ]

    private(set) var text = AttributedString()
    private var link: URL?
    /// The lists that are open, each with its next number, or nil if it has bullets.
    private var lists: [Int?] = []
    /// Also true after a bullet, so a paragraph inside a list item stays beside it.
    private var isAtLineStart = true

    mutating func add(_ html: Substring) {
        // Line breaks between tags are only there to format the HTML, unless they end a line of text.
        if html.isEmpty || (isAtLineStart && html.allSatisfy(\.isWhitespace)) { return }
        let string = CFXMLCreateStringByUnescapingEntities(
            nil, String(html) as CFString, ["nbsp": " "] as CFDictionary)
        append(string as String? ?? String(html))
    }

    mutating func apply(_ tag: String, isClosing: Bool, attributes: Substring) {
        switch tag {
        case "br": append("\n")
        case "a": link = isClosing ? nil : Self.link(in: attributes)
        case "ul", "ol":
            startLine()
            if !isClosing {
                lists.append(tag == "ol" ? 1 : nil)
            } else if !lists.isEmpty {
                lists.removeLast()
            }
        case "li":
            startLine()
            if !isClosing { startListItem() }
        case "p", "div", "tr", "h1", "h2", "h3", "h4", "h5", "h6": startLine()
        default: break
        }
    }

    private mutating func startLine() {
        if !isAtLineStart { append("\n") }
    }

    private mutating func startListItem() {
        var marker = "•"
        if case let number?? = lists.last {
            marker = "\(number)."
            lists[lists.count - 1] = number + 1
        }
        append(String(repeating: "    ", count: max(lists.count - 1, 0)) + marker + " ")
        isAtLineStart = true
    }

    private mutating func append(_ string: String) {
        var part = AttributedString(string)
        part.link = link
        text += part
        isAtLineStart = string.last?.isNewline == true
    }

    private static func link(in attributes: Substring) -> URL? {
        // Reads every attribute, so "href=" inside another one's value isn't taken for a link.
        let all = attributes.matches(of: /([^\s"'\/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"']+)))?/)
        guard let href = all.first(where: { $0.1.lowercased() == "href" }),
            let address = href.2 ?? href.3 ?? href.4
        else { return nil }
        let unescaped = CFXMLCreateStringByUnescapingEntities(nil, String(address) as CFString, nil)
        guard let url = URL(string: unescaped as String? ?? String(address)), url.hasAllowedNotesScheme else {
            return nil
        }
        return url
    }
}

extension URL {
    /// Someone else may have written the notes, so they can't open just anything.
    fileprivate var hasAllowedNotesScheme: Bool { ["https", "http", "mailto"].contains(scheme?.lowercased()) }
}
