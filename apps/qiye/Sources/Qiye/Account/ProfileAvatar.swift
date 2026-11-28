import SwiftUI

/// Compact avatar badge for the Home navigation bar leading slot.
/// Displays the GitHub avatar when signed in, or the warm brand mark when signed out.
struct ProfileAvatar: View {
    let isSignedIn: Bool
    let avatarURL: URL?
    private let size: CGFloat = 32
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        avatar
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                        lineWidth: 0.8
                    )
            }
            .frame(minWidth: 36, minHeight: 36)
            .contentShape(Circle())
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var avatar: some View {
        if isSignedIn, let avatarURL {
            AsyncImage(url: avatarURL) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    brandBadge
                }
            }
        } else {
            brandBadge
        }
    }

    private var brandBadge: some View {
        ZStack {
            Color(red: 0.953, green: 0.937, blue: 0.918)
            Image(systemName: isSignedIn ? "person.crop.circle.fill" : "diamond.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(red: 0.14, green: 0.13, blue: 0.12))
        }
    }
}
