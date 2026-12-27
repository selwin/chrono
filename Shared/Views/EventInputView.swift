import SwiftUI

/// A field for describing a meeting in one line, with what chrono understood under it.
struct EventInputView: View {
    @Bindable var viewModel: NewMeetingViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(
                "Describe a meeting", text: $viewModel.line,
                prompt: Text("Sync with budi@example.com next thursday at 14:00")
            )
            .textFieldStyle(.roundedBorder)
            // Keeps its height while empty, so the list doesn't jump.
            Text(viewModel.preview?.previewText() ?? " ")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityHidden(viewModel.preview == nil)
        }
        .padding()
        .task(id: viewModel.line) { await viewModel.updatePreview() }
    }
}
