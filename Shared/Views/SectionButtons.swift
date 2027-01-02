import SwiftUI

/// The icons that switch between the app's sections.
struct SectionButtons: View {
    @Binding var section: AppSection

    var body: some View {
        VStack(spacing: 4) {
            ForEach(AppSection.allCases, id: \.self, content: button)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }

    private func button(_ choice: AppSection) -> some View {
        let isSelected = choice == section
        return Button {
            section = choice
        } label: {
            Image(systemName: choice.systemImageName(isSelected: isSelected))
                .font(.system(size: 17))
                .foregroundStyle(isSelected ? .pine : .secondaryInk)
                .frame(width: 40, height: 34)
                .background(isSelected ? .selectedRow : .clear, in: .rect(cornerRadius: 9, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(choice.title)
    }
}
