// ChatAutoReplaceUndoBanner.swift — Accessible transient one-tap Undo banner
// displayed above chat composers immediately after a live auto-replace edit.

#if canImport(SwiftUI)
    import SwiftUI

    /// Compact transient banner announcing a live auto-replace expansion via
    /// `.linkpointPoliteStatus` with a `>= 44 pt` one-tap Undo action.
    struct ChatAutoReplaceUndoBanner: View {
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.locale) private var locale

        let edit: AutoReplaceEdit
        let onUndo: () -> Void

        private var summaryText: String {
            L10n.Shell.AutoReplace.bannerSummary.formatted(
                in: locale,
                values: [
                    "keyword": edit.originalKeyword,
                    "replacement": edit.replacementText,
                ]
            )
        }

        var body: some View {
            let scheme = theme.scheme
            HStack(spacing: 8) {
                Text(summaryText)
                    .linkpointFont(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(scheme.onSecondaryContainer.color)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onUndo) {
                    Label(L10n.Shell.AutoReplace.undo.key, systemImage: "arrow.uturn.backward")
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(scheme.primary.color)
                        .padding(.horizontal, 10)
                        .frame(
                            minWidth: AccessibleControlsDefaults.minControlRowHeight,
                            minHeight: AccessibleControlsDefaults.minControlRowHeight
                        )
                }
                .buttonStyle(.linkpointFocusable)
                .accessibilityIdentifier("chat_autoreplace_undo_button")
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .background(
                scheme.secondaryContainer.color,
                in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
            )
            .overlay(
                RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                    .stroke(scheme.outlineVariant.color, lineWidth: 1)
            )
            .linkpointPoliteStatus(summaryText)
            .accessibilityIdentifier("chat_autoreplace_undo_banner")
        }
    }
#endif
