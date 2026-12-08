import SwiftUI

struct AccountProfileView: View {
    let name: String
    let avatarURL: URL?
    var subtitle: String = "@skqfly"

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .title) private var avatarSize: CGFloat = 54

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            avatar
            identity
            Spacer(minLength: 8)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var avatar: some View {
        ZStack {
            if let avatarURL {
                AsyncImage(url: avatarURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    placeholderAvatar
                }
            } else {
                placeholderAvatar
            }
        }
        .frame(width: avatarSize, height: avatarSize)
        .clipShape(Circle())
        .overlay {
            Circle()
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08), lineWidth: 0.5)
        }
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.06), radius: 5, y: 2)
        .accessibilityHidden(true)
    }

    private var placeholderAvatar: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.blue.opacity(0.85), Color.blue],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "person.fill")
                .font(.system(size: avatarSize * 0.44, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name.isEmpty ? "skqfly" : name)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
}
