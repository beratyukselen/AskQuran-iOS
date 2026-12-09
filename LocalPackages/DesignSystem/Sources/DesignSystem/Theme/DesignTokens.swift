import SwiftUI

/// Core 4pt spacing grid tokens used consistently across the UI.
public enum AppSpacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 24
    public static let xl: CGFloat = 32
}

/// Core corner radius tokens for cards, chips, and inputs.
public enum AppRadius {
    public static let sm: CGFloat = 8
    public static let md: CGFloat = 12
    public static let lg: CGFloat = 16
    public static let pill: CGFloat = 999
}

/// Semantic adaptive color tokens supporting Light and Dark appearances.
public enum AppColors {
    public static let accent = Color(red: 0.09, green: 0.43, blue: 0.36)
    public static let accentSoft = Color(red: 0.09, green: 0.43, blue: 0.36).opacity(0.12)
    public static let secondaryAccent = Color(red: 0.72, green: 0.56, blue: 0.28)
    public static let userBubble = Color(red: 0.09, green: 0.43, blue: 0.36)
    public static let userBubbleText = Color.white
    public static let errorTint = Color.red
    public static let errorBackground = Color.red.opacity(0.10)
    public static let primaryText = Color.primary
    public static let secondaryText = Color.secondary

    #if canImport(UIKit)
        public static let background = Color(uiColor: .systemBackground)
        public static let surface = Color(uiColor: .secondarySystemBackground)
        public static let elevatedSurface = Color(uiColor: .tertiarySystemBackground)
        public static let separator = Color(uiColor: .separator)
    #else
        public static let background = Color.clear
        public static let surface = Color.gray.opacity(0.12)
        public static let elevatedSurface = Color.gray.opacity(0.18)
        public static let separator = Color.gray.opacity(0.3)
    #endif
}

/// Dynamic Type–friendly typography tokens.
public enum AppTypography {
    public static let screenTitle = Font.title2.weight(.semibold)
    public static let sectionTitle = Font.headline
    public static let body = Font.body
    public static let verseArabic = Font.title3.weight(.regular)
    public static let verseBody = Font.system(.body, design: .serif)
    public static let citationBadge = Font.caption.weight(.semibold)
    public static let caption = Font.caption
    public static let footnote = Font.footnote
}
