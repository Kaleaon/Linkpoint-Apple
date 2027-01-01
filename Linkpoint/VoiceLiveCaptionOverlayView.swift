// Linkpoint for iOS — SwiftUI live captions overlay HUD for incoming WebRTC voice.
//
// Mounted in `LinkpointApp` above the bottom safe area whenever in-app on-device
// live captions are enabled and either active or reporting a localized error.
// Respects Dynamic Type (`.linkpointFont`), high-contrast theme tokens,
// reduce-motion (`AccessibilityMotion`), 44 pt minimum touch targets, and
// VoiceOver labels on every control.

#if canImport(AppKit)
    import AppKit
#endif
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Compact HUD overlay displaying speaker-attributed live voice captions and
/// localized error recovery controls.
struct VoiceLiveCaptionOverlayView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointReduceMotion) private var inAppReduceMotion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(VoiceStore.self) private var voiceStore
    @State private var showCopiedConfirmation = false

    private var captionState: VoiceCaptionState {
        voiceStore.voiceCaptionState
    }

    private var shouldDisplay: Bool {
        captionState.enabled && (captionState.active || captionState.error != nil)
    }

    private var effectiveHighContrast: Bool {
        highContrast || theme.highContrast
    }

    private var reduceMotion: Bool {
        inAppReduceMotion || systemReduceMotion
    }

    private var surfaceBackground: Color {
        theme.scrimSurfaceColor(
            theme.scheme.surface,
            opacity: effectiveHighContrast ? 1.0 : 0.94,
            reduceTransparency: reduceTransparency
        )
    }

    private var borderColor: Color {
        effectiveHighContrast
            ? theme.scheme.onSurface.color
            : theme.scheme.outline.color
    }

    var body: some View {
        if shouldDisplay {
            overlayCard
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 0.2),
                    value: captionState.visibleLines(maxLines: 2).map(\.id)
                )
        }
    }

    private var overlayCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            contentBody
        }
        .padding(12)
        .frame(maxWidth: 520, alignment: .leading)
        .background(
            surfaceBackground,
            in: RoundedRectangle(cornerRadius: theme.layout.cornerLarge)
        )
        .overlay {
            RoundedRectangle(cornerRadius: theme.layout.cornerLarge)
                .stroke(borderColor, lineWidth: effectiveHighContrast ? 2 : 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("voice_live_caption_overlay")
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "captions.bubble.fill")
                .foregroundStyle(theme.scheme.primary.color)
                .accessibilityHidden(true)

            Text(
                captionState.activeSpeakerName
                    ?? L10n.Shell.Voice.liveCaptionsTitle.localized(in: locale)
            )
            .linkpointFont(.subheadline, weight: .semibold)
            .foregroundStyle(theme.scheme.onSurface.color)
            .lineLimit(1)
            .accessibilityIdentifier("voice_captions_header_speaker")

            Spacer(minLength: 4)

            if captionState.hasTranscript {
                Button {
                    copyTranscript()
                } label: {
                    Image(systemName: showCopiedConfirmation ? "checkmark" : "doc.on.doc")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(theme.scheme.onSurface.color)
                .accessibilityLabel(L10n.Shell.Voice.liveCaptionsCopyA11y.localized(in: locale))
                .accessibilityIdentifier("voice_captions_overlay_copy_button")
            }

            Button {
                voiceStore.setLiveCaptionsEnabled(false)
            } label: {
                Image(systemName: "xmark")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(theme.scheme.onSurface.color)
            .accessibilityLabel(L10n.Shell.Voice.liveCaptionsHideA11y.localized(in: locale))
            .accessibilityIdentifier("voice_captions_overlay_hide_button")
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        if let error = captionState.error {
            VStack(alignment: .leading, spacing: 8) {
                // Session 2074: first ThemedInline adoption
                // outside AssetUploadViews (census site:
                // VoiceLiveCaptionOverlayView, its only
                // incumbent banner). Warning must stay
                // assertive -- the adoption plan carries
                // the .assertive override a blind swap
                // would lose to polite. Font .footnote
                // passes through (s2071 host font param),
                // colourblind preset rides the host, no
                // bottom action (the settings button below
                // stays a separate sibling), identifier
                // preserved.
                let plan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: error.localizationKey
                        .localized(in: locale),
                    tone: plan.tone,
                    announcementOverride:
                        plan.announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier(
                    "voice_captions_overlay_error")

                if error == .permissionDenied || error == .languageUnavailable {
                    Button {
                        PlatformBridge.openAppSettings()
                    } label: {
                        Label(
                            L10n.Shell.Voice.liveCaptionsOpenSettingsAction.localized(in: locale),
                            systemImage: "gear"
                        )
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Voice.liveCaptionsOpenSettingsAction.localized(in: locale))
                    .accessibilityIdentifier("voice_captions_overlay_open_settings_button")
                }
            }
        } else {
            let lines = captionState.visibleLines(maxLines: 2)
            if lines.isEmpty {
                Text(L10n.Shell.Voice.liveCaptionsListening.localized(in: locale))
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .accessibilityIdentifier("voice_captions_overlay_listening")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(lines) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(line.speakerName):")
                                .linkpointFont(.callout, weight: .semibold)
                                .foregroundStyle(theme.scheme.primary.color)
                            Text(line.text)
                                .linkpointFont(.callout)
                                .foregroundStyle(
                                    line.isFinal
                                        ? theme.scheme.onSurface.color
                                        : theme.scheme.onSurfaceVariant.color
                                )
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("voice_caption_line_\(line.id)")
                    }
                }
                .accessibilityIdentifier("voice_captions_overlay_lines")
            }
        }
    }

    private func copyTranscript() {
        let formatted = captionState.formatTranscript()
        guard !formatted.isEmpty else { return }
        #if canImport(UIKit)
            UIPasteboard.general.string = formatted
        #elseif canImport(AppKit)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(formatted, forType: .string)
        #endif
        showCopiedConfirmation = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            showCopiedConfirmation = false
        }
    }
}
