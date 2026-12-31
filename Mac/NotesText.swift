import SwiftUI

/// Selectable notes. Uses `NSTextView` because SwiftUI's text can't change the pointer over a link.
struct NotesText: NSViewRepresentable {
    let notes: AttributedString
    /// Nil for all of them.
    var lineLimit: Int?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextView {
        // Sizes are measured with `NSLayoutManager`, so the view must lay out its text with it too.
        let view = NSTextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.linkTextAttributes = [
            .foregroundColor: NSColor.pine,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .underlineColor: NSColor(Color.pine.opacity(0.4)),
            .cursor: NSCursor.pointingHand,
        ]
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        view.textContainer?.maximumNumberOfLines = lineLimit ?? 0
        // Setting the same text again would clear the selection.
        guard context.coordinator.notes != notes else { return }
        context.coordinator.notes = notes
        view.textStorage?.setAttributedString(Self.styled(notes))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else {
            return Self.size(of: notes, width: .greatestFiniteMagnitude, lineLimit: lineLimit)
        }
        return CGSize(width: width, height: Self.size(of: notes, width: width, lineLimit: lineLimit).height)
    }

    /// Whether the notes have more lines than `lineLimit` at this width.
    nonisolated static func isCut(_ notes: AttributedString, width: CGFloat, lineLimit: Int) -> Bool {
        size(of: notes, width: width, lineLimit: nil).height
            > size(of: notes, width: width, lineLimit: lineLimit).height
    }

    nonisolated private static func size(of notes: AttributedString, width: CGFloat, lineLimit: Int?) -> CGSize {
        let storage = NSTextStorage(attributedString: styled(notes))
        let layoutManager = NSLayoutManager()
        // A width of 0 would mean no limit.
        let container = NSTextContainer(size: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = lineLimit ?? 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)
        let size = layoutManager.usedRect(for: container).size
        return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
    }

    nonisolated private static func styled(_ notes: AttributedString) -> NSAttributedString {
        let font = NSFont.preferredFont(forTextStyle: .body)
        let linkFont = NSFont.systemFont(ofSize: font.pointSize, weight: .medium)
        let paragraphStyle = NSMutableParagraphStyle()
        // Lines are 15.5 points by default, which would space them unevenly.
        paragraphStyle.minimumLineHeight = 16
        paragraphStyle.lineSpacing = 4
        let text = NSMutableAttributedString()
        for run in notes.runs {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: NSColor.ink, .paragraphStyle: paragraphStyle,
            ]
            if let link = run.link {
                attributes[.link] = link
                attributes[.font] = linkFont
            }
            text.append(NSAttributedString(string: String(notes[run.range].characters), attributes: attributes))
        }
        return text
    }

    final class Coordinator {
        var notes: AttributedString?
    }
}
