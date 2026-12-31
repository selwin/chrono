import SwiftUI

/// Across the top of the details card, fading out into it.
struct InvitationPictureView: View {
    let picture: ImageResource
    /// Of the card.
    let cornerRadius: CGFloat
    static let height: CGFloat = 150

    var body: some View {
        // An overlay, so the picture's own size can't widen the card.
        Color.clear.frame(height: Self.height)
            .overlay { Image(picture).resizable().scaledToFill() }
            .clipShape(
                .rect(topLeadingRadius: cornerRadius, topTrailingRadius: cornerRadius, style: .continuous)
            )
            .mask {
                LinearGradient(
                    stops: [.init(color: .black, location: 0.62), .init(color: .clear, location: 0.96)],
                    startPoint: .top, endPoint: .bottom)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// "Are you attending?" and the invited address, then Yes, No and Maybe, or your answer and a pencil to change it.
struct ReplyRow: View {
    private enum Focus: Hashable {
        case answer(CalendarEvent.Guest.Response)
        case pencil
    }

    /// The guest that the reply is for.
    let address: String
    let response: CalendarEvent.Guest.Response
    let isAsking: Bool
    /// Only the answers. The pencil stays, so it doesn't flicker while a reply is sent.
    let isDisabled: Bool
    let answer: (CalendarEvent.Guest.Response) -> Void
    let change: () -> Void
    @FocusState private var focus: Focus?
    @AccessibilityFocusState private var spokenFocus: Focus?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long your answer takes to replace the buttons. The picture folds away after this.
    static let answerDuration = 0.6
    private static let question = "Are you attending?"
    private static let answers: [CalendarEvent.Guest.Response] = [.accepted, .declined, .tentative]
    /// Between the address and the buttons.
    private static let spacing: CGFloat = 24
    /// How much closer your answer is than the buttons were.
    nonisolated private static let answerInset: CGFloat = 12
    nonisolated private static let answersSpace = "answers"

    var body: some View {
        HStack(spacing: Self.spacing) {
            questionAndAddress
            ZStack(alignment: .leading) {
                buttons
                pencil
            }
            .fixedSize()
        }
        // Otherwise parts of the row move on their own when the picture folds away.
        .geometryGroup()
        // Only for someone already using the keyboard or VoiceOver here.
        .onChange(of: isAsking) {
            let next = isAsking ? Focus.answer(response) : .pencil
            if focus != nil { focus = next }
            if spokenFocus != nil { spokenFocus = next }
        }
    }

    private var questionAndAddress: some View {
        VStack(alignment: .leading, spacing: 1) {
            ZStack(alignment: .leading) {
                // Keeps the width of the bolder text, so nothing beside it moves.
                Text(Self.question).fontWeight(.semibold).hidden()
                Text(Self.question).fontWeight(isAsking ? .semibold : .regular)
            }
            .font(.title3).foregroundStyle(.ink).fixedSize()
            Text(address).font(.callout).foregroundStyle(.secondaryInk).lineLimit(1).help(address)
        }
        .animation(dissolve, value: isAsking)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Self.question) \(response.label). \(address)")
        // The buttons are a group with the same name.
        .accessibilityHidden(isAsking)
    }

    /// Your answer is the label of its button, which stays when the rest fades out.
    private var buttons: some View {
        HStack(spacing: 8) {
            ForEach(Self.answers, id: \.self) { choice in
                let isCurrent = choice == response
                Button {
                    answer(choice)
                } label: {
                    Text(choice.label).font(.body.weight(isCurrent ? .semibold : .medium))
                        .animation(dissolve, value: isAsking)
                        .animation(glide) { label in
                            label.visualEffect { [isAsking] label, proxy in
                                let start = proxy.frame(in: .named(Self.answersSpace)).minX
                                return label.offset(x: isCurrent && !isAsking ? -start - Self.answerInset : 0)
                            }
                        }
                        .frame(minWidth: 38)
                }
                .buttonStyle(
                    TintedButtonStyle(
                        color: isAsking ? .pine : .ink, fill: .clear, isDimmedWhenDisabled: isAsking)
                )
                // Not in the style, where a click makes it vanish at once.
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isAsking && isCurrent ? .pine.opacity(0.28) : .pineTint)
                        .opacity(!isAsking ? 0 : isDisabled ? 0.45 : 1)
                }
                .focused($focus, equals: .answer(choice))
                .accessibilityFocused($spokenFocus, equals: .answer(choice))
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
                .opacity(isAsking || isCurrent ? 1 : 0)
            }
        }
        .coordinateSpace(.named(Self.answersSpace))
        .animation(dissolve, value: isAsking)
        .disabled(isDisabled || !isAsking)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(Self.question) \(address)")
        .accessibilityHidden(!isAsking)
    }

    private var pencil: some View {
        HStack(spacing: 2) {
            // As wide as your answer, so the pencil follows it.
            Text(response.label).font(.body.weight(.semibold)).hidden()
            Button(action: change) {
                Image(systemName: "pencil").font(.system(size: 15)).foregroundStyle(.pine)
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focused($focus, equals: .pencil)
            .accessibilityFocused($spokenFocus, equals: .pencil)
            .accessibilityLabel("Change your answer")
            .help("Change your answer")
        }
        .offset(x: -Self.answerInset)
        // Otherwise it slides there from beside the previous answer.
        .transaction { $0.animation = nil }
        .animation(pencilFade) { $0.opacity(isAsking ? 0 : 1) }
        .disabled(isAsking)
        .allowsHitTesting(!isAsking)
        .accessibilityHidden(isAsking)
    }

    // The buttons dissolve before your answer moves, and come back after it, so it never crosses them.
    private var dissolve: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2).delay(isAsking ? 0.15 : 0)
    }
    private var glide: Animation? {
        if reduceMotion { return nil }
        return isAsking ? .easeOut(duration: 0.2) : .easeInOut(duration: 0.25).delay(0.2)
    }
    private var pencilFade: Animation? {
        if reduceMotion { return nil }
        return isAsking ? .easeOut(duration: 0.1) : .easeOut(duration: 0.15).delay(Self.answerDuration - 0.15)
    }
}

extension CalendarEvent.Guest.Response {
    /// The title of the alert about a repeating meeting.
    var scopeQuestion: String {
        switch self {
        case .needsAction: ""
        case .accepted: "Say yes to which meetings?"
        case .declined: "Say no to which meetings?"
        case .tentative: "Say maybe to which meetings?"
        }
    }

    var label: String {
        switch self {
        case .needsAction: "Not answered"
        case .accepted: "Yes"
        case .declined: "No"
        case .tentative: "Maybe"
        }
    }
}
