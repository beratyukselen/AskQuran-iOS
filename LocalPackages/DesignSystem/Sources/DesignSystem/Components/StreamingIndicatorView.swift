import SwiftUI

/// Subtle streaming indicator shown while grounded verse responses stream in via SSE.
/// Respects `@Environment(\.accessibilityReduceMotion)` by disabling pulse motion when requested.
public struct StreamingIndicatorView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeDot = 0

    private let statusText: String?

    public init(statusText: String? = nil) {
        self.statusText = statusText
    }

    public var body: some View {
        HStack(spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.xxs) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(AppColors.accent)
                        .frame(width: 6, height: 6)
                        .opacity(dotOpacity(for: index))
                        .scaleEffect(dotScale(for: index))
                }
            }
            .accessibilityHidden(true)

            if let statusText, !statusText.isEmpty {
                Text(statusText)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
        .padding(.horizontal, AppSpacing.sm)
        .padding(.vertical, AppSpacing.xs)
        .background(AppColors.surface, in: Capsule())
        .task(id: reduceMotion) {
            guard !reduceMotion else {
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.easeInOut(duration: 0.25)) {
                    activeDot = (activeDot + 1) % 3
                }
            }
        }
    }

    private func dotOpacity(for index: Int) -> Double {
        if reduceMotion {
            return 0.75
        }
        return activeDot == index ? 1.0 : 0.3
    }

    private func dotScale(for index: Int) -> CGFloat {
        if reduceMotion {
            return 1.0
        }
        return activeDot == index ? 1.15 : 0.85
    }
}
