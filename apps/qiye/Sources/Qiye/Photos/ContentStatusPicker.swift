import SwiftUI

struct ContentStatusPicker: View {
    @Binding var selection: ContentStatusFilter
    var categories: [ContentStatusFilter] = [.published, .unpublished]
    let counts: [ContentStatusFilter: Int]
    var titleOverrides: [ContentStatusFilter: String] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                Button {
                    Haptics.selection()
                    withAnimation(reduceMotion ? nil : CollectionStyle.spring) { selection = status }
                } label: {
                    HStack(spacing: 5) {
                        Text(titleOverrides[status] ?? status.title)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                        Text("\(counts[status, default: 0])")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .opacity(selected ? 0.88 : 0.62)
                    }
                    .padding(.horizontal, 4)
                }
                .nativeFilterCapsuleStyle(isSelected: selected)
                .frame(minHeight: ButtonMetrics.minimumHitSide)
                .accessibilityLabel("\(titleOverrides[status] ?? status.title)，\(counts[status, default: 0]) 项")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("content-status-\(status.rawValue)")
            }
            Spacer(minLength: 0)
        }
    }
}
