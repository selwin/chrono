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

/// "Are you going?" with an answer on each button.
struct InvitationQuestion: View {
    /// Outlined, if it is one of the buttons.
    let currentAnswer: CalendarEvent.Guest.Response?
    /// The answer that was just clicked, which fades out the other buttons.
    let submittedAnswer: CalendarEvent.Guest.Response?
    let answer: (CalendarEvent.Guest.Response) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("Are you going?").font(.title3.weight(.semibold)).foregroundStyle(.ink)
                // The group has the same name.
                .accessibilityHidden(true)
            Spacer(minLength: 12)
            button("Yes", .accepted, color: .white, fill: .pine)
            button("No", .declined)
            button("Maybe", .tentative)
        }
        .disabled(submittedAnswer != nil)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Are you going?")
    }

    private func button(
        _ label: String, _ response: CalendarEvent.Guest.Response, color: Color = .pine, fill: Color = .pineTint
    ) -> some View {
        let isCurrent = submittedAnswer == nil && response == currentAnswer
        return Button {
            answer(response)
        } label: {
            Text(label).font(.body.weight(.medium)).frame(minWidth: 38)
        }
        // The clicked answer stays solid while the others fade.
        .buttonStyle(TintedButtonStyle(color: color, fill: fill, dimsWhenDisabled: submittedAnswer == nil))
        .overlay {
            if isCurrent {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white, lineWidth: 2).padding(-2)
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.pine, lineWidth: 2).padding(-4)
            }
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .opacity(submittedAnswer == nil || submittedAnswer == response ? 1 : 0)
        .animation(.easeOut(duration: 0.22), value: submittedAnswer)
    }
}

/// Your answer, and a link to change it.
struct InvitationAnswer: View {
    let response: CalendarEvent.Guest.Response
    let change: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            ResponseIcon(response: response).accessibilityHidden(true)
            Text(response.answerText).font(.body).foregroundStyle(.ink)
            LinkButton(text: "Change", action: change).padding(.leading, 7)
                .accessibilityLabel("Change your answer")
        }
    }
}

extension CalendarEvent.Guest.Response {
    var answerText: String {
        switch self {
        case .needsAction: "You haven’t answered"
        case .accepted: "You’re going"
        case .declined: "You’re not going"
        case .tentative: "You might go"
        }
    }
}
