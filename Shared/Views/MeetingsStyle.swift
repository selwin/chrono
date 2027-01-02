import SwiftUI

/// A floating panel of Liquid Glass, which lets the lake show through.
private struct Panel: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content.background {
            ZStack {
                if reduceTransparency {
                    shape.fill(.white).shadow(color: .black.opacity(0.14), radius: 14, y: 6)
                } else {
                    Color.clear.glassEffect(.regular, in: shape)
                }
                if contrast == .increased { shape.strokeBorder(.heading) }
            }
        }
    }
}

extension View {
    func panel(cornerRadius: CGFloat) -> some View {
        modifier(Panel(cornerRadius: cornerRadius))
    }

    /// The white card above a list.
    func upNextCard() -> some View {
        frame(height: 90)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.78))
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
            }
    }

    /// For a list that opens over the form.
    func popupBackground() -> some View {
        background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.popupBackground)
                .stroke(.black.opacity(0.14), lineWidth: 0.5)
                .shadow(color: .black.opacity(0.2), radius: 18, y: 12)
        }
    }

    func noticeBox() -> some View {
        font(.callout)
            .foregroundStyle(.noticeText)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.noticeBackground, in: .rect(cornerRadius: 11, style: .continuous))
    }
}

/// The title above a list, level with the first icon of the sidebar.
struct SectionTitle<Trailing: View>: View {
    let text: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack {
            Text(text).font(.title2.bold()).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .frame(height: 42)
    }
}

/// The heading of a day or month in a list.
struct ListHeading: View {
    let text: String

    var body: some View {
        Text(text).font(.callout.weight(.semibold)).foregroundStyle(.heading)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }
}

/// By default pine text on a pale pine tint, as wide as its label plus equal padding.
struct TintedButtonStyle: ButtonStyle {
    var padding: CGFloat = 12
    var color = Color.pine
    var fill = Color.pineTint
    var isDimmedWhenDisabled = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(color)
            .padding(.horizontal, padding)
            .frame(height: 28)
            .background(fill, in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
            .opacity(isEnabled || !isDimmedWhenDisabled ? (configuration.isPressed ? 0.6 : 1) : 0.45)
    }
}

extension ButtonStyle where Self == TintedButtonStyle {
    static var tinted: TintedButtonStyle { TintedButtonStyle() }
    /// For the less important action, such as Cancel.
    static func gray(_ color: Color = .ink) -> TintedButtonStyle {
        TintedButtonStyle(color: color, fill: .grayFill)
    }
}

/// Copy link and Join as icons, for a row or the Up next card.
struct LinkIcons: View {
    let title: String
    let url: URL
    let isCopied: Bool
    let iconSize: CGFloat
    /// The width of each icon's click area.
    let width: CGFloat
    let copy: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            icon(isCopied ? "checkmark" : "link", "\(isCopied ? "Copied" : "Copy") link for \(title)", copy)
            icon("video", "Join \(title)") { Task { await MeetingLinkOpener().open(url) } }
        }
        .font(.system(size: iconSize))
        .foregroundStyle(.pine)
    }

    private func icon(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: width, height: 34).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
    }
}
