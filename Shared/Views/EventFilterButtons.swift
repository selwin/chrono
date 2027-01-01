import SwiftUI

/// Chooses what the list shows. Not a segmented `Picker`, which can't label only the selected choice.
struct EventFilterButtons: View {
    @Binding var filter: EventFilter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(EventFilter.allCases, id: \.self, content: button)
        }
        // Moves the buttons beside the labels. Only here, because the list changes at once.
        .animation(animation, value: filter)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What to show")
    }

    private var animation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.28) }

    private func button(_ choice: EventFilter) -> some View {
        let isSelected = choice == filter
        return Button {
            filter = choice
        } label: {
            HStack(spacing: 0) {
                Image(systemName: isSelected ? "\(choice.systemImageName).fill" : choice.systemImageName)
                    .font(.system(size: 15))
                // Kept at no width rather than removed, so it slides open from the icon.
                Text(choice.label).font(.body.weight(.medium))
                    .padding(.leading, 6)
                    .fixedSize()
                    .frame(width: isSelected ? nil : 0, alignment: .leading)
                    .clipped()
                    .opacity(isSelected ? 1 : 0)
            }
            .foregroundStyle(isSelected ? .pine : .secondaryInk)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(isSelected ? .pineTint : .clear, in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
            // Otherwise the filled icon and the label appear in their final place while the button is still moving.
            .geometryGroup()
            // Repeated, because the animation around the buttons doesn't reach inside the one that was clicked.
            .animation(animation, value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(choice.title)
    }
}
