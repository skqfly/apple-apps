import SwiftUI

enum CollectionStyle {
    static let spring = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.22)
    static let press = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.16)
}

struct CollectionPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1) : 0.35)
            .animation(reduceMotion ? nil : CollectionStyle.press, value: configuration.isPressed)
    }
}

struct CollectionFilterBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            if #available(iOS 26, *) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) { content }
                        .padding(.horizontal, AppPageLayout.horizontalInset)
                        .padding(.vertical, 6)
                }
            } else {
                HStack(spacing: 8) { content }
                    .padding(.horizontal, AppPageLayout.horizontalInset)
                    .padding(.vertical, 6)
            }
        }
    }
}

struct CollectionFilterChip: View {
    let title: String
    let isSelected: Bool
    let select: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : CollectionStyle.spring) { select() }
            Haptics.selection()
        } label: {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.adaptiveOnAccent(colorScheme) : Color.primary)
                .padding(.horizontal, 4)
        }
        .nativeFilterCapsuleStyle(isSelected: isSelected)
        .frame(minHeight: 36)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Uses the existing bundled photograph previews, including when offline.
struct CollectionArtwork: View {
    let name: String

    var body: some View {
        GeometryReader { geometry in
            if let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "PhotoPreviews")
                ?? Bundle.main.url(forResource: name, withExtension: "jpg") {
                LocalPhotoImage(url: url)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            } else {
                Image("HomeCover").resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
            }
        }
        .accessibilityHidden(true)
    }
}

struct CollectionSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(prompt, text: $text).textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Label("清除搜索", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: ButtonMetrics.minimumHitSide, minHeight: ButtonMetrics.minimumHitSide)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CollectionPressStyle())
            }
        }
        .font(.subheadline)
        .frame(minHeight: ButtonMetrics.minimumHitSide)
        .padding(.leading, 14)
        .padding(.trailing, text.isEmpty ? 14 : 0)
        .collectionSurface(radius: 16)
    }
}

private struct CollectionSurfaceModifier: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let sheen = LinearGradient(
            colors: [
                colorScheme == .dark
                    ? Color.white.opacity(0.05)
                    : Color(red: 0.88, green: 0.93, blue: 1.0).opacity(0.55),
                .clear
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        content
            .background {
                shape.fill(Color.appSurface)
                    .overlay {
                        shape.fill(sheen).allowsHitTesting(false)
                    }
            }
            .overlay {
                shape
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.05),
                        lineWidth: QiyeStroke.cardBorder
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: colorScheme == .dark ? Color.black.opacity(0.22) : Color.black.opacity(0.045),
                radius: 12, y: 4
            )
    }
}

extension View {
    @ViewBuilder
    func collectionZoomSource(id: String, namespace: Namespace.ID) -> some View {
        if #available(iOS 18, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else { self }
    }

    @ViewBuilder
    func collectionZoomDestination(id: String, namespace: Namespace.ID, enabled: Bool = true) -> some View {
        if #available(iOS 18, *), enabled {
            environment(\.usesCollectionZoom, true)
                .navigationTransition(.zoom(sourceID: id, in: namespace))
        } else { self }
    }

    func collectionSurface(radius: CGFloat = QiyeRadius.card) -> some View {
        modifier(CollectionSurfaceModifier(radius: radius))
    }
}

extension EnvironmentValues {
    @Entry var usesCollectionZoom = false
}

enum AppPageLayout {
    static let horizontalInset: CGFloat = QiyeSpacing.pageHorizontal
    static let topInset: CGFloat = QiyeSpacing.pageTop
}

extension View {
    /// Keep the accessible navigation title while placing the visible label on the leading edge.
    func appNavigationTitle(
        _ title: String,
        leadingCloseLabel: String = "关闭",
        leadingCloseDisabled: Bool = false,
        onLeadingClose: (() -> Void)? = nil
    ) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onLeadingClose {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: onLeadingClose) {
                            ToolbarActionIcon(leadingCloseLabel, systemImage: "xmark")
                        }
                        .disabled(leadingCloseDisabled)
                    }
                }

                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .topBarLeading) {
                        AppNavigationHeading(title: title)
                    }
                    .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarLeading) {
                        AppNavigationHeading(title: title)
                    }
                }

                ToolbarItem(placement: .principal) {
                    Color.clear.frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
            }
    }

    func appContentTitle() -> some View {
        font(.title2.weight(.semibold))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}


private struct AppNavigationHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.headline.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("app-nav-heading")
    }
}


/// These pins affect only the order of this device's lists.
struct LocalContentPins: RawRepresentable {
    private var ids: [String] = []

    init() {}

    init(rawValue: String) {
        ids = (try? JSONDecoder().decode([String].self, from: Data(rawValue.utf8))) ?? []
    }

    var rawValue: String {
        (try? JSONEncoder().encode(ids)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    func contains(_ id: String) -> Bool { ids.contains(id) }

    mutating func toggle(_ id: String) {
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
        } else {
            ids.insert(id, at: 0)
        }
    }

    func arranging<Item>(_ items: [Item], by id: KeyPath<Item, String>) -> [Item] {
        guard !ids.isEmpty else { return items }
        let pinned = Set(ids)
        let visiblePins = items.filter { pinned.contains($0[keyPath: id]) }
        return ids.compactMap { key in visiblePins.first { $0[keyPath: id] == key } }
            + items.filter { !pinned.contains($0[keyPath: id]) }
    }
}

struct ContentPinIndicator: View {
    var body: some View {
        Image(systemName: "pin.fill")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityLabel("已置顶")
    }
}
