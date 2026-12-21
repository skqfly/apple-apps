import SwiftUI

// MARK: - Qiye Design Tokens
// Single source of truth shared between SwiftUI views and the Figma design system.

enum QiyeSpacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let compact: CGFloat = 10
    static let md: CGFloat = 12
    static let cardRowV: CGFloat = 13
    static let cardCompactV: CGFloat = 14
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 32

    // Semantic layout aliases
    static let pageHorizontal: CGFloat = lg
    static let pageTop: CGFloat = xs
    static let pageBottom: CGFloat = xxl
    static let sectionGap: CGFloat = lg
    static let sectionInnerGap: CGFloat = md
    static let sectionHeaderGap: CGFloat = compact
    static let quickActionGap: CGFloat = compact
    static let featuredCardPadding: CGFloat = xl
    static let cardHorizontalPadding: CGFloat = lg
    static let photoCardHorizontalPadding: CGFloat = cardCompactV
}

enum QiyeRadius {
    static let miniTile: CGFloat = 7
    static let iconBadge: CGFloat = 10
    static let media: CGFloat = 12
    static let railArt: CGFloat = 12
    static let banner: CGFloat = 14
    static let control: CGFloat = 16
    static let card: CGFloat = 20
    static let featuredCard: CGFloat = 22
    static let hero: CGFloat = 24
    static let sheet: CGFloat = 30
}

enum QiyeSize {
    static let minimumHitSide: CGFloat = 44
    static let floatingControl: CGFloat = 48
    static let quickCreateHeight: CGFloat = 48
    static let directoryRowMinHeight: CGFloat = 56
    static let directoryIconSide: CGFloat = 34
    static let directoryStackCardHeight: CGFloat = 136
    static let heroCardHeight: CGFloat = 236
    static let photoRailTileWidth: CGFloat = 132
    static let photoRailTileHeight: CGFloat = 166
    static let talkThumbnailSide: CGFloat = 58
    static let avatarToolbarSide: CGFloat = 28
    static let maxContentWidth: CGFloat = 760
}

enum QiyeStroke {
    static let hairline: CGFloat = 0.5
    static let mediaBorder: CGFloat = 0.6
    static let cardBorder: CGFloat = 1.0
    static let rexLightBorderAlpha: Double = 0.05
    static let rexDarkBorderAlpha: Double = 0.10
}
