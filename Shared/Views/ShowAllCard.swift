import SwiftUI

/// Everything in a list that the details card cuts short, between a header and a Done button that stay in place.
/// Whoever shows it decides its position and size, so an iPhone app could show it as a sheet.
struct ShowAllCard<Content: View>: View {
    let meetingTitle: String
    let heading: String
    var count: Int?
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 20)
                // macOS extends a scroll view this near the title bar over the header.
                .zIndex(1)
            // As short as its content, which scrolls only when it doesn't fit.
            ViewThatFits(in: .vertical) {
                paddedContent
                FadingScrollView { paddedContent }
            }
            Button("Done", action: close)
                .font(.body.weight(.medium))
                .buttonStyle(.gray())
                .keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 24)
                .padding(.bottom, 18)
        }
        .panel(cornerRadius: 20, whiteOpacity: (0.93, 0.86))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(meetingTitle).font(.subheadline).foregroundStyle(.secondaryInk).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(heading).bold().foregroundStyle(.ink)
                if let count { Text("\(count)").foregroundStyle(.secondaryInk) }
            }
            .font(.title2)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var paddedContent: some View {
        content.font(.body).foregroundStyle(.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 18)
    }
}

/// Fades out at each end that has more to scroll to, so text is never cut in a hard line.
private struct FadingScrollView<Content: View>: View {
    /// From 0 for no fade to 1 for a full one.
    private struct Fades: Equatable {
        var top = 0.0
        var bottom = 1.0
    }

    @ViewBuilder let content: Content
    @State private var fades = Fades()
    private static var topHeight: CGFloat { 12 }
    private static var bottomHeight: CGFloat { 18 }

    var body: some View {
        ScrollView { content }
            .onScrollGeometryChange(for: Fades.self) { geometry in
                let above = geometry.visibleRect.minY
                let below = geometry.contentSize.height - geometry.visibleRect.maxY
                return Fades(
                    top: min(max(above / Self.topHeight, 0), 1), bottom: min(max(below / Self.bottomHeight, 0), 1))
            } action: { _, new in
                fades = new
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [.black.opacity(1 - fades.top), .black], startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: Self.topHeight)
                    Color.black
                    LinearGradient(
                        colors: [.black, .black.opacity(1 - fades.bottom)], startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: Self.bottomHeight)
                }
            }
    }
}
