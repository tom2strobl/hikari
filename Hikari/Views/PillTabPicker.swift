import SwiftUI

/// Full-width pill tabs. The system `.tabs` picker sizes its segments to the text and
/// ignores a requested width, which leaves longer German labels cramped.
struct PillTabPicker<Value: Hashable & Identifiable>: View {
    let label: String
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    var badge: (Value) -> Int = { _ in 0 }

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                tab(for: option)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.secondary.opacity(0.12)))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .accessibilityLabel(label)
    }

    private func tab(for option: Value) -> some View {
        let isSelected = option == selection
        let count = badge(option)
        return Button {
            withAnimation(.snappy(duration: 0.25)) { selection = option }
        } label: {
            HStack(spacing: 6) {
                Text(title(option))
                    .lineLimit(1)
                if count > 0 {
                    Text(count, format: .number)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor))
                }
            }
            .font(.body.weight(.medium))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background {
                if isSelected {
                    Capsule()
                        .fill(.background)
                        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title(option))
        .accessibilityValue(count > 0 ? "\(count) laufend" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
