import SwiftUI

/// Downloads again. Its arrow turns meanwhile, and has an exclamation mark after a failure.
struct RefreshButton: View {
    /// What is refreshed, such as "holidays".
    let subject: String
    let isRefreshing: Bool
    /// Such as the countries that the last click couldn't download. Nil if it didn't fail.
    let failureMessage: String?
    let refresh: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: refresh) {
            Image(systemName: failureMessage == nil ? "arrow.clockwise" : "exclamationmark.arrow.circlepath")
                .font(.body.weight(.medium))
                .symbolEffect(.rotate, options: .repeat(.continuous), isActive: isRefreshing && !reduceMotion)
                .opacity(isRefreshing && reduceMotion ? 0.45 : 1)
                .frame(width: 18)
        }
        // Not dimmed, because that would flicker during a quick download.
        .buttonStyle(
            TintedButtonStyle(
                padding: 8, color: failureMessage == nil ? .pine : .problemText, isDimmedWhenDisabled: false)
        )
        .disabled(isRefreshing)
        .accessibilityLabel(isRefreshing ? "Refreshing \(subject)" : "Refresh \(subject)")
        .accessibilityValue(failureMessage ?? "")
        .help(failureMessage.map { "\($0). Click to try again." } ?? "Refresh \(subject)")
    }
}
