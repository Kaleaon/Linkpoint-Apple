// Linkpoint for iOS — Non-blocking Parcel Media Filter crossing prompt and
// inline consent card used by `WorldViewportHostView` and `ParcelInfoView`.

import SwiftUI

/// Reusable non-blocking consent card presenting the parcel name, media kind,
/// normalized host, and one-tap Allow / Deny / Always Allow / Always Deny actions.
struct ParcelMediaFilterPromptCard: View {
    let prompt: PendingParcelMediaPrompt
    var isInline = false
    var accessibilityPrefix = "parcel_media_filter_prompt"
    let onAction: (ParcelMediaFilterAction) -> Void

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    private var mediaKindTitle: String {
        switch prompt.mediaKind {
        case .audio:
            return L10n.Shell.MediaFilter.mediaKindAudio.localized(in: locale)
        case .video:
            return L10n.Shell.MediaFilter.mediaKindVideo.localized(in: locale)
        case .webPage:
            return L10n.Shell.MediaFilter.mediaKindWebPage.localized(in: locale)
        case .safari:
            return L10n.Shell.MediaFilter.mediaKindSafari.localized(in: locale)
        }
    }

    private var mediaKindSystemImage: String {
        switch prompt.mediaKind {
        case .audio:
            return "music.note"
        case .video:
            return "play.rectangle.fill"
        case .webPage:
            return "globe"
        case .safari:
            return "safari"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: mediaKindSystemImage)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Shell.MediaFilter.promptTitle.key)
                        .linkpointFont(.subheadline, weight: .semibold)
                        .foregroundStyle(.primary)
                    Text(mediaKindTitle)
                        .linkpointFont(.caption, weight: .medium)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            Text(
                L10n.Shell.MediaFilter.promptSubtitle.formatted(
                    in: locale,
                    values: [
                        "parcel": prompt.parcelName,
                        "host": prompt.host,
                    ]
                )
            )
            .linkpointFont(.footnote)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)

            Text(prompt.host)
                .linkpointFont(.caption, weight: .semibold)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityIdentifier("\(accessibilityPrefix)_host")

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        onAction(.allowOnce)
                    } label: {
                        Text(L10n.Shell.MediaFilter.allow.key)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel(
                        L10n.Shell.MediaFilter.allowA11y.formatted(
                            in: locale,
                            values: ["host": prompt.host]
                        )
                    )
                    .accessibilityIdentifier("\(accessibilityPrefix)_allow")

                    Button {
                        onAction(.denyOnce)
                    } label: {
                        Text(L10n.Shell.MediaFilter.deny.key)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(
                        L10n.Shell.MediaFilter.denyA11y.formatted(
                            in: locale,
                            values: ["host": prompt.host]
                        )
                    )
                    .accessibilityIdentifier("\(accessibilityPrefix)_deny")
                }

                HStack(spacing: 8) {
                    Button {
                        onAction(.alwaysAllow)
                    } label: {
                        Text(L10n.Shell.MediaFilter.alwaysAllow.key)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(
                        L10n.Shell.MediaFilter.alwaysAllowA11y.formatted(
                            in: locale,
                            values: ["host": prompt.host]
                        )
                    )
                    .accessibilityIdentifier("\(accessibilityPrefix)_always_allow")

                    Button(role: .destructive) {
                        onAction(.alwaysDeny)
                    } label: {
                        Text(L10n.Shell.MediaFilter.alwaysDeny.key)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(
                        L10n.Shell.MediaFilter.alwaysDenyA11y.formatted(
                            in: locale,
                            values: ["host": prompt.host]
                        )
                    )
                    .accessibilityIdentifier("\(accessibilityPrefix)_always_deny")
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
                .fill(isInline ? theme.scheme.surfaceContainer.color : theme.scheme.surface.color.opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium, style: .continuous)
                .stroke(theme.scheme.outlineVariant.color, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityPrefix)
    }
}
