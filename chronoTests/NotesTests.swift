import Foundation
import Testing

struct NotesTests {
    @Test(arguments: [
        ("Agenda:\n1 < 2 & R&D", "Agenda:\n1 < 2 & R&D"),
        ("Budi <budi@example.com>, <a@example.com>", "Budi <budi@example.com>, <a@example.com>"),
        ("Meet at <TBD>", "Meet at <TBD>"),
        ("<p>Meet at <TBD></p>", "Meet at <TBD>"),
        (#"<span title="a > b">Plan</span> <img alt='>'/>B"#, "Plan B"),
        ("<b>Q&amp;A</b>&nbsp;at 3<br>Bring &lt;notes&gt;", "Q&A at 3\nBring <notes>"),
        ("<p>One</p><p><br></p><p>Two</p>", "One\n\nTwo"),
        ("Plan<ul>\n<li>First</li>\n<li><p>Second</p></li>\n</ul>Done", "Plan\n• First\n• Second\nDone"),
        ("<ol><li>One<ul><li>Inner</li></ul></li><li>Two</li></ol>", "1. One\n    • Inner\n2. Two"),
        ("</ul>Stray<li>Item", "Stray\n• Item"),
    ])
    func readsPlainTextAndHTML(notes: String, text: String) throws {
        #expect(String(try #require(AttributedString(notes: notes)).characters) == text)
    }

    @Test func notesWithoutTextAreLeftOut() {
        #expect(AttributedString(notes: "") == nil)
        #expect(AttributedString(notes: "<p><br></p>&nbsp;\n") == nil)
    }

    @Test(arguments: [
        (
            #"See <a class="x" href="https://example.com/?a=1&amp;b=2">the plan</a>."#, "the plan",
            "https://example.com/?a=1&b=2"
        ),
        ("<a href=https://example.com/plan>Agenda</a>", "Agenda", "https://example.com/plan"),
        (
            #"<a title="1 > 0 href='https://example.com/no'" HREF='https://example.com/yes'>Agenda</a>"#, "Agenda",
            "https://example.com/yes"
        ),
        ("See https://example.com/plan.", "https://example.com/plan", "https://example.com/plan"),
        ("Ask ana@example.com", "ana@example.com", "mailto:ana@example.com"),
        // The address in the text isn't the one it opens.
        (
            #"<a href="https://example.com/b">https://example.com/a</a>"#, "https://example.com/a",
            "https://example.com/b"
        ),
    ])
    func linksTagsAndTypedAddresses(notes: String, text: String, url: String) throws {
        let notes = try #require(AttributedString(notes: notes))
        let links = notes.runs.filter { $0.link != nil }
        #expect(links.map { String(notes[$0.range].characters) } == [text])
        #expect(links.map { $0.link?.absoluteString } == [url])
    }

    @Test(arguments: ["file:///Applications/Calculator.app", "javascript:alert(1)", "zoommtg://example.com/join"])
    func otherKindsOfLinksAreOnlyText(url: String) throws {
        let notes = try #require(AttributedString(notes: #"<a href="\#(url)">Open</a>"#))
        #expect(String(notes.characters) == "Open")
        #expect(notes.runs.allSatisfy { $0.link == nil })
    }
}
