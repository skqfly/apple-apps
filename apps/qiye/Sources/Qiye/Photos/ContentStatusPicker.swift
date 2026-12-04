import SwiftUI

struct ContentStatusPicker: View {
    @Binding var selection: ContentStatusFilter
    var categories: [ContentStatusFilter] = [.published, .unpublished]
    let counts: [ContentStatusFilter: Int]
    var titleOverrides: [ContentStatusFilter: String] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if #available(iOS 26, *) {
                GlassEffectContainer(spacing: 8) {
                    pillsRow
                }
            } else {
                pillsRow
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("content-status-picker")
    }

    private var pillsRow: some View {
        HStack(spacing: 8) {
            ForEach(categories) { status in
                let selected = selection == status
                let title = titleOverrides[status] ?? status.title
                let count = counts[status, default: 0]
                Button {
                    Haptics.selection()
                    withAnimation(MotionTokens.shared.listAnimation(reduceMotion: reduceMotion)) { selection = status }
                } label: {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                        Text("\(count)")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .opacity(selected ? 0.78 : 0.62)
                    }
                    .foregroundStyle(selected ? Color.adaptiveOnAccent(colorScheme) : Color.primary)
                    .padding(.horizontal, 4)
                }
                .nativeFilterCapsuleStyle(isSelected: selected)
                .frame(minHeight: ButtonMetrics.minimumHitSide)
                .accessibilityLabel("\(title)，\(count) 项")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("content-status-\(status.rawValue)")
            }
            Spacer(minLength: 0)
        }
    }
}
