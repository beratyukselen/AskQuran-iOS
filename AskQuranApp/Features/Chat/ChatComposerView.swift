import DesignSystem
import SwiftUI

/// Bottom chat input composer with auto-growing multi-line text field and send/stop button.
struct ChatComposerView: View {
    @Binding var text: String
    let isStreaming: Bool
    let canSend: Bool
    let onSend: () -> Void
    let onStop: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: AppSpacing.xs) {
            TextField(
                String(localized: "chat.composer.placeholder"),
                text: $text,
                axis: .vertical
            )
            .font(AppTypography.body)
            .lineLimit(1...5)
            .focused($isFocused)
            .submitLabel(.send)
            .onSubmit {
                if canSend {
                    onSend()
                }
            }
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, AppSpacing.xs + 2)
            .background(AppColors.surface, in: RoundedRectangle(cornerRadius: AppRadius.lg))
            .overlay(
                RoundedRectangle(cornerRadius: AppRadius.lg)
                    .strokeBorder(AppColors.separator.opacity(0.35), lineWidth: 0.75)
            )

            actionButton
        }
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, AppSpacing.sm)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if isStreaming {
            Button(action: onStop) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(AppColors.errorTint)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("chat.composer.stop"))
        } else {
            Button {
                isFocused = false
                onSend()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(canSend ? AppColors.accent : AppColors.secondaryText.opacity(0.4))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel(Text("chat.composer.send"))
        }
    }
}
