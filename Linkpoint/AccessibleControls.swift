// Linkpoint for iOS — accessible form controls + live regions
// (mirror cycle 90, PR #12).
//
// The iOS translation of Linkpoint-Android merge 6f17fea9
// ("feat(a11y): add accessible form controls and live-region
// semantics across Compose UI", PR #12, merged 2026-12-03T03:27:03Z;
// 19 files, +1815/−651): the trunk's NEW
// ui/components/AccessibleControls.kt (651 lines) + its test
// (AccessibleControlsTest.kt, 271 lines) + the LoginScreen /
// ChatScreen / TeleportModalSheet / LinkpointLoadingState
// migrations, re-expressed in iOS parameters — never a copy of
// Compose APIs. WCAG 2.2 governs (SC 4.1.2, 1.3.1, 3.3.2, 4.1.3,
// 3.3.1, 1.4.1, 1.4.3, 1.4.11).
//
// iOS parameters honoured (decisions D90.1–D90.10 — see
// docs/A11Y-FORM-CONTROLS-IOS.md):
// - D90.1: 44pt touch-target floor (HIG minimum), NOT Android's
//   48dp — the trunk's MIN_CONTROL_ROW_HEIGHT is a translation,
//   recorded, never carried.
// - D90.2: iOS has no LiveRegionMode. Polite vs assertive is a
//   call-site convention pinned here: both post a VoiceOver
//   `.announcement`; assertive posts immediately on the state
//   change (nothing polite is queued ahead of it — polite
//   announcements go through the coalescer), polite posts through
//   the same path. TODO(first-VoiceOver-leg): verify VoiceOver
//   speaks the assertive-first ordering on a real device.
// - D90.3: slider value formats mirror the trunk's exactly
//   ("75%", "15°", "256 MB", "64.0 mm", "4.5 m", "1.25x",
//   integer) — same rounding, same en-US formatting.
// - D90.4: the chat coalescer is a pure model over
//   AccessibleChatEntry. Originally landed before the full chat
//   transcript UI (`ChatScreenView` / `WorldChatBar`) — wiring
//   it to a live transcript is O90.1, spec-only.
// - D90.5: teleport milestone thresholds [15, 40, 65, 90] +
//   labels Resolve / Contact / Prepare / Arrive are the trunk's
//   TELEPORT_MILESTONES, verbatim; the resolver is transliterated
//   verbatim (including the active-index rule).
// - D90.6: milestone colours reuse the iOS ColorContrast (already
//   a bit-for-bit transliteration of Android's ColorContrast.kt) —
//   the 612-combination check is RE-MEASURED on iOS schemes in
//   vectors.py R18 (all 51 palettes × 12 packs), never carried from
//   the trunk's claim.
// - D90.7: the trunk's "zero raw control calls" test has no iOS
//   analogue as a ban — native Toggle / Slider / Stepper ARE the
//   accessible controls on iOS. The iOS rule is: every control in
//   a settings surface goes through the Accessible* rows below or
//   carries an explicit label + the 44pt floor.
// - D90.8: worldTextInputFocus (WASD / Space / E / C cleanup) has
//   no iOS analogue — iOS has no keyboard-driven 3D movement.
//   The translation is focus-clear on submit (LoginView
//   .attemptLogin already nils focusedField; the chat bar
//   clears focus on send).
// - D90.9: the trunk's "Save password (encrypted)" checkbox has
//   no iOS host — iOS stores no password (LoginView
//   .applyJoinPrefill); only Remember-name maps. The "Clear saved"
//   button likewise has no iOS host.
// - D90.10: LinkpointRGB carries no alpha, so the trunk's
//   `surfaceVariant.copy(alpha = 0.5f)` item background is the
//   opaque composite: itemBackground == effectiveBackground when
//   reached (alpha 0.5 of surfaceVariant over surface IS that
//   blend), surface when not. The contrast math the trunk runs
//   against effectiveBg is unchanged.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here — the
// first-Xcode-build pass confirms the file and the view wiring.
// No live VoiceOver leg — Joe-gated.

import Foundation
#if canImport(SwiftUI)
    import SwiftUI
#endif
#if canImport(UIKit)
    import UIKit
#elseif canImport(SwiftUI)
    import SwiftUI
#endif

/// The announcement priority a call site expresses.
/// `.polite` queues behind ongoing VoiceOver speech
/// (`NSAttributedString.Key.accessibilitySpeechQueueAnnouncement = true`);
/// `.assertive` interrupts ongoing speech immediately (`false`).
enum LinkpointAnnouncementPriority: Equatable {
    case polite
    case assertive
}

/// Semantic tone for `AccessibleStatusBanner`, pairing non-colour iconography
/// with polite or assertive VoiceOver live-region routing.
enum AccessibleStatusBannerRole: CaseIterable, Equatable {
    /// Non-urgent status, confirmation, or informational notice (`.polite`).
    case status
    /// Conflict or warning requiring immediate attention (`.assertive`).
    case warning
    /// Failure or validation error requiring immediate attention (`.assertive`).
    case error

    var priority: LinkpointAnnouncementPriority {
        switch self {
        case .status: return .polite
        case .warning, .error: return .assertive
        }
    }

    var iconName: String {
        switch self {
        case .status: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "exclamationmark.octagon.fill"
        }
    }
}

/// Pure-Swift announcement payload describing a normalized VoiceOver
/// announcement, whether it should queue behind ongoing speech, and its
/// optional canonical BCP-47 speech language tag (WCAG 2.2 SC 3.1.1 / 4.1.3).
struct AccessibilityAnnouncementPayload: Equatable {
    let text: String
    let priority: LinkpointAnnouncementPriority
    let queueBehindSpeech: Bool
    let speechLanguageTag: String?

    init(
        text: String,
        priority: LinkpointAnnouncementPriority,
        queueBehindSpeech: Bool,
        speechLanguageTag: String? = nil
    ) {
        self.text = text
        self.priority = priority
        self.queueBehindSpeech = queueBehindSpeech
        self.speechLanguageTag = speechLanguageTag
    }
}

/// Result of evaluating a throttled multi-step progress announcement.
/// When `announcement` is non-nil, the caller should post it politely
/// and store `nextBucket` for subsequent progress updates.
struct ProgressAnnouncementResolution: Equatable {
    let announcement: String?
    let nextBucket: Int?
}

/// The domain value units a labeled slider announces, mirroring
/// the trunk's SliderValueUnit one-to-one (same order, same
/// formats — D90.3).
enum SliderValueUnit {
    case percent
    case degrees
    case megabytes
    case millimeters
    case meters
    case multiplier
    case integer
    case seconds
}

/// Semantic tone for a non-colour status badge (mirror cycle 477,
/// Android PR #182 `StatusBadgeTone`, same order). Tone is never
/// the only signal: the badge always carries text (and usually an
/// icon), per WCAG 2.2 SC 1.4.1.
enum StatusBadgeTone: CaseIterable, Equatable {
    case neutral
    case primary
    case positive
    case warning
    case error

    /// SF Symbol pairing each tone with a non-colour cue.
    var systemImage: String {
        switch self {
        case .neutral: return "info.circle"
        case .primary: return "circle.fill"
        case .positive: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }
}

/// Contrast-verified colours for `AccessibleStatusBadge` — the
/// trunk's `StatusBadgeColors`, in LinkpointRGB. Unguarded (unlike
/// the cycle-90 milestone colours) because Theme.swift/Palettes.swift
/// are in the SwiftPM target, so the 952-combination contrast test
/// actually runs under `swift test` on macOS.
struct StatusBadgeColors {
    let effectiveBackground: LinkpointRGB
    /// Opaque composite actually painted (LinkpointRGB has no
    /// alpha — D90.10): identical to `effectiveBackground`.
    let containerColor: LinkpointRGB
    let borderColor: LinkpointRGB
    let iconTint: LinkpointRGB
    let textTint: LinkpointRGB
}

/// Android `ThemedInlineStatusBanner`
/// (ui/components/ThemedInlineStatusBanner.kt, read live
/// @da2a28ad): the shared inline status banner's tone
/// colours, card-style routing and live-region default,
/// as a pure iOS policy. The host view resolves the
/// container source through the live scheme
/// (`subtleContainerTint(tone:)` for the tint arms,
/// `surfaceContainerLow` for the flat arm), strokes the
/// border only when non-nil, and keeps its own 44 pt
/// touch targets / safe-area geometry -- this policy
/// never sizes a control. VoiceOver routing reuses
/// `LinkpointAnnouncementPriority`: error interrupts
/// (assertive), every other tone queues (polite), and
/// an explicit caller priority always wins, matching
/// Android's `liveRegionMode` default + override.
enum ThemedInlineStatusBannerPolicy {
    /// Which scheme container the host paints.
    enum ContainerSource: Equatable {
        case subtleErrorTint
        case subtlePrimaryTint
        case surfaceContainerLow
    }

    /// Which look shape the host clips to: Android
    /// `look.cardShape` for the rule card, else
    /// `look.tileShape`.
    enum ShapeSource: Equatable {
        case cardShape
        case tileShape
    }

    struct Colors: Equatable {
        let containerSource: ContainerSource
        let borderColor: LinkpointRGB
        let contentColor: LinkpointRGB
    }

    struct Style: Equatable {
        let role: TonalSurfaceBorderSuppressionPolicy
            .SurfaceRole
        let shapeSource: ShapeSource
        let containerSource: ContainerSource
        /// Nil only for the tonal card at standard
        /// contrast (Android border suppression arm);
        /// high contrast always restores the border.
        let borderColor: LinkpointRGB?
        let contentColor: LinkpointRGB
        let iconTint: LinkpointRGB
    }

    struct Layout: Equatable {
        let horizontalPaddingPt: Double
        let verticalPaddingPt: Double
        let rowSpacingPt: Double
        let iconSizePt: Double
        let showsIcon: Bool
    }

    /// Android `resolveThemedInlineStatusBannerColors`,
    /// verbatim tone table. `warn`/`ok` are the theme's
    /// extra tokens, never scheme slots.
    static func resolveColors(
        tone: StatusBadgeTone,
        error: LinkpointRGB,
        warn: LinkpointRGB,
        ok: LinkpointRGB,
        primary: LinkpointRGB,
        outlineVariant: LinkpointRGB,
        onSurface: LinkpointRGB,
        onSurfaceVariant: LinkpointRGB
    ) -> Colors {
        switch tone {
        case .error:
            return Colors(
                containerSource: .subtleErrorTint,
                borderColor: error,
                contentColor: error)
        case .warning:
            return Colors(
                containerSource: .surfaceContainerLow,
                borderColor: warn,
                contentColor: onSurface)
        case .positive:
            return Colors(
                containerSource: .surfaceContainerLow,
                borderColor: ok,
                contentColor: onSurface)
        case .primary:
            return Colors(
                containerSource: .subtlePrimaryTint,
                borderColor: primary,
                contentColor: primary)
        case .neutral:
            return Colors(
                containerSource: .surfaceContainerLow,
                borderColor: outlineVariant,
                contentColor: onSurfaceVariant)
        }
    }

    /// Android `resolveThemedInlineStatusBannerStyle`:
    /// rule card routes to the card role + card shape,
    /// every other card to tile; tonal at standard
    /// contrast drops the border; warning/positive icon
    /// tint is the extra token, else the content colour.
    static func resolveStyle(
        tone: StatusBadgeTone,
        card: CardStyle,
        highContrast: Bool,
        error: LinkpointRGB,
        warn: LinkpointRGB,
        ok: LinkpointRGB,
        primary: LinkpointRGB,
        outlineVariant: LinkpointRGB,
        onSurface: LinkpointRGB,
        onSurfaceVariant: LinkpointRGB,
        colourblindPreset:
            AccessibilityColourblindPreset = .off
    ) -> Style {
        // Session 2071: colourblind-preset parity with
        // AccessibleStatusBanner, whose foreground rides
        // theme.statusColor(colourblindPreset:). The
        // preset accent replaces the error/warn/ok
        // token everywhere that token appears (border,
        // error content, warning/positive icon tint);
        // warning/positive content stays onSurface and
        // primary/neutral are untouched. Preset .off
        // resolves nil and keeps the Android table
        // verbatim.
        let errorAccent = AccessibilityCueColors
            .statusRGB(
                for: .error, preset: colourblindPreset)
            ?? error
        let warnAccent = AccessibilityCueColors
            .statusRGB(
                for: .warning, preset: colourblindPreset)
            ?? warn
        let okAccent = AccessibilityCueColors
            .statusRGB(
                for: .positive, preset: colourblindPreset)
            ?? ok
        let colors = resolveColors(
            tone: tone, error: errorAccent,
            warn: warnAccent, ok: okAccent,
            primary: primary,
            outlineVariant: outlineVariant,
            onSurface: onSurface,
            onSurfaceVariant: onSurfaceVariant)
        let iconTint: LinkpointRGB
        switch tone {
        case .warning: iconTint = warnAccent
        case .positive: iconTint = okAccent
        case .neutral, .primary, .error:
            iconTint = colors.contentColor
        }
        let isRuleCard = card == .rule
        let borderColor: LinkpointRGB? =
            card == .tonal && !highContrast
            ? nil : colors.borderColor
        return Style(
            role: isRuleCard ? .card : .tile,
            shapeSource: isRuleCard
                ? .cardShape : .tileShape,
            containerSource: colors.containerSource,
            borderColor: borderColor,
            contentColor: colors.contentColor,
            iconTint: iconTint)
    }

    /// Android live-region default: assertive for error,
    /// polite otherwise; explicit override wins.
    static func announcementPriority(
        tone: StatusBadgeTone,
        override: LinkpointAnnouncementPriority? = nil
    ) -> LinkpointAnnouncementPriority {
        if let override { return override }
        return tone == .error ? .assertive : .polite
    }

    /// Adoption table for migrating an
    /// `AccessibleStatusBanner` call site (mirror cycle
    /// 1147 spec): status maps to neutral, never
    /// positive -- positive is only for a genuine
    /// success confirmation, not a mechanical mapping.
    static func adoptionTone(
        for role: AccessibleStatusBannerRole
    ) -> StatusBadgeTone {
        switch role {
        case .status: return .neutral
        case .warning: return .warning
        case .error: return .error
        }
    }

    /// The override an adopting call site must pass so
    /// VoiceOver priority is preserved: the incumbent
    /// banner announces warning assertively, while this
    /// banner's tone default is polite for warning, so
    /// warning requires an explicit assertive override.
    /// Error (assertive) and status (polite) already
    /// match their tone defaults and need none.
    static func adoptionAnnouncementOverride(
        for role: AccessibleStatusBannerRole
    ) -> LinkpointAnnouncementPriority? {
        role == .warning ? .assertive : nil
    }

    /// One adopting call site's resolved plan: tone and
    /// announcement override from the adoption table,
    /// the resulting VoiceOver priority, and whether
    /// the host must use its bottom-action form. A
    /// bottom action is only claimed when the caller
    /// actually has one, so a banner without an action
    /// keeps the empty-action layout instead of paying
    /// bottom-action spacing for an empty slot.
    struct AdoptionPlan: Equatable {
        let tone: StatusBadgeTone
        let announcementOverride:
            LinkpointAnnouncementPriority?
        let priority: LinkpointAnnouncementPriority
        let hasBottomAction: Bool
    }

    static func adoptionPlan(
        for role: AccessibleStatusBannerRole,
        hasBottomAction: Bool
    ) -> AdoptionPlan {
        let tone = adoptionTone(for: role)
        let override =
            adoptionAnnouncementOverride(for: role)
        return AdoptionPlan(
            tone: tone,
            announcementOverride: override,
            priority: announcementPriority(
                tone: tone, override: override),
            hasBottomAction: hasBottomAction)
    }

    /// Spoken text parity with `AccessibleStatusBanner`:
    /// a caller-supplied announcement wins over the
    /// visible message; a blank announcement falls back
    /// to the message instead of speaking nothing.
    static func spokenText(
        message: String, announcement: String?
    ) -> String {
        let trimmed = announcement?
            .trimmingCharacters(
                in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? message : trimmed
    }

    private static func sanitised(_ value: Double) -> Double {
        value.isFinite ? max(value, 0) : 0
    }

    /// iOS shape translation: Android `look.cardShape`
    /// rides the pack's medium corner, `look.tileShape`
    /// its small corner (LayoutPack has no shape
    /// tokens); garbage corners sanitise to 0.
    static func cornerRadiusPt(
        shapeSource: ShapeSource,
        cornerSmallPt: Double,
        cornerMediumPt: Double
    ) -> Double {
        sanitised(
            shapeSource == .cardShape
                ? cornerMediumPt : cornerSmallPt)
    }

    /// Android banner geometry: horizontal padding is
    /// the density screen padding, row/column spacing
    /// the density list spacing, vertical padding 6 pt
    /// only when a trailing action rides alone (no
    /// bottom action), else 10 pt; icon 18 pt when
    /// present. Garbage density inputs sanitise to 0;
    /// the host's safe-area insets stay outside this.
    static func layout(
        hasTrailingAction: Bool,
        hasBottomAction: Bool,
        hasIcon: Bool,
        screenPaddingPt: Double,
        listSpacingPt: Double
    ) -> Layout {
        Layout(
            horizontalPaddingPt: sanitised(screenPaddingPt),
            verticalPaddingPt: hasTrailingAction
                && !hasBottomAction ? 6 : 10,
            rowSpacingPt: sanitised(listSpacingPt),
            iconSizePt: 18,
            showsIcon: hasIcon)
    }
}

/// Programmatic name + state for a status indicator — the iOS
/// translation of Android's contentDescription + stateDescription
/// pair (WCAG 2.2 SC 4.1.2): `label` feeds `.accessibilityLabel`,
/// `value` feeds `.accessibilityValue`. A blank label stays nil so
/// VoiceOver never gets an empty stop; the state is always spoken.
struct StatusSemantics: Equatable {
    let label: String?
    let value: String
}

#if canImport(SwiftUI)
    /// Contrast-verified foreground, icon, and border colours for a
    /// teleport milestone card — the trunk's MilestoneAccessibleColors,
    /// in LinkpointRGB.
    struct MilestoneAccessibleColors {
        let effectiveBackground: LinkpointRGB
        let itemBackground: LinkpointRGB
        let borderColor: LinkpointRGB
        let iconTint: LinkpointRGB
        let textTint: LinkpointRGB
    }
#endif

/// Pure, testable formatting, semantics, live-region coalescing,
/// and contrast helpers for Linkpoint's accessible form controls
/// and dynamic status surfaces — the trunk's
/// AccessibleControlsDefaults, in iOS parameters.
enum AccessibleControlsDefaults {
    /// The iOS touch-target floor: 44pt (HIG minimum) — D90.1,
    /// NOT the trunk's 48dp.
    static let minControlRowHeight: CGFloat = 44

    /// Resolves an optional caller-supplied minimum control height against
    /// the 44pt HIG floor (`minControlRowHeight`), ignoring `nil` or
    /// non-finite values.
    static func resolvedControlMinHeight(_ requested: CGFloat?) -> CGFloat {
        guard let requested, requested.isFinite else {
            return minControlRowHeight
        }
        return max(requested, minControlRowHeight)
    }

    /// The chat announcement throttle window, milliseconds — the
    /// trunk's CHAT_ANNOUNCE_THROTTLE_MS, unchanged.
    static let chatAnnounceThrottleMs: Int64 = 1_500

    /// Group-chat coalesced announcement formatting backed by
    /// `LiveRegionsPanelFocusPolicy`.
    static func formatCoalescedGroupChatAnnouncement(
        entries: [GroupChatEntry],
        groupNames: [UUID: String] = [:]
    ) -> String {
        LiveRegionsPanelFocusPolicy.formatCoalescedGroupChatAnnouncement(
            entries: entries,
            groupNames: groupNames
        )
    }

    /// Transition-keyed polite announcement filter backed by
    /// `LiveRegionsPanelFocusPolicy`.
    static func transitionPoliteAnnouncement(_ announcement: String) -> String? {
        LiveRegionsPanelFocusPolicy.transitionAnnouncement(announcement)
    }

    /// "75%" — `normalizedValue` is 0...1, like the trunk's
    /// PERCENT (which formats a normalized float, not a domain
    /// value).
    /// Saturating rounded conversion for display formatters:
    /// a persisted or server-supplied NaN/inf/extreme slider
    /// value must not trap `Int(_:)` while VoiceOver reads it.
    /// NaN reads as 0; finite in-range rounding is unchanged.
    static func saturatingRoundedInt(_ value: Double) -> Int {
        if value.isNaN { return 0 }
        if value >= Double(Int.max) { return Int.max }
        if value <= Double(Int.min) { return Int.min }
        return Int(value.rounded())
    }

    static func formatPercent(_ normalizedValue: Float) -> String {
        "\(saturatingRoundedInt(Double(normalizedValue * 100)))%"
    }

    /// "15°" / "-28°".
    static func formatDegrees(_ degrees: Float) -> String {
        "\(saturatingRoundedInt(Double(degrees)))°"
    }

    /// "256 MB".
    static func formatMegabytes(_ megabytes: Float) -> String {
        "\(saturatingRoundedInt(Double(megabytes))) MB"
    }

    /// "64.0 mm" (en-US, one decimal — the trunk's Locale.US).
    static func formatMillimeters(_ millimeters: Float) -> String {
        String(format: "%.1f mm", locale: Locale(identifier: "en_US"), millimeters)
    }

    /// "4.5 m" (en-US, one decimal).
    static func formatMeters(_ meters: Float) -> String {
        String(format: "%.1f m", locale: Locale(identifier: "en_US"), meters)
    }

    /// "1.25x" (en-US, two decimals).
    static func formatMultiplier(_ multiplier: Float) -> String {
        String(format: "%.2fx", locale: Locale(identifier: "en_US"), multiplier)
    }

    /// "120000" — the raw integer, never grouped.
    static func formatInteger(_ value: Float) -> String {
        "\(saturatingRoundedInt(Double(value)))"
    }

    /// "1.5 s" (en-US, one decimal).
    static func formatSeconds(_ seconds: Float) -> String {
        String(format: "%.1f s", locale: Locale(identifier: "en_US"), seconds)
    }

    /// The domain-formatted value for a slider, by unit — the
    /// trunk's formatSliderValue, verbatim.
    static func formatSliderValue(_ value: Float, unit: SliderValueUnit) -> String {
        switch unit {
        case .percent: return formatPercent(value)
        case .degrees: return formatDegrees(value)
        case .megabytes: return formatMegabytes(value)
        case .millimeters: return formatMillimeters(value)
        case .meters: return formatMeters(value)
        case .multiplier: return formatMultiplier(value)
        case .integer: return formatInteger(value)
        case .seconds: return formatSeconds(value)
        }
    }

    /// Focus handling when a slider's numeric editor
    /// closes (session 2004, Android `2f76d674`): removing
    /// the focused editor can hand focus to another text
    /// field, which would keep `textInputFocused` stuck
    /// true after IME Done. Returning focus to the
    /// non-text value chip deterministically blurs any
    /// text field that grabbed it; clearing focus is only
    /// the fallback when the chip cannot take focus.
    /// iOS has no numeric-editor host yet
    /// (`AccessibleLabeledSlider` shows a read-only value),
    /// so this is the verdict seam its host will consume:
    /// `@FocusState` for the editor, a focusable value
    /// chip as the return target. UNVERIFIED-ON-APPLE.
    enum SliderNumericEditorFocusPolicy {
        enum EditorCloseFocusAction: Equatable {
            case none
            case returnFocusToValueChip
            case clearFocus
        }

        enum CommitStep: Equatable {
            case closeEditor
            case clearFocus
            case commitParsedValue
        }

        /// The host clears its had-focus latch before
        /// applying this verdict, so a close fires once.
        /// An editor that never held focus owes no focus
        /// move at all (Android's `hadFocus` gate).
        static func editorCloseFocusAction(
            editorHadFocus: Bool,
            valueChipFocusRequestSucceeded: Bool
        ) -> EditorCloseFocusAction {
            guard editorHadFocus else { return .none }
            return valueChipFocusRequestSucceeded
                ? .returnFocusToValueChip
                : .clearFocus
        }

        /// Commit ordering (Android `commitNumericDraft`):
        /// close the editor before clearing focus, so the
        /// resulting blur cannot re-enter the commit path;
        /// the parsed value commits last, and only when it
        /// parsed. Not editing, or no numeric-input
        /// config, is a no-op.
        static func commitSteps(
            isEditing: Bool,
            hasNumericInputConfig: Bool,
            parsedValueIsValid: Bool
        ) -> [CommitStep] {
            guard isEditing, hasNumericInputConfig else {
                return []
            }
            var steps: [CommitStep] = [.closeEditor, .clearFocus]
            if parsedValueIsValid {
                steps.append(.commitParsedValue)
            }
            return steps
        }

        /// A blur only commits while the editor is still
        /// open; after the close step above, the blur that
        /// follows must not commit a second time.
        static func shouldCommitOnBlur(isEditing: Bool) -> Bool {
            isEditing
        }
    }

    /// "1.5 s" (en-US, one decimal) for duration/delay sliders.
    static func formatSeconds(_ seconds: Double) -> String {
        String(format: "%.1f s", locale: Locale(identifier: "en_US"), seconds)
    }

    /// Fixed-decimal en-US formatter (e.g. "0.500" for 3-decimal zoom).
    static func formatDecimal(_ value: Double, places: Int = 3) -> String {
        let clampedPlaces = min(max(0, places), 9)
        return String(format: "%.\(clampedPlaces)f", locale: Locale(identifier: "en_US"), value)
    }

    /// "60.0°" (en-US, one decimal) for fractional degree sliders.
    static func formatDegreesDecimal(_ degrees: Double) -> String {
        String(format: "%.1f°", locale: Locale(identifier: "en_US"), degrees)
    }

    /// "128 m" — whole rounded metres for draw distance sliders.
    static func formatWholeMeters(_ meters: Double) -> String {
        "\(saturatingRoundedInt(meters)) m"
    }

    /// "+0.25 m" / "-0.10 m" (two decimals, signed) for hover
    /// height, in the active UI locale (session 2036, Android
    /// 9de17795: appearance hover readouts follow the in-app
    /// language, not the device default). Non-finite slider
    /// values degrade to zero rather than printing NaN.
    static func formatSignedMeters(
        _ meters: Double, locale: Locale = .current
    ) -> String {
        let finite = meters.isFinite ? meters : 0
        return String(format: "%+.2f m", locale: locale, finite)
    }

    /// Combines a control row's title and optional summary into a single
    /// VoiceOver label string.
    static func combineRowLabel(title: String, summary: String?) -> String {
        guard let summary, !summary.isEmpty else { return title }
        return "\(title), \(summary)"
    }

    /// Context-aware accessibility label for a copy button (WCAG 4.1.2).
    static func copyButtonLabel(subject: String) -> String {
        "Copy \(subject)"
    }

    /// Polite VoiceOver confirmation posted after copying a value (WCAG 4.1.3).
    static func copyButtonAnnouncement(subject: String) -> String {
        "Copied \(subject)"
    }

    /// Non-color-only error text prefix for error banners (WCAG 3.3.1, 1.4.1).
    static func errorBannerText(_ message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("error:") {
            return trimmed
        }
        return "Error: \(trimmed)"
    }

    /// The determinate-progress fraction for a percent, clamped
    /// 0...100 → 0...1 — the trunk's
    /// buildDeterminateProgressSemantics current/range, as a
    /// fraction (SwiftUI ProgressView / accessibilityValue read
    /// the percent; the fraction is what the vectors pin).
    static func determinateProgressFraction(percent: Int) -> Double {
        Double(min(max(percent, 0), 100)) / 100.0
    }

    /// Computes a clamped `0.0...1.0` determinate progress fraction for
    /// arbitrary `(value, total)` inputs, returning `0.0` when `total <= 0`
    /// or either operand is non-finite.
    static func determinateProgressFraction(value: Double, total: Double) -> Double {
        guard value.isFinite, total.isFinite, total > 0 else { return 0.0 }
        return min(max(value / total, 0.0), 1.0)
    }

    /// Computes a clamped integer percentage (`0...100`) from `(value, total)`.
    static func determinateProgressPercent(value: Double, total: Double) -> Int {
        Int((determinateProgressFraction(value: value, total: total) * 100.0).rounded())
    }

    /// Formats a clamped determinate progress percentage (e.g. `"75%"`).
    static func formatDeterminateProgressPercent(percent: Int) -> String {
        "\(min(max(percent, 0), 100))%"
    }

    /// Formats a clamped determinate progress percentage from `(value, total)`.
    static func formatDeterminateProgressPercent(value: Double, total: Double) -> String {
        "\(determinateProgressPercent(value: value, total: total))%"
    }

    /// Throttles multi-step determinate progress announcements so VoiceOver
    /// announces the initial start, milestone increments (default every 25%),
    /// and 100% completion without flooding speech on every intermediate step.
    static func resolveProgressAnnouncement(
        label: String,
        value: Double,
        total: Double,
        stepPercent: Int = 25,
        valueDescription: String? = nil,
        lastAnnouncedBucket: Int?
    ) -> ProgressAnnouncementResolution {
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLabel.isEmpty else {
            return ProgressAnnouncementResolution(
                announcement: nil,
                nextBucket: lastAnnouncedBucket
            )
        }

        let nonEmptyValue: String? = valueDescription
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let hasValidTotal = total.isFinite && total > 0
        guard hasValidTotal else {
            if lastAnnouncedBucket == nil {
                let spoken = nonEmptyValue.map { "\(cleanLabel), \($0)" } ?? cleanLabel
                return ProgressAnnouncementResolution(announcement: spoken, nextBucket: 0)
            }
            return ProgressAnnouncementResolution(
                announcement: nil,
                nextBucket: lastAnnouncedBucket
            )
        }

        let percent = determinateProgressPercent(value: value, total: total)
        let safeStep = max(stepPercent, 1)
        let bucket: Int
        if percent >= 100 {
            bucket = 100
        } else {
            bucket = (percent / safeStep) * safeStep
        }

        if let previous = lastAnnouncedBucket, bucket <= previous {
            return ProgressAnnouncementResolution(announcement: nil, nextBucket: previous)
        }

        let suffix = nonEmptyValue ?? "\(percent)%"
        return ProgressAnnouncementResolution(
            announcement: "\(cleanLabel), \(suffix)",
            nextBucket: bucket
        )
    }

    /// Convenience overload for integer step counts (`completed` of `total`).
    static func resolveProgressAnnouncement(
        label: String,
        completed: Int,
        total: Int,
        stepPercent: Int = 25,
        valueDescription: String? = nil,
        lastAnnouncedBucket: Int?
    ) -> ProgressAnnouncementResolution {
        resolveProgressAnnouncement(
            label: label,
            value: Double(completed),
            total: Double(total),
            stepPercent: stepPercent,
            valueDescription: valueDescription,
            lastAnnouncedBucket: lastAnnouncedBucket
        )
    }

    /// Entity-qualified accessible name that ALWAYS begins with the
    /// exact visible `action` label (WCAG 2.2 SC 2.5.3 Label in
    /// Name — Voice Control matches visible text) while VoiceOver
    /// distinguishes repeated row actions (SC 2.4.6): "Teleport,
    /// Maya Vance". Mirror cycle 477, Android PR #182
    /// `formatEntityActionLabel`, with two defects NOT copied:
    /// (a) Android dedups on a bare suffix match, so action
    /// "Remove Alice" + entity "ice" silently drops the
    /// qualification — here dedup requires a word boundary
    /// (exact match, or " <entity>" / ", <entity>" suffix);
    /// (b) Android treats only "—" as a placeholder entity — here
    /// "—", "–" and "-" all fall back.
    static func formatEntityActionLabel(
        action: String,
        entity: String?,
        fallbackEntity: String = ""
    ) -> String {
        let cleanAction = action.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawEntity = (entity ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let placeholders: Set<String> = ["\u{2014}", "\u{2013}", "-"]
        let resolvedEntity = (!rawEntity.isEmpty && !placeholders.contains(rawEntity))
            ? rawEntity
            : fallbackEntity.trimmingCharacters(in: .whitespacesAndNewlines)
        if resolvedEntity.isEmpty { return cleanAction }
        if cleanAction.isEmpty { return resolvedEntity }
        let lowerAction = cleanAction.lowercased()
        let lowerEntity = resolvedEntity.lowercased()
        if lowerAction == lowerEntity
            || lowerAction.hasSuffix(" " + lowerEntity)
            || lowerAction.hasSuffix(", " + lowerEntity) {
            return cleanAction
        }
        return "\(cleanAction), \(resolvedEntity)"
    }

    /// Name + state semantics for a non-colour status indicator
    /// (Android PR #182 `buildStatusSemantics`): trimmed label
    /// (nil when blank) and trimmed state, never merged into one
    /// string, so VoiceOver reads name then value.
    static func statusSemantics(label: String, state: String) -> StatusSemantics {
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return StatusSemantics(
            label: cleanLabel.isEmpty ? nil : cleanLabel,
            value: state.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// Contrast-safe badge colours (>= 4.5:1 text, >= 3.0:1 icon
    /// and border against both surface and badge background) —
    /// Android PR #182 `resolveStatusBadgeColors`, transliterated
    /// onto the iOS ColorContrast (blend 0.35 neutral / 0.16
    /// toned, same accent mapping). `ok`/`warn` are the theme's
    /// `extra` tokens, never scheme slots.
    static func resolveStatusBadgeColors(
        tone: StatusBadgeTone,
        surface: LinkpointRGB,
        surfaceVariant: LinkpointRGB,
        onSurface: LinkpointRGB,
        onSurfaceVariant: LinkpointRGB,
        primary: LinkpointRGB,
        error: LinkpointRGB,
        ok: LinkpointRGB,
        warn: LinkpointRGB,
        outlineVariant: LinkpointRGB,
        highContrast: Bool = false,
        colourblindPreset: AccessibilityColourblindPreset = .off
    ) -> StatusBadgeColors {
        let accent: LinkpointRGB
        switch tone {
        case .neutral: accent = onSurfaceVariant
        case .primary: accent = primary
        case .positive: accent = AccessibilityCueColors.statusRGB(for: .positive, preset: colourblindPreset) ?? ok
        case .warning: accent = AccessibilityCueColors.statusRGB(for: .warning, preset: colourblindPreset) ?? warn
        case .error: accent = AccessibilityCueColors.statusRGB(for: .error, preset: colourblindPreset) ?? error
        }
        let textMinRatio = highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
        let chromeMinRatio = highContrast ? ColorContrast.wcagHighContrastChrome : ColorContrast.wcagAAChrome
        let blendFraction = tone == .neutral ? 0.35 : 0.16
        let tintSource = tone == .neutral ? surfaceVariant : accent
        let effectiveBg = ColorContrast.blend(surface, tintSource, fraction: blendFraction)
        let rawBorder = tone == .neutral ? outlineVariant : accent
        let rawText = tone == .neutral ? onSurface : accent
        return StatusBadgeColors(
            effectiveBackground: effectiveBg,
            containerColor: effectiveBg,
            borderColor: ColorContrast.ensureMinContrastAgainstBoth(
                rawBorder, bg1: surface, bg2: effectiveBg,
                minRatio: chromeMinRatio
            ),
            iconTint: ColorContrast.ensureMinContrast(
                fg: accent, bg: effectiveBg,
                minRatio: chromeMinRatio
            ),
            textTint: ColorContrast.ensureMinContrast(
                fg: rawText, bg: effectiveBg,
                minRatio: textMinRatio
            )
        )
    }

    /// VoiceOver state of one teleport milestone stage,
    /// localized at the call site through
    /// TeleportMilestoneStateLabels (Android 0a6abbae's
    /// TeleportMilestoneState enum).
    enum TeleportMilestoneState: Equatable {
        case completed
        case failed
        case inProgress
        case pending
    }

    /// Resolves the TeleportMilestoneState for one teleport
    /// milestone — the trunk's resolveTeleportMilestoneState,
    /// transliterated verbatim (including the active-index
    /// rule: the highest threshold reached, or 0 while
    /// initiating). Callers localize it through
    /// TeleportMilestoneStateLabels for the milestone's
    /// state description.
    static func resolveTeleportMilestoneState(
        milestoneIndex: Int,
        thresholds: [Int],
        percent: Int,
        isFailed: Bool
    ) -> TeleportMilestoneState {
        guard !thresholds.isEmpty, thresholds.indices.contains(milestoneIndex) else {
            return isFailed ? .failed : .pending
        }
        let clamped = min(max(percent, 0), 100)
        let threshold = thresholds[milestoneIndex]
        let nextThreshold: Int? = thresholds.indices.contains(milestoneIndex + 1)
            ? thresholds[milestoneIndex + 1] : nil

        if !isFailed && clamped >= 100 {
            return .completed
        }

        let highestReachedIndex = thresholds.lastIndex(where: { clamped >= $0 }) ?? -1
        let activeIndex = highestReachedIndex >= 0 ? highestReachedIndex : 0

        if milestoneIndex < activeIndex {
            return .completed
        } else if milestoneIndex == activeIndex {
            if isFailed {
                return .failed
            }
            if let nextThreshold, clamped >= nextThreshold {
                return .completed
            }
            if clamped >= threshold || milestoneIndex == 0 {
                return .inProgress
            }
            return .pending
        } else {
            return .pending
        }
    }

    #if canImport(SwiftUI)
        /// Computes contrast-safe colours (>= 4.5:1 text, >= 3.0:1
        /// border and icon) for a teleport milestone tile against
        /// the modal surface — the trunk's
        /// resolveTeleportMilestoneColors, transliterated verbatim
        /// onto the iOS ColorContrast (D90.6, D90.10).
        static func resolveTeleportMilestoneColors(
            reached: Bool,
            isFailed: Bool,
            surface: LinkpointRGB,
            surfaceVariant: LinkpointRGB,
            onSurface: LinkpointRGB,
            onSurfaceVariant: LinkpointRGB,
            primary: LinkpointRGB,
            error: LinkpointRGB,
            outlineVariant: LinkpointRGB
        ) -> MilestoneAccessibleColors {
            let effectiveBg = reached
                ? ColorContrast.blend(surface, surfaceVariant, fraction: 0.5)
                : surface
            // D90.10: no alpha in LinkpointRGB — the trunk's
            // surfaceVariant-at-0.5 item background composited over
            // the surface IS effectiveBg, so the item background is
            // the effective background when reached.
            let itemBg = effectiveBg
            let rawAccent = isFailed ? error : primary
            let rawBorder = reached ? rawAccent : outlineVariant
            let rawIcon = reached ? rawAccent : onSurfaceVariant
            let rawText = reached ? onSurface : onSurfaceVariant

            let safeBorder = ColorContrast.ensureMinContrastAgainstBoth(
                rawBorder, bg1: surface, bg2: effectiveBg,
                minRatio: ColorContrast.wcagAAChrome
            )
            let safeIcon = ColorContrast.ensureMinContrast(
                fg: rawIcon, bg: effectiveBg,
                minRatio: ColorContrast.wcagAAChrome
            )
            let safeText = ColorContrast.ensureMinContrast(
                fg: rawText, bg: effectiveBg,
                minRatio: ColorContrast.wcagAAText
            )

            return MilestoneAccessibleColors(
                effectiveBackground: effectiveBg,
                itemBackground: itemBg,
                borderColor: safeBorder,
                iconTint: safeIcon,
                textTint: safeText
            )
        }
    #endif

    /// Non-colour authorship prefix ("You" vs "Incoming") so
    /// sender identity is never conveyed by colour alone
    /// (WCAG 1.4.1 / 1.3.1).
    static func chatAuthorshipPrefix(
        outgoing: Bool,
        labels: ChatSenderHeaderLabels = .english
    ) -> String {
        outgoing ? labels.youSender : labels.incomingSender
    }

    static func formatChatSenderHeader(
        entry: AccessibleChatEntry,
        labels: ChatSenderHeaderLabels = .english
    ) -> String {
        let prefix = chatAuthorshipPrefix(
            outgoing: entry.outgoing, labels: labels
        )
        let sender = entry.fromName.trimmingCharacters(in: .whitespaces)
        if sender.isEmpty || sender.lowercased() == prefix.lowercased() {
            return prefix
        }
        return labels.render(labels.senderHeader, [prefix, sender])
    }

    static func formatChatBodyText(entry: AccessibleChatEntry) -> String {
        switch (entry.kind, entry.chatType) {
        case (.local, 0): return "(whispers) \(entry.text)"
        case (.local, 2): return "(shouts) \(entry.text)"
        default: return entry.text
        }
    }

    /// Full single-stop spoken description for a 3-part chat
    /// message row (authorship + sender, timestamp, body).
    static func formatChatRowAnnouncement(
        entry: AccessibleChatEntry,
        formattedTime: String,
        labels: ChatSenderHeaderLabels = .english
    ) -> String {
        let header = formatChatSenderHeader(entry: entry, labels: labels)
        let body = formatChatBodyText(entry: entry)
        return labels.render(
            labels.rowAnnouncement, [header, formattedTime, body]
        )
    }

    /// Formats one or more newly arrived chat/IM entries
    /// coalesced within a single throttle window.
    static func formatCoalescedChatAnnouncement(
        entries: [AccessibleChatEntry],
        labels: ChatAnnouncementPluralLabels = .english
    ) -> String {
        guard let latest = entries.last else { return "" }
        let latestBody = formatChatBodyText(entry: latest)
        let sender = latest.fromName.isEmpty ? "Unknown" : latest.fromName
        if entries.count == 1 {
            switch latest.kind {
            case .im:
                return "Incoming message from \(sender): \(latestBody)"
            case .system:
                return "System notice: \(latestBody)"
            case .local, .objectIm:
                return "Incoming from \(sender): \(latestBody)"
            }
        }
        return labels.newMessagesLatest(
            count: entries.count, sender: sender, body: latestBody
        )
    }

    /// Normalizes a VoiceOver announcement string by trimming surrounding
    /// whitespace and newlines, suppressing blank strings (`nil`), mapping
    /// `priority` to `queueBehindSpeech` (`true` for `.polite`, `false` for
    /// `.assertive`), and canonicalizing any optional BCP-47 `speechLanguageTag`.
    static func announcementPayload(
        _ text: String?,
        priority: LinkpointAnnouncementPriority,
        speechLanguageTag: String? = nil
    ) -> AccessibilityAnnouncementPayload? {
        guard let raw = text else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let resolvedSpeechTag = LocalePackCatalogPolicy.speechLanguageTag(for: speechLanguageTag)
        return AccessibilityAnnouncementPayload(
            text: trimmed,
            priority: priority,
            queueBehindSpeech: priority == .polite,
            speechLanguageTag: resolvedSpeechTag
        )
    }

    /// Pure deduplication helper for `LinkpointLiveRegionModifier`:
    /// suppresses consecutive identical trimmed announcements when SwiftUI
    /// re-renders an unchanged status string, and resets `nextLastAnnounced`
    /// to `nil` when the status clears so a later recurrence speaks again.
    static func resolveLiveRegionAnnouncement(
        _ text: String?,
        priority: LinkpointAnnouncementPriority,
        lastAnnounced: String?,
        speechLanguageTag: String? = nil
    ) -> (payload: AccessibilityAnnouncementPayload?, nextLastAnnounced: String?) {
        guard let payload = announcementPayload(
            text,
            priority: priority,
            speechLanguageTag: speechLanguageTag
        ) else {
            return (nil, nil)
        }
        if payload.text == lastAnnounced {
            return (nil, lastAnnounced)
        }
        return (payload, payload.text)
    }
}

// MARK: - Status announcer tracker + conversation lifecycle (c695)

/// Stateful status announcer (mirror cycle 695: pc
/// ad2964e1..7150e879 PR #33 accessible status wrappers).
/// iOS already had the pure live-region dedupe and the chat
/// coalescer; the pc residue is the wrapper state contract:
/// constructor/initial text is never announced, blank text
/// resets so a later recurrence speaks again, consecutive
/// identical polite text is suppressed, and an assertive
/// error re-announces even when identical (blocking failures
/// must not be swallowed by dedupe). iOS parameters: the
/// payload queues behind VoiceOver speech when polite and
/// posts immediately when assertive; nothing here takes
/// VoiceOver focus (pc focus movement has no iOS analogue
/// for a status label and is deliberately not translated).
struct AccessibleStatusAnnouncementTracker: Equatable {
    private(set) var lastAnnounced: String?

    init(initialText: String? = nil) {
        lastAnnounced = AccessibleControlsDefaults
            .announcementPayload(initialText, priority: .polite)?.text
    }

    /// Feed the next status value. Returns the payload to
    /// post, or nil when suppressed (blank, or a polite
    /// repeat of the last announced text).
    mutating func update(
        _ text: String?,
        priority: LinkpointAnnouncementPriority = .polite
    ) -> AccessibilityAnnouncementPayload? {
        guard let payload = AccessibleControlsDefaults
            .announcementPayload(text, priority: priority)
        else {
            lastAnnounced = nil
            return nil
        }
        if priority == .polite, payload.text == lastAnnounced {
            return nil
        }
        lastAnnounced = payload.text
        return payload
    }

    mutating func reset() {
        lastAnnounced = nil
    }
}

/// Which transcript an announcer is bound to (pc PR #33:
/// separate IM, group, and torn-off IM announcers). iOS is
/// single-window: one visible conversation at a time, so
/// identity is kind + conversation id (nil for local chat).
enum ConversationAnnouncerKind: Equatable {
    case local
    case im
    case group
}

struct ConversationAnnouncerIdentity: Equatable {
    let kind: ConversationAnnouncerKind
    let conversationId: UUID?
}

/// What the host must do when the visible conversation
/// changes. `replace`/`stop`: stop the old coalescer (its
/// pending burst and timer die with it, never announced
/// into the new conversation). `start`/`replace`: create a
/// fresh coalescer whose first ingest baselines scrollback
/// silently. `keep`: same conversation re-rendered; the
/// existing baseline and pending burst are preserved.
enum ConversationAnnouncerTransition: Equatable {
    case keep
    case start(ConversationAnnouncerIdentity)
    case replace(
        from: ConversationAnnouncerIdentity,
        to: ConversationAnnouncerIdentity
    )
    case stop(ConversationAnnouncerIdentity)
}

struct ConversationAnnouncerLifecycle: Equatable {
    private(set) var active: ConversationAnnouncerIdentity?

    mutating func select(
        _ identity: ConversationAnnouncerIdentity?
    ) -> ConversationAnnouncerTransition {
        switch (active, identity) {
        case (nil, nil):
            return .keep
        case (nil, let next?):
            active = next
            return .start(next)
        case (let current?, nil):
            active = nil
            return .stop(current)
        case (let current?, let next?) where current == next:
            return .keep
        case (let current?, let next?):
            active = next
            return .replace(from: current, to: next)
        }
    }

    /// Disconnect/logout: no announcer outlives the session.
    mutating func sessionEnded() -> ConversationAnnouncerTransition {
        select(nil)
    }
}

// MARK: - Teleport milestones (the trunk's TELEPORT_MILESTONES)

/// The four teleport milestone stages — the trunk's
/// TELEPORT_MILESTONES (key / label / minPercent), verbatim
/// (D90.5). The iOS sheet shows them as rows; the trunk shows
/// them as cards in TeleportModalSheet.
enum TeleportMilestones {
    struct Milestone {
        let key: String
        let label: String
        let minPercent: Int
    }

    static let all: [Milestone] = [
        Milestone(key: "initiating", label: "Resolve", minPercent: 15),
        Milestone(key: "contacting", label: "Contact", minPercent: 40),
        Milestone(key: "preparing", label: "Prepare", minPercent: 65),
        Milestone(key: "arriving", label: "Arrive", minPercent: 90),
    ]

    static var thresholds: [Int] { all.map(\.minPercent) }
}

// MARK: - Chat entries + coalescer (D90.4)

/// The kind of one chat transcript entry — the trunk's
/// ChatKind, in iOS parameters. The iOS shell has no ChatEntry
/// type yet (no transcript host); this is the coalescer's own
/// minimal entry, not a session model.
enum AccessibleChatKind {
    case local
    case objectIm
    case im
    case system
}

/// One chat transcript entry for the announcement coalescer.
/// `id` is the transcript's monotonic id (the high-water mark);
/// `fromId` is the sender's UUID for the mute filter, nil when
/// unknown (an entry with no sender id is never muted).
struct AccessibleChatEntry {
    let id: Int64
    let kind: AccessibleChatKind
    let fromName: String
    let fromId: UUID?
    let text: String
    let outgoing: Bool
    let chatType: Int
}

/// Pure state machine that suppresses historical chat scrollback
/// on mount, filters outgoing and muted messages, and coalesces
/// bursts of newly arrived chat/IM messages into rate-limited
/// polite announcements (`throttleMs`, default 1.5 s) — the
/// trunk's ChatAnnouncementCoalescer, transliterated verbatim.
/// Wiring to a live transcript is O90.1 (no transcript host on
/// iOS yet); the machine itself is landed and vector-pinned.
final class ChatAnnouncementCoalescer {
    let throttleMs: Int64

    private var initialized = false
    private var lastSeenId: Int64 = .min
    private var lastEmitMs: Int64 = .min
    private var pending: [AccessibleChatEntry] = []

    var hasPending: Bool { !pending.isEmpty }

    init(throttleMs: Int64 = AccessibleControlsDefaults.chatAnnounceThrottleMs) {
        self.throttleMs = throttleMs
    }

    /// Ingests the current transcript snapshot. On the first
    /// call, establishes the baseline high-water mark so
    /// existing scrollback is not re-announced. Returns true
    /// when new announceable entries were queued.
    @discardableResult
    func ingest(
        _ entries: [AccessibleChatEntry],
        mutedIds: Set<UUID> = []
    ) -> Bool {
        if !initialized {
            initialized = true
            lastSeenId = entries.map(\.id).max() ?? .min
            return false
        }
        var added = false
        for entry in entries {
            if entry.id <= lastSeenId { continue }
            lastSeenId = entry.id
            if entry.outgoing { continue }
            if let fromId = entry.fromId, mutedIds.contains(fromId) { continue }
            if entry.text.isEmpty { continue }
            pending.append(entry)
            added = true
        }
        return added
    }

    /// Remaining delay in milliseconds before the next
    /// announcement may be emitted at `nowMs`.
    func remainingDelayMs(nowMs: Int64) -> Int64 {
        if pending.isEmpty { return 0 }
        if lastEmitMs == .min { return throttleMs }
        let elapsed = max(0, nowMs - lastEmitMs)
        return max(0, throttleMs - elapsed)
    }

    /// Flushes all queued entries if the throttle window has
    /// elapsed (or when `force` is true after a scheduled delay)
    /// and returns the coalesced polite announcement text.
    func flush(nowMs: Int64, force: Bool = false) -> String? {
        if pending.isEmpty { return nil }
        if !force && lastEmitMs != .min && (nowMs - lastEmitMs) < throttleMs {
            return nil
        }
        let snapshot = pending
        pending.removeAll()
        lastEmitMs = nowMs
        return AccessibleControlsDefaults.formatCoalescedChatAnnouncement(entries: snapshot)
    }

    /// Stop semantics (G-695-1): the pending burst dies with
    /// the visible conversation, and the next ingest
    /// re-baselines scrollback silently instead of announcing
    /// stale lines across a segment switch.
    func reset() {
        initialized = false
        lastSeenId = .min
        lastEmitMs = .min
        pending.removeAll()
    }
}

// MARK: - Shared copy-reset & web-sheet state models (pure Swift)

/// Timing defaults for `TimedCopyButton`.
enum TimedCopyDefaults {
    /// Delay before a "Copied" button resets back to "Copy".
    static let resetDelaySeconds: TimeInterval = 2.0
    static let resetDelayNanoseconds: UInt64 = 2_000_000_000
}

/// Pure state machine for a copy button that transiently displays
/// "Copied" and resets back to "Copy" once its active timer fires.
/// A monotonic `generation` prevents an earlier cancelled or stale
/// timer from clearing a newer copy action.
struct TimedCopyState: Equatable {
    private(set) var isCopied: Bool = false
    private(set) var generation: UInt64 = 0

    func label(defaultTitle: String = "Copy", copiedTitle: String = "Copied") -> String {
        isCopied ? copiedTitle : defaultTitle
    }

    @discardableResult
    mutating func markCopied() -> UInt64 {
        generation &+= 1
        isCopied = true
        return generation
    }

    @discardableResult
    mutating func resetIfCurrent(generation expectedGeneration: UInt64) -> Bool {
        guard isCopied, generation == expectedGeneration else { return false }
        isCopied = false
        return true
    }

    mutating func resetImmediately() {
        generation &+= 1
        isCopied = false
    }
}

/// Pure state machine for managed web sheets (`AccountCreationSheetView`
/// and `AccountCreationDocumentView`): tracks loading overlay visibility,
/// failure recovery, retry remount token, and clears stale error banners
/// whenever a load succeeds.
struct ManagedWebSheetState: Equatable {
    var isLoading: Bool = true
    var loadFailed: Bool = false
    var errorLine: String?
    var reloadToken: UUID = UUID()

    var showsProgressOverlay: Bool {
        isLoading && !loadFailed
    }

    mutating func handleLoadSucceeded() {
        isLoading = false
        loadFailed = false
        errorLine = nil
    }

    mutating func handleLoadFailed() {
        isLoading = false
        loadFailed = true
    }

    mutating func handleErrorMessage(_ message: String) {
        errorLine = message
    }

    mutating func retry(newToken: UUID = UUID()) {
        loadFailed = false
        isLoading = true
        errorLine = nil
        reloadToken = newToken
    }
}

/// A named action exposed as a VoiceOver custom rotor action on an
/// `AccessibleActionRow`. Pure-Swift so unit tests can verify action
/// normalization and handler wiring without requiring UIKit.
struct AccessibleRowAction: Identifiable {
    let id: String
    let name: String
    let handler: () -> Void

    init(id: String? = nil, name: String, handler: @escaping () -> Void) {
        self.id = id ?? name
        self.name = name
        self.handler = handler
    }
}

extension AccessibleControlsDefaults {
    /// Trims custom action names and drops blank entries so empty
    /// VoiceOver rotor actions are never registered on an
    /// `AccessibleActionRow`.
    static func normalizedRowActions(
        _ actions: [AccessibleRowAction]
    ) -> [AccessibleRowAction] {
        actions.compactMap { action in
            let trimmed = action.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let trimmedId = action.id.trimmingCharacters(in: .whitespacesAndNewlines)
            return AccessibleRowAction(
                id: trimmedId.isEmpty ? trimmed : trimmedId,
                name: trimmed,
                handler: action.handler
            )
        }
    }

    /// Default per-tap pan increment (in points) for zoomed texture previews.
    static let defaultTexturePanStep: CGFloat = 60

    /// Pans a `WorldMapViewport` by `regions` in the given cardinal direction
    /// (WCAG 2.2 SC 2.5.7 / G219 single-pointer alternative to map dragging).
    static func worldMapPanViewport(
        _ viewport: WorldMapViewport,
        direction: AccessiblePanDirection,
        regions: Float = 1
    ) -> WorldMapViewport {
        let delta = direction.gridDelta
        return viewport.panByRegions(
            dx: delta.dx * regions,
            dy: delta.dy * regions
        )
    }

    /// Computes the next clamped pan offset for a zoomed texture preview
    /// (WCAG 2.2 SC 2.5.7 / G219 single-pointer alternative to drag panning).
    static func texturePanOffset(
        zoom: CGFloat,
        currentPan: CGSize,
        direction: AccessiblePanDirection,
        step: CGFloat = defaultTexturePanStep
    ) -> CGSize {
        TexturePixelConversion.clampedPan(
            zoom: zoom,
            pan: currentPan,
            change: direction.textureOffsetDelta(step: step)
        )
    }

    /// Descriptive VoiceOver label for a decoded inventory texture preview
    /// image (WCAG 2.2 SC 1.1.1 / G94).
    static func texturePreviewAccessibilityLabel(
        name: String,
        width: Int,
        height: Int,
        hasAlpha: Bool,
        zoom: CGFloat
    ) -> String {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmedName.isEmpty ? "Texture" : trimmedName
        let details = TexturePixelConversion.infoLine(
            width: width,
            height: height,
            hasAlpha: hasAlpha
        )
        let zoomText = formatMultiplier(Float(zoom))
        return "\(title) texture preview, \(details), zoom \(zoomText)"
    }
}

// MARK: - Shared directional pan & hold-or-toggle state models (pure Swift)

/// Cardinal pan direction for `AccessibleDirectionalPanBar` (WCAG 2.2 SC 2.5.7 / G219).
enum AccessiblePanDirection: String, CaseIterable, Equatable, Identifiable {
    case north
    case south
    case east
    case west

    var id: String { rawValue }

    var defaultTitle: String {
        switch self {
        case .north: return "North"
        case .south: return "South"
        case .east: return "East"
        case .west: return "West"
        }
    }

    var systemImage: String {
        switch self {
        case .north: return "arrow.up"
        case .south: return "arrow.down"
        case .east: return "arrow.right"
        case .west: return "arrow.left"
        }
    }

    var defaultAccessibilityLabel: String {
        "Pan \(defaultTitle)"
    }

    /// Discrete region grid delta (grid X east, grid Y north).
    var gridDelta: (dx: Float, dy: Float) {
        switch self {
        case .north: return (0, 1)
        case .south: return (0, -1)
        case .east: return (1, 0)
        case .west: return (-1, 0)
        }
    }

    /// Viewport-panning offset delta for 2D SwiftUI `.offset(...)` previews:
    /// panning North shifts the image downward to reveal upper content.
    func textureOffsetDelta(step: CGFloat = AccessibleControlsDefaults.defaultTexturePanStep) -> CGSize {
        switch self {
        case .north: return CGSize(width: 0, height: step)
        case .south: return CGSize(width: 0, height: -step)
        case .east: return CGSize(width: -step, height: 0)
        case .west: return CGSize(width: step, height: 0)
        }
    }
}

/// Pure-Swift state machine for controls that support BOTH touch press-and-hold
/// and single-tap / VoiceOver double-tap toggling (e.g. Push-to-Talk in
/// `VoiceModerationView`, WCAG 2.2 SC 2.5.7 & SC 4.1.2).
///
/// - Touch press-and-hold (`>= holdThresholdMs`): activates on press-down and
///   deactivates on lift.
/// - Quick single tap (`< holdThresholdMs`): latches active on first tap and
///   deactivates on the next tap.
/// - Assistive activation (`toggle()`): toggles active on/off cleanly without
///   requiring a drag or sustained hold.
struct AccessibleHoldOrToggleAction: Equatable {
    static let holdThresholdMs: Int64 = 220

    private(set) var isActive: Bool = false
    private(set) var isLatchedByToggle: Bool = false
    private(set) var isHolding: Bool = false
    private var pressStartMs: Int64?

    init(isActive: Bool = false) {
        self.isActive = isActive
        self.isLatchedByToggle = isActive
    }

    /// Records the start of a touch press. Activates immediately when idle so
    /// press-and-hold push-to-talk has zero latency.
    @discardableResult
    mutating func pressBegan(nowMs: Int64) -> Bool {
        guard !isHolding else { return isActive }
        isHolding = true
        pressStartMs = nowMs
        if !isLatchedByToggle {
            isActive = true
        }
        return isActive
    }

    /// Records the end of a touch press. Releases after a sustained hold or a
    /// second tap on a latched toggle; latches active on a quick tap from idle.
    @discardableResult
    mutating func pressEnded(nowMs: Int64) -> Bool {
        guard isHolding else { return isActive }
        isHolding = false
        let elapsedMs = max(0, nowMs - (pressStartMs ?? nowMs))
        pressStartMs = nil

        if isLatchedByToggle {
            isLatchedByToggle = false
            isActive = false
        } else if elapsedMs < Self.holdThresholdMs {
            isLatchedByToggle = true
            isActive = true
        } else {
            isLatchedByToggle = false
            isActive = false
        }
        return isActive
    }

    /// Toggles active state directly (VoiceOver double-tap, Switch Control,
    /// or Voice Control activation).
    @discardableResult
    mutating func toggle() -> Bool {
        isHolding = false
        pressStartMs = nil
        let next = !isActive
        isActive = next
        isLatchedByToggle = next
        return isActive
    }

    /// Reconciles external state changes (e.g. moderator mute or voice leave).
    mutating func syncExternal(isActive externalActive: Bool) {
        self.isActive = externalActive
        if !externalActive {
            isLatchedByToggle = false
            isHolding = false
            pressStartMs = nil
        } else if !isHolding {
            isLatchedByToggle = true
        }
    }

    /// Force-releases any in-progress hold (e.g. focus loss, disappear,
    /// disablement, or app backgrounding). Returns `true` when the caller
    /// should deactivate the underlying action.
    @discardableResult
    mutating func forceRelease(clearLatched: Bool = false) -> Bool {
        let shouldDeactivate = isHolding || (clearLatched && isActive)
        if shouldDeactivate {
            isHolding = false
            isLatchedByToggle = false
            isActive = false
            pressStartMs = nil
        }
        return shouldDeactivate
    }
}

#if canImport(SwiftUI)

    // MARK: - Live-region announcements (D90.2)

    /// Posts VoiceOver announcements with explicit speech queuing priority and
    /// canonical BCP-47 speech language metadata (WCAG 2.2 SC 3.1.1 / 4.1.3).
    /// `.polite` sets `.accessibilitySpeechQueueAnnouncement = true` so
    /// notices wait for ongoing speech; `.assertive` sets it to `false` so
    /// critical errors and conflicts interrupt immediately. Blank or
    /// whitespace-only strings never post a notification.
    enum LinkpointAccessibilityAnnouncer {
        private static let speechLanguageLock = NSLock()
        private static var _activeSpeechLanguageTag: String?

        /// Active canonical BCP-47 speech language tag synchronized from
        /// `RenderingSettingsStore` whenever the in-app locale changes.
        /// Used as the default when callers omit `speechLanguageTag`.
        static var activeSpeechLanguageTag: String? {
            get {
                speechLanguageLock.lock()
                defer { speechLanguageLock.unlock() }
                return _activeSpeechLanguageTag
            }
            set {
                let normalized = LocalePackCatalogPolicy.speechLanguageTag(for: newValue)
                speechLanguageLock.lock()
                _activeSpeechLanguageTag = normalized
                speechLanguageLock.unlock()
            }
        }

        #if canImport(UIKit)
            static func attributedAnnouncement(
                for payload: AccessibilityAnnouncementPayload
            ) -> NSAttributedString {
                var attributes: [NSAttributedString.Key: Any] = [
                    .accessibilitySpeechQueueAnnouncement: payload.queueBehindSpeech,
                ]
                if let speechLanguageTag = payload.speechLanguageTag {
                    attributes[.accessibilitySpeechLanguage] = speechLanguageTag
                }
                return NSAttributedString(
                    string: payload.text,
                    attributes: attributes
                )
            }
        #else
            static func attributedAnnouncement(
                for payload: AccessibilityAnnouncementPayload
            ) -> AttributedString {
                var attributed = AttributedString(payload.text)
                if payload.priority == .assertive {
                    attributed.accessibilitySpeechAnnouncementPriority = .high
                }
                if let speechLanguageTag = payload.speechLanguageTag {
                    attributed.languageIdentifier = speechLanguageTag
                }
                return attributed
            }
        #endif

        static func announce(
            _ text: String,
            priority: LinkpointAnnouncementPriority,
            speechLanguageTag: String? = nil
        ) {
            let resolvedSpeechTag = speechLanguageTag ?? activeSpeechLanguageTag
            guard let payload = AccessibleControlsDefaults.announcementPayload(
                text,
                priority: priority,
                speechLanguageTag: resolvedSpeechTag
            ) else { return }
            #if canImport(UIKit)
                let attributed = attributedAnnouncement(for: payload)
                UIAccessibility.post(notification: .announcement, argument: attributed)
            #else
                let attributed = attributedAnnouncement(for: payload)
                AccessibilityNotification.Announcement(attributed).post()
            #endif
        }

        static func announcePolite(_ text: String, speechLanguageTag: String? = nil) {
            announce(text, priority: .polite, speechLanguageTag: speechLanguageTag)
        }

        static func announceAssertive(_ text: String, speechLanguageTag: String? = nil) {
            announce(text, priority: .assertive, speechLanguageTag: speechLanguageTag)
        }
    }

    /// Reusable helper for inline foreign-language phrases such as native
    /// language autonyms (WCAG 2.2 SC 3.1.2, Technique H58), attaching
    /// canonical BCP-47 speech language metadata to `AttributedString` / `Text`.
    enum LinkpointSpokenText {
        static func attributedString(
            _ text: String,
            speechLanguageTag: String?
        ) -> AttributedString {
            let resolvedTag = LocalePackCatalogPolicy.speechLanguageTag(for: speechLanguageTag)
            #if canImport(UIKit)
                if let resolvedTag {
                    let nsAttributed = NSAttributedString(
                        string: text,
                        attributes: [
                            .accessibilitySpeechLanguage: resolvedTag,
                        ]
                    )
                    var attributed = AttributedString(nsAttributed)
                    attributed.languageIdentifier = resolvedTag
                    return attributed
                }
                return AttributedString(text)
            #else
                var attributed = AttributedString(text)
                if let resolvedTag {
                    attributed.languageIdentifier = resolvedTag
                }
                return attributed
            #endif
        }

        static func text(_ text: String, speechLanguageTag: String?) -> Text {
            Text(attributedString(text, speechLanguageTag: speechLanguageTag))
        }
    }

    /// The live-region view modifier: when `announcement` becomes a
    /// non-empty string (on appear or on change), posts it to
    /// VoiceOver at `priority` without moving VoiceOver focus, while
    /// suppressing duplicate consecutive announcements on SwiftUI re-renders.
    private struct LinkpointLiveRegionModifier: ViewModifier {
        let announcement: String?
        let priority: LinkpointAnnouncementPriority
        var announceInitial = true
        @Environment(\.locale) private var locale
        @State private var lastAnnounced: String?

        private func emitIfNeeded(_ raw: String?) {
            let speechTag = LocalePackCatalogPolicy.speechLanguageTag(for: locale)
            let resolution = AccessibleControlsDefaults.resolveLiveRegionAnnouncement(
                raw,
                priority: priority,
                lastAnnounced: lastAnnounced,
                speechLanguageTag: speechTag
            )
            lastAnnounced = resolution.nextLastAnnounced
            if let payload = resolution.payload {
                LinkpointAccessibilityAnnouncer.announce(
                    payload.text,
                    priority: payload.priority,
                    speechLanguageTag: payload.speechLanguageTag
                )
            }
        }

        func body(content: Content) -> some View {
            content
                .onAppear {
                    if announceInitial {
                        emitIfNeeded(announcement)
                    } else {
                        // pc status-wrapper contract (c695):
                        // initial text seeds dedupe silently.
                        lastAnnounced = AccessibleControlsDefaults
                            .announcementPayload(
                                announcement, priority: priority
                            )?.text
                    }
                }
                .onChange(of: announcement ?? "") { _, newValue in
                    emitIfNeeded(newValue)
                }
        }
    }

    /// Drives `NonModalPanelFocusPolicy` for docked and non-modal SwiftUI panels:
    /// transfers `@AccessibilityFocusState` on mount / `focusKey` change and
    /// restores focus on dispose only when transferred and the target exists.
    private struct LinkpointNonModalPanelFocusModifier: ViewModifier {
        let panelId: String
        let focusKey: String
        let restoreElementId: String?
        let restoreTargetPresent: Bool
        let onFocusAction: ((NonModalPanelFocusPolicy.Action) -> Void)?

        @State private var focusPolicy = NonModalPanelFocusPolicy()
        @AccessibilityFocusState private var isPanelHeaderFocused: Bool

        private func handleAction(_ action: NonModalPanelFocusPolicy.Action) {
            switch action {
            case .transfer:
                isPanelHeaderFocused = true
            case .restore, .none:
                isPanelHeaderFocused = false
            }
            onFocusAction?(action)
        }

        func body(content: Content) -> some View {
            content
                .accessibilityFocused($isPanelHeaderFocused)
                .onAppear {
                    handleAction(focusPolicy.panelMounted(panelId: panelId, focusKey: focusKey))
                }
                .onChange(of: focusKey) { _, nextKey in
                    handleAction(focusPolicy.panelMounted(panelId: panelId, focusKey: nextKey))
                }
                .onDisappear {
                    handleAction(focusPolicy.panelDisposed(
                        panelId: panelId,
                        restoreElementId: restoreElementId,
                        restoreTargetPresent: restoreTargetPresent
                    ))
                }
        }
    }

    extension View {
        /// Polite VoiceOver live region (WCAG 2.2 SC 4.1.3) for
        /// non-urgent status, filter counts, validation feedback,
        /// and progress notices — the trunk's linkpointPoliteStatus.
        func linkpointPoliteStatus(
            _ announcement: String? = nil,
            announceInitial: Bool = true
        ) -> some View {
            modifier(LinkpointLiveRegionModifier(
                announcement: announcement,
                priority: .polite,
                announceInitial: announceInitial
            ))
        }

        /// Transition-keyed polite live-region helper (`LiveRegionsPanelFocusPolicy`),
        /// forwarding non-blank transition copy to VoiceOver.
        func linkpointTransitionPoliteStatus(_ announcement: String) -> some View {
            modifier(LinkpointLiveRegionModifier(
                announcement: LiveRegionsPanelFocusPolicy.transitionAnnouncement(announcement),
                priority: .polite,
                announceInitial: false
            ))
        }

        /// Non-modal panel accessibility focus transfer/restore modifier
        /// (`NonModalPanelFocusPolicy`, WCAG 2.4.3 / G59). Transfers VoiceOver
        /// focus on mount or `focusKey` change and restores it on disappear
        /// only when a transfer occurred and the restore target is present.
        func linkpointNonModalPanelFocus(
            panelId: String,
            focusKey: String,
            restoreElementId: String? = nil,
            restoreTargetPresent: Bool = false,
            onFocusAction: ((NonModalPanelFocusPolicy.Action) -> Void)? = nil
        ) -> some View {
            modifier(LinkpointNonModalPanelFocusModifier(
                panelId: panelId,
                focusKey: focusKey,
                restoreElementId: restoreElementId,
                restoreTargetPresent: restoreTargetPresent,
                onFocusAction: onFocusAction
            ))
        }

        /// Assertive VoiceOver live region (WCAG 2.2 SC 4.1.3,
        /// 3.3.1) for urgent security prompts and failure alerts —
        /// the trunk's linkpointAssertiveAlert.
        func linkpointAssertiveAlert(
            _ announcement: String? = nil,
            announceInitial: Bool = true
        ) -> some View {
            modifier(LinkpointLiveRegionModifier(
                announcement: announcement,
                priority: .assertive,
                announceInitial: announceInitial
            ))
        }

        /// Indeterminate loading status: one combined element
        /// carrying the loading description, spoken politely when
        /// it appears — the trunk's LinkpointLoadingState semantics
        /// (ProgressBarRangeInfo.Indeterminate + Polite), in iOS
        /// parameters (no indeterminate range API on iOS; the
        /// "Loading" value + updatesFrequently trait is the
        /// equivalent).
        func linkpointLoadingStatus(_ description: String) -> some View {
            self
                .accessibilityElement(children: .combine)
                .accessibilityLabel(description)
                .accessibilityValue("Loading")
                .accessibilityAddTraits(.updatesFrequently)
                .linkpointPoliteStatus(description)
        }

        /// Semantic section or panel heading (WCAG 2.2 SC 1.3.1, 2.4.6, 4.1.2).
        /// Always pairs `.accessibilityAddTraits(.isHeader)` (so VoiceOver's
        /// Headings rotor discovers the heading across iOS configurations) with
        /// `.accessibilityHeading(level)` (for heading level hierarchy).
        func linkpointHeading(_ level: AccessibilityHeadingLevel = .h2) -> some View {
            self
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(level)
        }

        /// Selectable navigation or status control (WCAG 2.2 SC 4.1.2 — G135, G10).
        /// Applies an explicit spoken label, exposes `.isSelected` when active,
        /// and preserves the control's accessibility identifier across UIKit and
        /// non-UIKit SwiftUI builds.
        func linkpointSelectableControl(
            label: String,
            isSelected: Bool,
            identifier: String
        ) -> some View {
            self
                .accessibilityIdentifier(identifier)
                .accessibilityLabel(label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        }

        /// Entity-qualified accessible name for a repeated row action
        /// (mirror cycle 477, Android PR #182): the spoken label
        /// begins with the exact visible `action` text, then the
        /// entity — "Offer TP, Alex Resident" — so Voice Control
        /// still matches the visible label (SC 2.5.3) and VoiceOver
        /// tells identical rows apart (SC 2.4.6). Pair with a control
        /// that already meets the 44pt floor (D90.1); this modifier
        /// only names, it never resizes.
        func linkpointEntityActionLabel(
            action: String,
            entity: String?,
            fallbackEntity: String = ""
        ) -> some View {
            accessibilityLabel(AccessibleControlsDefaults.formatEntityActionLabel(
                action: action, entity: entity, fallbackEntity: fallbackEntity
            ))
        }

        /// Semantic container landmark region (WCAG 2.2 SC 1.3.1 — H101, ARIA11).
        /// Groups child elements into a named VoiceOver container with an explicit
        /// sort priority for predictable multi-region navigation order.
        func linkpointLandmarkRegion(
            _ label: String,
            sortPriority: Double = 0
        ) -> some View {
            self
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label)
                .accessibilitySortPriority(sortPriority)
        }
    }

    /// Shared semantic section header (WCAG 2.2 SC 1.3.1, 2.4.6, 4.1.2).
    /// Supports optional `theme.header(_:)` casing, shell-scaled `.linkpointFont`
    /// sizing or semantic SwiftUI `Font` styles, and always attaches
    /// `.linkpointHeading(level)`.
    struct AccessibleSectionHeader: View {
        @Environment(\.linkpointTheme) private var theme

        let title: String
        var level: AccessibilityHeadingLevel = .h2
        var useThemeHeaderCasing: Bool = false
        var font: LinkpointTextStyle? = .headline
        var fontWeight: Font.Weight?
        var basePointSize: CGFloat?
        var foregroundColor: Color?

        init(
            _ title: String,
            level: AccessibilityHeadingLevel = .h2,
            useThemeHeaderCasing: Bool = false,
            font: LinkpointTextStyle? = .headline,
            fontWeight: Font.Weight? = nil,
            basePointSize: CGFloat? = nil,
            foregroundColor: Color? = nil
        ) {
            self.title = title
            self.level = level
            self.useThemeHeaderCasing = useThemeHeaderCasing
            self.font = font
            self.fontWeight = fontWeight
            self.basePointSize = basePointSize
            self.foregroundColor = foregroundColor
        }

        private var displayTitle: String {
            useThemeHeaderCasing ? theme.header(title) : title
        }

        @ViewBuilder
        private var styledText: some View {
            if let basePointSize {
                Text(displayTitle)
                    .linkpointFont(basePointSize)
                    .fontWeight(fontWeight)
            } else {
                Text(displayTitle)
                    .linkpointFont(font ?? .headline)
                    .fontWeight(fontWeight)
            }
        }

        @ViewBuilder
        var body: some View {
            if let foregroundColor {
                styledText
                    .foregroundStyle(foregroundColor)
                    .linkpointHeading(level)
            } else {
                styledText
                    .linkpointHeading(level)
            }
        }
    }

    // MARK: - Shared status banners & loading rows (WCAG 2.2 SC 4.1.3 / 3.3.1)

    /// Compact inline status, conflict, or error banner bound to
    /// `.linkpointPoliteStatus` or `.linkpointAssertiveAlert`. Designed to
    /// replace bare inline status `Text` elements in forms, lists, and sheets
    /// without visual layout regressions or VoiceOver focus jumps.
    struct AccessibleStatusBanner: View {
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset

        let message: String
        let role: AccessibleStatusBannerRole
        let font: LinkpointTextStyle
        let announcement: String?
        /// False for a banner restored after scene/process
        /// recreation: it renders without re-announcing
        /// feedback VoiceOver already heard (mirror
        /// cycle 728). Default preserves live-region
        /// behaviour for every existing caller.
        let announceInitial: Bool

        init(
            _ message: String,
            role: AccessibleStatusBannerRole = .status,
            font: LinkpointTextStyle = .footnote,
            announcement: String? = nil,
            announceInitial: Bool = true
        ) {
            self.message = message
            self.role = role
            self.font = font
            self.announcement = announcement
            self.announceInitial = announceInitial
        }

        private var statusRole: LinkpointStatusRole {
            switch role {
            case .status: return .neutral
            case .warning: return .warning
            case .error: return .error
            }
        }

        private var foregroundColor: Color {
            theme.statusColor(
                statusRole,
                colourblindPreset: colourblindPreset,
                highContrast: highContrast
            )
        }

        private var spokenText: String {
            announcement ?? message
        }

        @ViewBuilder
        var body: some View {
            let row = HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: role.iconName)
                    .linkpointFont(font)
                    .foregroundStyle(foregroundColor)
                    .accessibilityHidden(true)
                Text(message)
                    .linkpointFont(font)
                    .foregroundStyle(foregroundColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            switch role.priority {
            case .polite:
                row.linkpointPoliteStatus(
                    spokenText, announceInitial: announceInitial
                )
            case .assertive:
                row.linkpointAssertiveAlert(
                    spokenText, announceInitial: announceInitial
                )
            }
        }
    }

    /// Shared render-fallback notice banner (WCAG 2.2 SC 4.1.3 / ARIA22)
    /// that exposes its controls inside a `.contain` container and politely
    /// announces fallback status without moving VoiceOver focus.
    struct AccessibleRenderFallbackBanner: View {
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

        let message: String
        let onDismiss: () -> Void
        let onOpenSettings: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.primary)
                HStack(spacing: 12) {
                    Button(L10n.Common.dismiss.key) {
                        onDismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("render_fallback_dismiss_button")

                    Button(L10n.Shell.Connected.openGraphicsSettings.key) {
                        onOpenSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("render_fallback_settings_button")
                }
            }
            .padding(10)
            .background(
                theme.translucentSurfaceStyle(.ultraThinMaterial, reduceTransparency: reduceTransparency),
                in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
            )
            .accessibilityElement(children: .contain)
            .linkpointPoliteStatus(message)
            .accessibilityIdentifier("render_fallback_banner")
        }
    }

    /// Compact indeterminate loading row bound to `.linkpointLoadingStatus(_:)`,
    /// politely announcing progress to VoiceOver without moving focus.
    struct AccessibleLoadingRow: View {
        let message: String
        let font: LinkpointTextStyle

        init(_ message: String, font: LinkpointTextStyle = .body) {
            self.message = message
            self.font = font
        }

        var body: some View {
            HStack(spacing: 8) {
                ProgressView()
                    .accessibilityHidden(true)
                Text(message)
                    .linkpointFont(font)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .linkpointLoadingStatus(message)
        }
    }

    /// Centered indeterminate loading state for full-pane or overlay
    /// loading views (WCAG 2.2 SC 4.1.2, 4.1.3). Hides the decorative
    /// spinner, styles the message with `.linkpointFont(_:)`, and applies
    /// `.linkpointLoadingStatus(_:)` so VoiceOver politely announces the
    /// loading state on appear without moving focus.
    struct AccessibleLoadingStateView: View {
        let message: String
        let font: LinkpointTextStyle
        let controlSize: ControlSize
        let spacing: CGFloat

        init(
            _ message: String,
            font: LinkpointTextStyle = .subheadline,
            controlSize: ControlSize = .regular,
            spacing: CGFloat = 10
        ) {
            self.message = message
            self.font = font
            self.controlSize = controlSize
            self.spacing = spacing
        }

        var body: some View {
            VStack(spacing: spacing) {
                ProgressView()
                    .controlSize(controlSize)
                    .accessibilityHidden(true)
                Text(message)
                    .linkpointFont(font)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .linkpointLoadingStatus(message)
        }
    }

    /// Accessible determinate progress bar (WCAG 2.2 SC 4.1.2 G135/G10,
    /// SC 4.1.3 ARIA22). Exposes an explicit accessible name, formatted
    /// progress value, and `.updatesFrequently` trait, with optional
    /// throttled polite live-region announcements (`announce: false` by
    /// default so high-frequency meters such as audio levels never flood
    /// VoiceOver speech).
    struct AccessibleDeterminateProgressView: View {
        let label: String
        let value: Double
        let total: Double
        let valueText: String?
        let announce: Bool
        let announcementStepPercent: Int
        @State private var lastAnnouncedBucket: Int?
        @State private var activeAnnouncement: String?

        init(
            label: String,
            value: Double,
            total: Double = 1.0,
            valueText: String? = nil,
            announce: Bool = false,
            announcementStepPercent: Int = 25
        ) {
            self.label = label
            self.value = value
            self.total = total
            self.valueText = valueText
            self.announce = announce
            self.announcementStepPercent = announcementStepPercent
        }

        private var safeTotal: Double {
            total.isFinite && total > 0 ? total : 1.0
        }

        private var clampedValue: Double {
            guard value.isFinite else { return 0.0 }
            return min(max(value, 0.0), safeTotal)
        }

        private var accessibilityValueText: String {
            if let valueText {
                let trimmed = valueText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
            return AccessibleControlsDefaults.formatDeterminateProgressPercent(
                value: clampedValue,
                total: safeTotal
            )
        }

        private func updateAnnouncementIfNeeded() {
            guard announce else { return }
            let resolution = AccessibleControlsDefaults.resolveProgressAnnouncement(
                label: label,
                value: clampedValue,
                total: safeTotal,
                stepPercent: announcementStepPercent,
                valueDescription: valueText,
                lastAnnouncedBucket: lastAnnouncedBucket
            )
            lastAnnouncedBucket = resolution.nextBucket
            if let next = resolution.announcement {
                activeAnnouncement = next
            }
        }

        @ViewBuilder
        var body: some View {
            let progressBar = ProgressView(value: clampedValue, total: safeTotal)
                .accessibilityLabel(label)
                .accessibilityValue(accessibilityValueText)
                .accessibilityAddTraits(.updatesFrequently)

            if announce {
                progressBar
                    .onAppear {
                        updateAnnouncementIfNeeded()
                    }
                    .onChange(of: clampedValue) { _, _ in
                        updateAnnouncementIfNeeded()
                    }
                    .onChange(of: safeTotal) { _, _ in
                        updateAnnouncementIfNeeded()
                    }
                    .linkpointPoliteStatus(activeAnnouncement)
            } else {
                progressBar
            }
        }
    }

#endif

#if canImport(SwiftUI)

    // MARK: - Accessible rows (D90.1, D90.7)

    private extension View {
        @ViewBuilder
        func optionalAccessibilityHint(_ hint: String?) -> some View {
            if let hint, !hint.isEmpty {
                self.accessibilityHint(hint)
            } else {
                self
            }
        }

        @ViewBuilder
        func optionalAccessibilityIdentifier(_ identifier: String?) -> some View {
            if let identifier, !identifier.isEmpty {
                self.accessibilityIdentifier(identifier)
            } else {
                self
            }
        }
    }

    /// The combined label for a control row: title, plus the
    /// summary after a comma when one exists — one VoiceOver stop
    /// for the whole row, like the trunk's merged rows.
    private func accessibleRowLabel(title: String, summary: String?) -> String {
        AccessibleControlsDefaults.combineRowLabel(title: title, summary: summary)
    }

    private struct AccessibleRowCustomActionsModifier: ViewModifier {
        let actions: [AccessibleRowAction]

        @ViewBuilder
        func body(content: Content) -> some View {
            if actions.isEmpty {
                content
            } else {
                actions.reduce(AnyView(content)) { view, action in
                    AnyView(view.accessibilityAction(named: action.name, action.handler))
                }
            }
        }
    }

    extension View {
        /// Attaches normalized VoiceOver custom rotor actions (`AccessibleRowAction`)
        /// without requiring a full `AccessibleActionRow` wrapper.
        func accessibleRowActions(_ actions: [AccessibleRowAction]) -> some View {
            modifier(AccessibleRowCustomActionsModifier(
                actions: AccessibleControlsDefaults.normalizedRowActions(actions)
            ))
        }
    }

    /// Accessible >= 44pt action row supporting two modes (WCAG 2.2
    /// SC 4.1.2, SC 2.1.1, SC 2.5.8):
    /// 1. Container-row mode (`init(customActions:minHeight:content:)`):
    ///    groups child elements with `.accessibilityElement(children: .contain)`
    ///    so nested buttons remain individually focusable by VoiceOver, while
    ///    optionally exposing named `.accessibilityAction` custom rotor actions.
    /// 2. Primary + optional secondary button-row mode
    ///    (`init(accessibilityLabel:action:...)`): renders a native SwiftUI
    ///    `Button` (`.buttonStyle(.plain)`) for the primary row action, an
    ///    optional sibling `Button` for a secondary action, and a matching
    ///    `.accessibilityAction(named:)` rotor action on the primary button.
    struct AccessibleActionRow<Content: View, SecondaryLabel: View>: View {
        private struct ButtonConfig {
            let accessibilityLabel: String
            let accessibilityHint: String?
            let action: () -> Void
            let enabled: Bool
            let isSelected: Bool
            let spacing: CGFloat
            let secondaryActionName: String?
            let secondaryAccessibilityLabel: String?
            let secondaryUsesBorderedStyle: Bool
            let secondaryAction: (() -> Void)?
            let onLongPress: (() -> Void)?
        }

        let customActions: [AccessibleRowAction]
        let minHeight: CGFloat
        private let buttonConfig: ButtonConfig?
        private let content: Content
        private let secondaryLabel: SecondaryLabel

        init(
            accessibilityLabel: String,
            accessibilityHint: String? = nil,
            action: @escaping () -> Void,
            enabled: Bool = true,
            isSelected: Bool = false,
            spacing: CGFloat = 12,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
            secondaryActionName: String?,
            secondaryAccessibilityLabel: String? = nil,
            secondaryUsesBorderedStyle: Bool = false,
            secondaryAction: (() -> Void)?,
            onLongPress: (() -> Void)? = nil,
            @ViewBuilder content: () -> Content,
            @ViewBuilder secondaryLabel: () -> SecondaryLabel
        ) {
            if let secondaryAction, let secondaryActionName {
                self.customActions = AccessibleControlsDefaults.normalizedRowActions([
                    AccessibleRowAction(name: secondaryActionName, handler: secondaryAction),
                ])
            } else {
                self.customActions = []
            }
            self.minHeight = max(minHeight, AccessibleControlsDefaults.minControlRowHeight)
            self.buttonConfig = ButtonConfig(
                accessibilityLabel: accessibilityLabel,
                accessibilityHint: accessibilityHint,
                action: action,
                enabled: enabled,
                isSelected: isSelected,
                spacing: spacing,
                secondaryActionName: secondaryActionName,
                secondaryAccessibilityLabel: secondaryAccessibilityLabel,
                secondaryUsesBorderedStyle: secondaryUsesBorderedStyle,
                secondaryAction: secondaryAction,
                onLongPress: onLongPress
            )
            self.content = content()
            self.secondaryLabel = secondaryLabel()
        }

        private init(
            customActions: [AccessibleRowAction],
            minHeight: CGFloat,
            buttonConfig: ButtonConfig?,
            content: Content,
            secondaryLabel: SecondaryLabel
        ) {
            self.customActions = customActions
            self.minHeight = minHeight
            self.buttonConfig = buttonConfig
            self.content = content
            self.secondaryLabel = secondaryLabel
        }

        @ViewBuilder
        var body: some View {
            if let buttonConfig {
                HStack(spacing: buttonConfig.spacing) {
                    primaryButton(config: buttonConfig)
                    if let secondaryAction = buttonConfig.secondaryAction,
                       let secondaryActionName = buttonConfig.secondaryActionName {
                        secondaryButton(
                            action: secondaryAction,
                            label: buttonConfig.secondaryAccessibilityLabel ?? secondaryActionName,
                            usesBorderedStyle: buttonConfig.secondaryUsesBorderedStyle
                        )
                    }
                }
                .frame(minHeight: minHeight)
            } else {
                content
                    .frame(minHeight: minHeight)
                    .accessibilityElement(children: .contain)
                    .modifier(AccessibleRowCustomActionsModifier(actions: customActions))
            }
        }

        @ViewBuilder
        private func primaryButton(config: ButtonConfig) -> some View {
            let base = Button(action: config.action) {
                HStack(spacing: 0) {
                    content
                    Spacer(minLength: 0)
                }
                .frame(
                    maxWidth: .infinity,
                    minHeight: minHeight,
                    alignment: .leading
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!config.enabled)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(config.accessibilityLabel)
            .accessibilityHint(config.accessibilityHint ?? "")
            .accessibilityAddTraits(config.isSelected ? [.isButton, .isSelected] : .isButton)

            if let secondaryAction = config.secondaryAction,
               let secondaryActionName = config.secondaryActionName {
                if let onLongPress = config.onLongPress {
                    base
                        .simultaneousGesture(LongPressGesture().onEnded { _ in onLongPress() })
                        .accessibilityAction(named: Text(secondaryActionName), secondaryAction)
                } else {
                    base.accessibilityAction(named: Text(secondaryActionName), secondaryAction)
                }
            } else if let onLongPress = config.onLongPress {
                base.simultaneousGesture(LongPressGesture().onEnded { _ in onLongPress() })
            } else {
                base
            }
        }

        @ViewBuilder
        private func secondaryButton(
            action: @escaping () -> Void,
            label: String,
            usesBorderedStyle: Bool
        ) -> some View {
            if usesBorderedStyle {
                Button(action: action) {
                    secondaryLabel
                }
                .buttonStyle(.bordered)
                .frame(
                    minWidth: AccessibleControlsDefaults.minControlRowHeight,
                    minHeight: AccessibleControlsDefaults.minControlRowHeight
                )
                .accessibilityLabel(label)
            } else {
                Button(action: action) {
                    secondaryLabel
                        .frame(
                            minWidth: AccessibleControlsDefaults.minControlRowHeight,
                            minHeight: AccessibleControlsDefaults.minControlRowHeight
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
            }
        }
    }

    extension AccessibleActionRow where SecondaryLabel == EmptyView {
        init(
            customActions: [AccessibleRowAction] = [],
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
            @ViewBuilder content: () -> Content
        ) {
            self.init(
                customActions: AccessibleControlsDefaults.normalizedRowActions(customActions),
                minHeight: max(minHeight, AccessibleControlsDefaults.minControlRowHeight),
                buttonConfig: nil,
                content: content(),
                secondaryLabel: EmptyView()
            )
        }

        init(
            accessibilityLabel: String,
            accessibilityHint: String? = nil,
            action: @escaping () -> Void,
            enabled: Bool = true,
            isSelected: Bool = false,
            spacing: CGFloat = 12,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
            onLongPress: (() -> Void)? = nil,
            @ViewBuilder content: () -> Content
        ) {
            self.init(
                accessibilityLabel: accessibilityLabel,
                accessibilityHint: accessibilityHint,
                action: action,
                enabled: enabled,
                isSelected: isSelected,
                spacing: spacing,
                minHeight: minHeight,
                secondaryActionName: nil,
                secondaryAccessibilityLabel: nil,
                secondaryUsesBorderedStyle: false,
                secondaryAction: nil,
                onLongPress: onLongPress,
                content: content,
                secondaryLabel: { EmptyView() }
            )
        }
    }

    /// Accessible >= 44pt switch row merging title, optional
    /// summary, and a native Toggle into a single VoiceOver focus
    /// stop — the trunk's ThemedSwitchRow, in iOS parameters (the
    /// native Toggle already carries the toggle trait and the
    /// on/off value; the row adds the 44pt floor and the combined
    /// label).
    struct AccessibleSwitchRow: View {
        @Environment(\.linkpointTheme) private var theme
        let title: String
        let summary: String?
        @Binding var isOn: Bool
        var enabled: Bool = true
        let accessibilityLabelOverride: String?
        let accessibilityHintText: String?
        let accessibilityIdentifierText: String?

        init(
            title: String,
            isOn: Binding<Bool>,
            summary: String? = nil,
            enabled: Bool = true,
            accessibilityLabelOverride: String? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil
        ) {
            self.title = title
            self.summary = summary
            self._isOn = isOn
            self.enabled = enabled
            self.accessibilityLabelOverride = accessibilityLabelOverride
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
        }

        private var resolvedAccessibilityLabel: String {
            let base: String
            if let override = accessibilityLabelOverride, !override.isEmpty {
                base = override
            } else {
                base = title
            }
            return accessibleRowLabel(title: base, summary: summary)
        }

        var body: some View {
            Toggle(isOn: $isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .linkpointFont(.body)
                    if let summary {
                        Text(summary)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .tint(theme.scheme.primary.color)
            .disabled(!enabled)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(resolvedAccessibilityLabel)
            .accessibilityValue(isOn ? "On" : "Off")
            .optionalAccessibilityHint(accessibilityHintText)
            .optionalAccessibilityIdentifier(accessibilityIdentifierText)
        }
    }

    /// Accessible >= 44pt inline toggle for multi-control rows (e.g.,
    /// rows that pair a toggle with sibling edit/delete/clear buttons).
    /// Enforces the 44pt minimum hit target and requires an explicit
    /// accessibility label without swallowing adjacent sibling buttons
    /// into the same VoiceOver focus stop.
    struct AccessibleInlineToggle: View {
        let title: String?
        @Binding var isOn: Bool
        let accessibilityLabelText: String
        var enabled: Bool = true
        let accessibilityHintText: String?
        let accessibilityIdentifierText: String?

        init(
            title: String? = nil,
            isOn: Binding<Bool>,
            accessibilityLabel: String,
            enabled: Bool = true,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil
        ) {
            precondition(!accessibilityLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                         "AccessibleInlineToggle requires a non-empty accessibilityLabel")
            self.title = title
            self._isOn = isOn
            self.accessibilityLabelText = accessibilityLabel
            self.enabled = enabled
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
        }

        @ViewBuilder
        private var toggleControl: some View {
            if let title, !title.isEmpty {
                Toggle(title, isOn: $isOn)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            } else {
                Toggle("", isOn: $isOn)
                    .labelsHidden()
                    .fixedSize()
                    .frame(
                        minWidth: AccessibleControlsDefaults.minControlRowHeight,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
            }
        }

        var body: some View {
            toggleControl
                .disabled(!enabled)
                .accessibilityLabel(accessibilityLabelText)
                .accessibilityValue(isOn ? "On" : "Off")
                .optionalAccessibilityHint(accessibilityHintText)
                .optionalAccessibilityIdentifier(accessibilityIdentifierText)
        }
    }

    /// Accessible >= 44pt checkbox row merging title, optional
    /// summary, and a check indicator into a single VoiceOver
    /// focus stop — the trunk's ThemedCheckboxRow, in iOS
    /// parameters. iOS has no checkbox control (ToggleStyle
    /// .checkbox is macOS-only), so the row is a Button with the
    /// toggle trait and an On/Off value — the same single stop,
    /// the same state announcement.
    struct AccessibleCheckboxRow: View {
        let title: String
        let summary: String?
        @Binding var isChecked: Bool
        var enabled: Bool = true

        init(
            title: String, isChecked: Binding<Bool>,
            summary: String? = nil, enabled: Bool = true
        ) {
            self.title = title
            self.summary = summary
            self._isChecked = isChecked
            self.enabled = enabled
        }

        var body: some View {
            Button {
                isChecked.toggle()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                        .foregroundStyle(enabled ? .primary : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .linkpointFont(.body)
                        if let summary {
                            Text(summary)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibleRowLabel(title: title, summary: summary))
            .accessibilityValue(isChecked ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
        }
    }

    /// Accessible >= 44pt radio option row merging title, optional
    /// summary, and a radio indicator into a single VoiceOver
    /// focus stop — the trunk's ThemedRadioRow, in iOS parameters.
    /// Wrap groups of AccessibleRadioRow in a container with a
    /// group label; the selected row carries the isSelected trait
    /// (no selectableGroup API on iOS — the group is the container).
    struct AccessibleRadioRow: View {
        let title: String
        let summary: String?
        let isSelected: Bool
        let onSelect: () -> Void
        var enabled: Bool = true

        init(
            title: String, isSelected: Bool, onSelect: @escaping () -> Void,
            summary: String? = nil, enabled: Bool = true
        ) {
            self.title = title
            self.summary = summary
            self.isSelected = isSelected
            self.onSelect = onSelect
            self.enabled = enabled
        }

        var body: some View {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(enabled ? .primary : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .linkpointFont(.body)
                            .fontWeight(isSelected ? .bold : .regular)
                        if let summary {
                            Text(summary)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(accessibleRowLabel(title: title, summary: summary))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        }
    }

    /// Accessible labeled slider exposing the label and a
    /// domain-formatted value (`%`, `°`, `MB`, `mm`, `m`, `x`, or a
    /// custom formatter) so VoiceOver announces both the control's
    /// name and a real-world value instead of a raw float — the
    /// trunk's ThemedLabeledSlider, in iOS parameters (WCAG 2.2
    /// SC 4.1.2). Decorative header and summary Text views are hidden
    /// from VoiceOver so each slider creates one semantic focus stop
    /// carrying `.accessibilityLabel`, `.accessibilityValue`, and
    /// optional `.accessibilityHint`.
    struct AccessibleLabeledSlider<V: BinaryFloatingPoint>: View where V.Stride: BinaryFloatingPoint {
        let label: String
        @Binding var value: V
        let range: ClosedRange<V>
        let step: V.Stride?
        let summary: String?
        var enabled: Bool = true
        let accessibilityLabelOverride: String?
        let accessibilityHintText: String?
        let accessibilityIdentifierText: String?
        let onEditingChanged: ((Bool) -> Void)?
        let valueFormatter: (V) -> String

        init(
            label: String,
            value: Binding<V>,
            range: ClosedRange<V> = 0 ... 1,
            step: V.Stride? = nil,
            unit: SliderValueUnit = .percent,
            summary: String? = nil,
            enabled: Bool = true,
            accessibilityLabelOverride: String? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            onEditingChanged: ((Bool) -> Void)? = nil
        ) {
            self.label = label
            self._value = value
            self.range = range
            self.step = step
            self.summary = summary
            self.enabled = enabled
            self.accessibilityLabelOverride = accessibilityLabelOverride
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.onEditingChanged = onEditingChanged
            self.valueFormatter = { v in
                AccessibleControlsDefaults.formatSliderValue(Float(v), unit: unit)
            }
        }

        init(
            label: String,
            value: Binding<V>,
            range: ClosedRange<V> = 0 ... 1,
            step: V.Stride? = nil,
            summary: String? = nil,
            enabled: Bool = true,
            accessibilityLabelOverride: String? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            onEditingChanged: ((Bool) -> Void)? = nil,
            formatValue: @escaping (V) -> String
        ) {
            self.label = label
            self._value = value
            self.range = range
            self.step = step
            self.summary = summary
            self.enabled = enabled
            self.accessibilityLabelOverride = accessibilityLabelOverride
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.onEditingChanged = onEditingChanged
            self.valueFormatter = formatValue
        }

        init(
            label: String,
            value: Binding<V>,
            range: ClosedRange<V> = 0 ... 1,
            unit: SliderValueUnit = .percent,
            step: V.Stride? = nil,
            summary: String? = nil,
            enabled: Bool = true,
            accessibilityLabelOverride: String? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            formattedValueOverride: String,
            onEditingChanged: ((Bool) -> Void)? = nil
        ) {
            self.label = label
            self._value = value
            self.range = range
            self.step = step
            self.summary = summary
            self.enabled = enabled
            self.accessibilityLabelOverride = accessibilityLabelOverride
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.onEditingChanged = onEditingChanged
            self.valueFormatter = { v in
                formattedValueOverride.isEmpty
                    ? AccessibleControlsDefaults.formatSliderValue(Float(v), unit: unit)
                    : formattedValueOverride
            }
        }

        private var formattedValue: String {
            valueFormatter(value)
        }

        private var resolvedAccessibilityLabel: String {
            if let override = accessibilityLabelOverride, !override.isEmpty {
                return override
            }
            return label
        }

        private var resolvedAccessibilityHint: String? {
            if let hint = accessibilityHintText, !hint.isEmpty {
                return hint
            }
            if let summary, !summary.isEmpty {
                return summary
            }
            return nil
        }

        @ViewBuilder
        private var sliderControl: some View {
            if let step {
                Slider(
                    value: $value,
                    in: range,
                    step: step,
                    onEditingChanged: { editing in onEditingChanged?(editing) }
                )
            } else {
                Slider(
                    value: $value,
                    in: range,
                    onEditingChanged: { editing in onEditingChanged?(editing) }
                )
            }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(label)
                        .linkpointFont(.subheadline)
                        .accessibilityHidden(true)
                    Spacer()
                    Text(formattedValue)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .accessibilityHidden(true)
                }
                if let summary {
                    Text(summary)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                sliderControl
                    .disabled(!enabled)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityLabel(resolvedAccessibilityLabel)
                    .accessibilityValue(formattedValue)
                    .optionalAccessibilityHint(resolvedAccessibilityHint)
                    .optionalAccessibilityIdentifier(accessibilityIdentifierText)
            }
        }
    }

    // MARK: - Accessible labeled text & secure fields (WCAG 2.2 SC 3.3.2, 1.3.1, 4.1.2, 2.5.3)

    private enum AccessibleFieldText {
        case string(String)
        case localized(LocalizedStringKey)

        var textView: Text {
            switch self {
            case .string(let value):
                Text(value)
            case .localized(let key):
                Text(key)
            }
        }
    }

    private extension View {
        @ViewBuilder
        func accessibleFieldLabel(_ label: AccessibleFieldText) -> some View {
            switch label {
            case .string(let value):
                self.accessibilityLabel(value)
            case .localized(let key):
                self.accessibilityLabel(key)
            }
        }
    }

    /// Generic container rendering a persistent visible caption label directly
    /// above an input control so field context never disappears once text is
    /// entered (WCAG 2.2 SC 3.3.2 G131/G162, SC 1.3.1, SC 4.1.2, SC 2.5.3 G208).
    /// The decorative visible label is hidden from VoiceOver and an explicit
    /// accessibility label plus 44pt minimum touch-target height are attached
    /// to the input control so each field remains a single VoiceOver focus stop.
    struct AccessibleLabeledField<Content: View>: View {
        private let label: AccessibleFieldText
        private let accessibilityLabelText: AccessibleFieldText
        private let accessibilityHintText: String?
        private let accessibilityIdentifierText: String?
        private let minHeight: CGFloat
        private let content: Content

        init(
            _ label: String,
            accessibilityLabel: String? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
            @ViewBuilder content: () -> Content
        ) {
            self.label = .string(label)
            if let accessibilityLabel, !accessibilityLabel.isEmpty {
                self.accessibilityLabelText = .string(accessibilityLabel)
            } else {
                self.accessibilityLabelText = .string(label)
            }
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.minHeight = max(minHeight, AccessibleControlsDefaults.minControlRowHeight)
            self.content = content()
        }

        init(
            _ label: LocalizedStringKey,
            accessibilityLabel: LocalizedStringKey? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
            @ViewBuilder content: () -> Content
        ) {
            self.label = .localized(label)
            self.accessibilityLabelText = .localized(accessibilityLabel ?? label)
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.minHeight = max(minHeight, AccessibleControlsDefaults.minControlRowHeight)
            self.content = content()
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                label.textView
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                content
                    .frame(minHeight: minHeight)
                    .accessibleFieldLabel(accessibilityLabelText)
                    .optionalAccessibilityHint(accessibilityHintText)
                    .optionalAccessibilityIdentifier(accessibilityIdentifierText)
            }
        }
    }

    /// Convenience labeled `TextField` that displays a persistent visible caption
    /// above the input control, enforces the 44pt minimum hit-target height, and
    /// attaches matching programmatic accessibility metadata.
    struct AccessibleLabeledTextField: View {
        private let label: AccessibleFieldText
        private let prompt: AccessibleFieldText
        @Binding private var text: String
        private let axis: Axis
        private let accessibilityLabelText: AccessibleFieldText
        private let accessibilityHintText: String?
        private let accessibilityIdentifierText: String?
        private let minHeight: CGFloat
        private let bevelEnabled: Bool
        private let bevelIsRectangular: Bool
        private let bevelCornerSmallPt: CGFloat?

        init(
            _ label: String,
            text: Binding<String>,
            prompt: String? = nil,
            axis: Axis = .horizontal,
            accessibilityLabel: String? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
            bevelEnabled: Bool = false,
            bevelIsRectangular: Bool = false,
            bevelCornerSmallPt: CGFloat? = nil
        ) {
            self.label = .string(label)
            self.prompt = .string(prompt ?? label)
            self._text = text
            self.axis = axis
            if let accessibilityLabel, !accessibilityLabel.isEmpty {
                self.accessibilityLabelText = .string(accessibilityLabel)
            } else {
                self.accessibilityLabelText = .string(label)
            }
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.minHeight = max(minHeight, AccessibleControlsDefaults.minControlRowHeight)
            self.bevelEnabled = bevelEnabled
            self.bevelIsRectangular = bevelIsRectangular
            self.bevelCornerSmallPt = bevelCornerSmallPt
        }

        init(
            _ label: LocalizedStringKey,
            text: Binding<String>,
            prompt: LocalizedStringKey? = nil,
            axis: Axis = .horizontal,
            accessibilityLabel: LocalizedStringKey? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
            bevelEnabled: Bool = false,
            bevelIsRectangular: Bool = false,
            bevelCornerSmallPt: CGFloat? = nil
        ) {
            self.label = .localized(label)
            self.prompt = .localized(prompt ?? label)
            self._text = text
            self.axis = axis
            self.accessibilityLabelText = .localized(accessibilityLabel ?? label)
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.minHeight = max(minHeight, AccessibleControlsDefaults.minControlRowHeight)
            self.bevelEnabled = bevelEnabled
            self.bevelIsRectangular = bevelIsRectangular
            self.bevelCornerSmallPt = bevelCornerSmallPt
        }

        @ViewBuilder
        private var textFieldControl: some View {
            switch prompt {
            case .string(let promptText):
                TextField(promptText, text: $text, axis: axis)
            case .localized(let promptKey):
                TextField(promptKey, text: $text, axis: axis)
            }
        }

        // Bevel per-field adoption (s2157):
        // opt-in only. A nil corner keeps
        // every existing call site on the
        // plain well; a call site that
        // forwards its pack geometry gets
        // the s2066 text-field bevel host
        // (sunken, rimless) on the field
        // control itself, inside the
        // min-height frame so the overlay
        // matches the well, with the
        // visible label outside it -- per
        // field, not to the form. The
        // s2063 gate keeps non-skeuomorph
        // packs unchanged; the overlay is
        // decorative and
        // hit-test-transparent.
        @ViewBuilder
        private var textFieldWell: some View {
            if let bevelCornerSmallPt {
                textFieldControl
                    .frame(minHeight: minHeight)
                    .textFieldWellBevelHost(
                        enabled: bevelEnabled,
                        isRectangular: bevelIsRectangular,
                        cornerSmallPt: bevelCornerSmallPt)
            } else {
                textFieldControl
                    .frame(minHeight: minHeight)
            }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                label.textView
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                textFieldWell
                    .accessibleFieldLabel(accessibilityLabelText)
                    .optionalAccessibilityHint(accessibilityHintText)
                    .optionalAccessibilityIdentifier(accessibilityIdentifierText)
            }
        }
    }

    /// Convenience labeled `SecureField` that displays a persistent visible caption
    /// above the secure input control, enforces the 44pt minimum hit-target height,
    /// and attaches matching programmatic accessibility metadata.
    struct AccessibleLabeledSecureField: View {
        private let label: AccessibleFieldText
        private let prompt: AccessibleFieldText
        @Binding private var text: String
        private let accessibilityLabelText: AccessibleFieldText
        private let accessibilityHintText: String?
        private let accessibilityIdentifierText: String?
        private let minHeight: CGFloat

        init(
            _ label: String,
            text: Binding<String>,
            prompt: String? = nil,
            accessibilityLabel: String? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight
        ) {
            self.label = .string(label)
            self.prompt = .string(prompt ?? label)
            self._text = text
            if let accessibilityLabel, !accessibilityLabel.isEmpty {
                self.accessibilityLabelText = .string(accessibilityLabel)
            } else {
                self.accessibilityLabelText = .string(label)
            }
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.minHeight = max(minHeight, AccessibleControlsDefaults.minControlRowHeight)
        }

        init(
            _ label: LocalizedStringKey,
            text: Binding<String>,
            prompt: LocalizedStringKey? = nil,
            accessibilityLabel: LocalizedStringKey? = nil,
            accessibilityHint: String? = nil,
            accessibilityIdentifier: String? = nil,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight
        ) {
            self.label = .localized(label)
            self.prompt = .localized(prompt ?? label)
            self._text = text
            self.accessibilityLabelText = .localized(accessibilityLabel ?? label)
            self.accessibilityHintText = accessibilityHint
            self.accessibilityIdentifierText = accessibilityIdentifier
            self.minHeight = max(minHeight, AccessibleControlsDefaults.minControlRowHeight)
        }

        @ViewBuilder
        private var secureFieldControl: some View {
            switch prompt {
            case .string(let promptText):
                SecureField(promptText, text: $text)
            case .localized(let promptKey):
                SecureField(promptKey, text: $text)
            }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                label.textView
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                secureFieldControl
                    .frame(minHeight: minHeight)
                    .accessibleFieldLabel(accessibilityLabelText)
                    .optionalAccessibilityHint(accessibilityHintText)
                    .optionalAccessibilityIdentifier(accessibilityIdentifierText)
            }
        }
    }

    /// Accessible wrapper around a cached panel view (such as the docked
    /// minimap corner) that exposes a native SwiftUI `Button` role and
    /// an explicit accessibility label without rebuilding the cached
    /// panel view (WCAG 2.2 SC 4.1.2, SC 2.1.1, SC 2.5.8).
    struct AccessiblePanelTrigger<Content: View>: View {
        let accessibilityLabel: String
        let action: () -> Void
        let content: Content

        init(
            accessibilityLabel: String,
            action: @escaping () -> Void,
            @ViewBuilder content: () -> Content
        ) {
            self.accessibilityLabel = accessibilityLabel
            self.action = action
            self.content = content()
        }

        var body: some View {
            Button(action: action) {
                content
                    .allowsHitTesting(false)
                    .frame(
                        minWidth: AccessibleControlsDefaults.minControlRowHeight,
                        minHeight: AccessibleControlsDefaults.minControlRowHeight
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(LinkpointFocusableButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(.isButton)
        }
    }

    extension View {
        /// Enforces the iOS 44pt minimum touch-target floor (Apple HIG,
        /// WCAG 2.2 SC 2.5.8 / SC 2.5.5) and attaches `.contentShape(Rectangle())`
        /// so the full target area receives taps.
        func linkpointTouchTarget(
            minWidth: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
            minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight
        ) -> some View {
            frame(minWidth: minWidth, minHeight: minHeight)
                .contentShape(Rectangle())
        }
    }

    /// Reusable single-pointer, keyboard-focusable Move Up / Move Down
    /// reorder controls sized to at least 48pt (WCAG 2.2 SC 2.5.7, SC 2.1.1,
    /// SC 2.5.8). Uses `.buttonStyle(.bordered)` so taps inside SwiftUI `Form`
    /// rows target individual buttons and native focus rings remain intact.
    struct AccessibleReorderButtons: View {
        let canMoveUp: Bool
        let canMoveDown: Bool
        let moveUpLabel: String
        let moveDownLabel: String
        let moveUpIdentifier: String?
        let moveDownIdentifier: String?
        let onMoveUp: () -> Void
        let onMoveDown: () -> Void

        init(
            canMoveUp: Bool,
            canMoveDown: Bool,
            moveUpLabel: String,
            moveDownLabel: String,
            moveUpIdentifier: String? = nil,
            moveDownIdentifier: String? = nil,
            onMoveUp: @escaping () -> Void,
            onMoveDown: @escaping () -> Void
        ) {
            self.canMoveUp = canMoveUp
            self.canMoveDown = canMoveDown
            self.moveUpLabel = moveUpLabel
            self.moveDownLabel = moveDownLabel
            self.moveUpIdentifier = moveUpIdentifier
            self.moveDownIdentifier = moveDownIdentifier
            self.onMoveUp = onMoveUp
            self.onMoveDown = onMoveDown
        }

        var body: some View {
            HStack(spacing: 8) {
                Button(action: onMoveUp) {
                    Image(systemName: "arrow.up")
                }
                .buttonStyle(.bordered)
                .disabled(!canMoveUp)
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityLabel(moveUpLabel)
                .optionalAccessibilityIdentifier(moveUpIdentifier)

                Button(action: onMoveDown) {
                    Image(systemName: "arrow.down")
                }
                .buttonStyle(.bordered)
                .disabled(!canMoveDown)
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityLabel(moveDownLabel)
                .optionalAccessibilityIdentifier(moveDownIdentifier)
            }
        }
    }

#endif

#if canImport(SwiftUI)

    /// Accessible >= 44pt filter / preset chip conveying selection via
    /// non-color cues (checkmark icon, bold text, heavier border) plus
    /// the `.isSelected` accessibility trait (WCAG 1.4.1, 4.1.2, 2.5.8).
    struct AccessibleFilterChip: View {
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.isEnabled) private var isEnabled
        let label: String
        let isSelected: Bool
        var tint: Color = .accentColor
        var isFullWidth: Bool = false
        var minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight
        var accessibilityLabelText: String?
        /// Entity this chip acts on (mirror cycle 477): when set and
        /// no explicit accessibility label is given, the spoken name
        /// is entity-qualified ("Friends, Maya Vance") while the
        /// visible text stays `label` alone.
        var entityName: String?
        var fallbackEntity: String = ""
        let action: () -> Void

        init(
            label: String,
            isSelected: Bool,
            tint: Color = .accentColor,
            isFullWidth: Bool = false,
            minHeight: CGFloat? = nil,
            accessibilityLabel: String? = nil,
            entityName: String? = nil,
            fallbackEntity: String = "",
            action: @escaping () -> Void
        ) {
            self.label = label
            self.isSelected = isSelected
            self.tint = tint
            self.isFullWidth = isFullWidth
            self.minHeight = AccessibleControlsDefaults.resolvedControlMinHeight(minHeight)
            self.accessibilityLabelText = accessibilityLabel
            self.entityName = entityName
            self.fallbackEntity = fallbackEntity
            self.action = action
        }

        private var spokenLabel: String {
            accessibilityLabelText ?? AccessibleControlsDefaults.formatEntityActionLabel(
                action: label, entity: entityName, fallbackEntity: fallbackEntity
            )
        }

        private var foregroundColor: Color {
            if !isEnabled {
                return .secondary
            }
            return isSelected ? tint : .primary
        }

        private var backgroundColor: Color {
            if !isEnabled {
                return theme.scheme.surfaceVariant.color.opacity(0.55)
            }
            return isSelected ? tint.opacity(0.15) : theme.scheme.surfaceVariant.color
        }

        private var borderColor: Color {
            if !isEnabled {
                return separatorBorderColor
            }
            return isSelected ? tint : separatorBorderColor
        }

        var body: some View {
            Button(action: action) {
                HStack(spacing: 6) {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .linkpointFont(.caption)
                            .fontWeight(.bold)
                            .accessibilityHidden(true)
                    }
                    Text(label)
                        .linkpointFont(.subheadline)
                        .fontWeight(isSelected ? .semibold : .regular)
                }
                .padding(.horizontal, 12)
                .frame(
                    minWidth: AccessibleControlsDefaults.minControlRowHeight,
                    maxWidth: isFullWidth ? .infinity : nil,
                    minHeight: minHeight
                )
                .foregroundStyle(foregroundColor)
                .background(
                    backgroundColor,
                    in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                        .stroke(borderColor, lineWidth: isSelected ? 2 : 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            }
            .buttonStyle(LinkpointFocusableButtonStyle(cornerRadius: 10))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(spokenLabel)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        }

        private var separatorBorderColor: Color {
            #if canImport(UIKit)
                Color(.separator)
            #else
                theme.scheme.outlineVariant.color
            #endif
        }
    }

    /// Accessible >= 44pt copy button with a required context-aware
    /// subject for `.accessibilityLabel("Copy \(subject)")` and a polite
    /// `"Copied \(subject)"` VoiceOver announcement (WCAG 2.5.8, 4.1.2, 4.1.3).
    struct AccessibleCopyButton: View {
        let title: String
        let copiedTitle: String
        let subject: String
        let valueToCopy: String
        @State private var copied = false

        init(
            title: String = "Copy",
            copiedTitle: String = "Copied",
            subject: String,
            valueToCopy: String
        ) {
            self.title = title
            self.copiedTitle = copiedTitle
            self.subject = subject
            self.valueToCopy = valueToCopy
        }

        var body: some View {
            Button {
                PlatformBridge.copyToClipboard(valueToCopy)
                copied = true
                LinkpointAccessibilityAnnouncer.announcePolite(
                    AccessibleControlsDefaults.copyButtonAnnouncement(subject: subject)
                )
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .accessibilityHidden(true)
                    Text(copied ? copiedTitle : title)
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(AccessibleControlsDefaults.copyButtonLabel(subject: subject))
            .accessibilityValue(copied ? copiedTitle : "")
        }
    }

    /// Accessible error banner pairing a warning symbol and explicit
    /// "Error:" text prefix with an assertive live-region alert
    /// (WCAG 3.3.1, 1.4.1, 4.1.3).
    struct AccessibleErrorBanner: View {
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset

        let message: String
        let role: LinkpointStatusRole
        var tint: Color?

        init(message: String, role: LinkpointStatusRole = .error, tint: Color? = nil) {
            self.message = message
            self.role = role
            self.tint = tint
        }

        private var resolvedTint: Color {
            tint ?? theme.statusColor(
                role,
                colourblindPreset: colourblindPreset,
                highContrast: highContrast
            )
        }

        private var bannerText: String {
            AccessibleControlsDefaults.errorBannerText(message)
        }

        var body: some View {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(resolvedTint)
                    .accessibilityHidden(true)
                Text(bannerText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(resolvedTint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(bannerText)
            .linkpointAssertiveAlert(bannerText)
        }
    }

    /// Non-colour status pill (mirror cycle 477, Android PR #182
    /// `ThemedStatusBadge` in iOS parameters): contrast-verified
    /// border + tone icon + text label, one combined VoiceOver stop
    /// whose label is the badge name and whose value is the state —
    /// status is never conveyed by colour alone (WCAG 2.2 SC 1.4.1,
    /// 4.1.2). Colours resolve from the live theme; `ok`/`warn` come
    /// from `theme.extra`, not the scheme.
    struct AccessibleStatusBadge: View {
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset

        let label: String
        var tone: StatusBadgeTone = .neutral
        /// Spoken state when it differs from the visible label;
        /// nil speaks the label itself as the value.
        var stateDescriptionText: String?
        var showsIcon: Bool = true

        private var colors: StatusBadgeColors {
            AccessibleControlsDefaults.resolveStatusBadgeColors(
                tone: tone,
                surface: theme.scheme.surface,
                surfaceVariant: theme.scheme.surfaceVariant,
                onSurface: theme.scheme.onSurface,
                onSurfaceVariant: theme.scheme.onSurfaceVariant,
                primary: theme.scheme.primary,
                error: theme.scheme.error,
                ok: theme.extra.ok,
                warn: theme.extra.warn,
                outlineVariant: theme.scheme.outlineVariant,
                highContrast: theme.highContrast || highContrast,
                colourblindPreset: colourblindPreset
            )
        }

        var body: some View {
            let semantics = AccessibleControlsDefaults.statusSemantics(
                label: label, state: stateDescriptionText ?? label
            )
            HStack(spacing: 4) {
                if showsIcon {
                    Image(systemName: tone.systemImage)
                        .linkpointFont(.caption)
                        .foregroundStyle(colors.iconTint.color)
                        .accessibilityHidden(true)
                }
                Text(label)
                    .linkpointFont(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(colors.textTint.color)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(colors.containerColor.color, in: Capsule())
            .overlay {
                Capsule().stroke(colors.borderColor.color, lineWidth: 1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(semantics.label ?? label)
            .accessibilityValue(semantics.value)
            .accessibilityAddTraits(.isStaticText)
        }
    }

    /// Host view for `ThemedInlineStatusBannerPolicy`
    /// (mirror cycle 1146; Android
    /// `ThemedInlineStatusBanner` @0d78ca6e): resolves
    /// the container source through the live scheme
    /// (subtle tint at its AA-searched alpha, else
    /// `surfaceContainerLow`), strokes the border only
    /// when the style carries one, and lays out
    /// icon/message/trailing in one row with an
    /// optional full-width bottom action. iOS
    /// parameters: single-window width, safe areas stay
    /// the caller's, Dynamic Type text, and the
    /// trailing/bottom actions keep their own VoiceOver
    /// stops and 44 pt targets (Android merges
    /// descendants; iOS must not swallow interactive
    /// children) -- the live-region announcement still
    /// fires assertive for error, polite otherwise.
    struct ThemedInlineStatusBanner<
        Trailing: View, Bottom: View
    >: View {
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast)
        private var envHighContrast
        @Environment(\.linkpointColourblindPreset)
        private var colourblindPreset

        let message: String
        var tone: StatusBadgeTone = .error
        var showsIcon: Bool = true
        var announcementOverride:
            LinkpointAnnouncementPriority?
        /// Custom spoken text, parity with
        /// `AccessibleStatusBanner.announcement`; nil or
        /// blank speaks the visible message.
        var announcement: String?
        /// False for a banner restored after scene or
        /// process recreation: it renders without
        /// re-announcing feedback VoiceOver already
        /// heard (mirror cycle 728 parity).
        var announceInitial: Bool = true
        /// Message text style, parity with
        /// `AccessibleStatusBanner.font`: an adopting
        /// call site keeps its incumbent size (session
        /// 2071, upload banners at .body) instead of
        /// silently shrinking to the host default.
        /// Rendered through linkpointFont so theme
        /// typography and UI font scale apply.
        var font: LinkpointTextStyle = .subheadline
        let hasTrailingAction: Bool
        let hasBottomAction: Bool
        let trailingAction: () -> Trailing
        let bottomAction: () -> Bottom

        init(
            message: String,
            tone: StatusBadgeTone = .error,
            showsIcon: Bool = true,
            announcementOverride:
                LinkpointAnnouncementPriority? = nil,
            announcement: String? = nil,
            announceInitial: Bool = true,
            font: LinkpointTextStyle = .subheadline,
            hasTrailingAction: Bool = true,
            hasBottomAction: Bool = true,
            @ViewBuilder trailingAction:
                @escaping () -> Trailing,
            @ViewBuilder bottomAction:
                @escaping () -> Bottom
        ) {
            self.message = message
            self.tone = tone
            self.showsIcon = showsIcon
            self.announcementOverride =
                announcementOverride
            self.announcement = announcement
            self.announceInitial = announceInitial
            self.font = font
            self.hasTrailingAction = hasTrailingAction
            self.hasBottomAction = hasBottomAction
            self.trailingAction = trailingAction
            self.bottomAction = bottomAction
        }

        private var style:
            ThemedInlineStatusBannerPolicy.Style {
            ThemedInlineStatusBannerPolicy.resolveStyle(
                tone: tone,
                card: theme.layout.semanticLook.card,
                highContrast: theme.highContrast
                    || envHighContrast,
                error: theme.scheme.error,
                warn: theme.extra.warn,
                ok: theme.extra.ok,
                primary: theme.scheme.primary,
                outlineVariant:
                    theme.scheme.outlineVariant,
                onSurface: theme.scheme.onSurface,
                onSurfaceVariant:
                    theme.scheme.onSurfaceVariant,
                colourblindPreset: colourblindPreset)
        }

        private var layout:
            ThemedInlineStatusBannerPolicy.Layout {
            let tokens = theme.layout.densityTokens()
            return ThemedInlineStatusBannerPolicy
                .layout(
                    hasTrailingAction: hasTrailingAction,
                    hasBottomAction: hasBottomAction,
                    hasIcon: showsIcon,
                    screenPaddingPt: tokens?
                        .screenPaddingPt
                        ?? Double(theme.layout.spacingUnit),
                    listSpacingPt: tokens?
                        .listSpacingPt
                        ?? Double(theme.layout.spacingUnit))
        }

        private var containerColor: Color {
            switch style.containerSource {
            case .subtleErrorTint:
                let tint = theme.scheme
                    .subtleContainerTint(tone: .error)
                return tint.color.color
                    .opacity(tint.alpha)
            case .subtlePrimaryTint:
                let tint = theme.scheme
                    .subtleContainerTint(tone: .primary)
                return tint.color.color
                    .opacity(tint.alpha)
            case .surfaceContainerLow:
                return theme.scheme
                    .surfaceContainerLow.color
            }
        }

        private var cornerRadius: CGFloat {
            CGFloat(
                ThemedInlineStatusBannerPolicy
                    .cornerRadiusPt(
                        shapeSource: style.shapeSource,
                        cornerSmallPt: Double(
                            theme.layout.cornerSmall),
                        cornerMediumPt: Double(
                            theme.layout.cornerMedium)))
        }

        private var banner: some View {
            let shape = RoundedRectangle(
                cornerRadius: cornerRadius,
                style: .continuous)
            return VStack(
                alignment: .leading,
                spacing: CGFloat(layout.rowSpacingPt)
            ) {
                HStack(
                    alignment: .center,
                    spacing: CGFloat(
                        layout.rowSpacingPt)
                ) {
                    if layout.showsIcon {
                        Image(systemName: tone.systemImage)
                            .font(.system(
                                size: CGFloat(
                                    layout.iconSizePt)))
                            .foregroundStyle(
                                style.iconTint.color)
                            .frame(
                                width: CGFloat(
                                    layout.iconSizePt),
                                height: CGFloat(
                                    layout.iconSizePt))
                            .accessibilityHidden(true)
                    }
                    Text(message)
                        .linkpointFont(font)
                        .foregroundStyle(
                            style.contentColor.color)
                        .fixedSize(
                            horizontal: false,
                            vertical: true)
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading)
                    trailingAction()
                }
                bottomAction()
            }
            .padding(
                .horizontal,
                CGFloat(layout.horizontalPaddingPt))
            .padding(
                .vertical,
                CGFloat(layout.verticalPaddingPt))
            .frame(maxWidth: .infinity)
            .background(containerColor, in: shape)
            .overlay {
                if let border = style.borderColor {
                    shape.stroke(
                        border.color,
                        lineWidth: theme
                            .effectiveCardBorderWidth)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(message)
        }

        private var spokenText: String {
            ThemedInlineStatusBannerPolicy.spokenText(
                message: message,
                announcement: announcement)
        }

        var body: some View {
            if ThemedInlineStatusBannerPolicy
                .announcementPriority(
                    tone: tone,
                    override: announcementOverride)
                == .assertive {
                banner.linkpointAssertiveAlert(
                    spokenText,
                    announceInitial: announceInitial)
            } else {
                banner.linkpointPoliteStatus(
                    spokenText,
                    announceInitial: announceInitial)
            }
        }
    }

    extension ThemedInlineStatusBanner
    where Trailing == EmptyView, Bottom == EmptyView {
        init(
            message: String,
            tone: StatusBadgeTone = .error,
            showsIcon: Bool = true,
            announcementOverride:
                LinkpointAnnouncementPriority? = nil,
            announcement: String? = nil,
            announceInitial: Bool = true,
            font: LinkpointTextStyle = .subheadline
        ) {
            self.init(
                message: message, tone: tone,
                showsIcon: showsIcon,
                announcementOverride:
                    announcementOverride,
                announcement: announcement,
                announceInitial: announceInitial,
                font: font,
                hasTrailingAction: false,
                hasBottomAction: false,
                trailingAction: { EmptyView() },
                bottomAction: { EmptyView() })
        }
    }

    extension ThemedInlineStatusBanner
    where Bottom == EmptyView {
        init(
            message: String,
            tone: StatusBadgeTone = .error,
            showsIcon: Bool = true,
            announcementOverride:
                LinkpointAnnouncementPriority? = nil,
            announcement: String? = nil,
            announceInitial: Bool = true,
            font: LinkpointTextStyle = .subheadline,
            @ViewBuilder trailingAction:
                @escaping () -> Trailing
        ) {
            self.init(
                message: message, tone: tone,
                showsIcon: showsIcon,
                announcementOverride:
                    announcementOverride,
                announcement: announcement,
                announceInitial: announceInitial,
                font: font,
                hasTrailingAction: true,
                hasBottomAction: false,
                trailingAction: trailingAction,
                bottomAction: { EmptyView() })
        }
    }

    extension ThemedInlineStatusBanner
    where Trailing == EmptyView {
        init(
            message: String,
            tone: StatusBadgeTone = .error,
            showsIcon: Bool = true,
            announcementOverride:
                LinkpointAnnouncementPriority? = nil,
            announcement: String? = nil,
            announceInitial: Bool = true,
            font: LinkpointTextStyle = .subheadline,
            @ViewBuilder bottomAction:
                @escaping () -> Bottom
        ) {
            self.init(
                message: message, tone: tone,
                showsIcon: showsIcon,
                announcementOverride:
                    announcementOverride,
                announcement: announcement,
                announceInitial: announceInitial,
                font: font,
                hasTrailingAction: false,
                hasBottomAction: true,
                trailingAction: { EmptyView() },
                bottomAction: bottomAction)
        }
    }

    // MARK: - Shared interaction guardrails

    /// Adds a keyboard-accessory `Done` button above `.numberPad` (or any
    /// numeric keypad lacking a return key) so users can always dismiss the
    /// keyboard in one tap to reach primary action buttons.
    struct NumericKeyboardDismissModifier: ViewModifier {
        let onDismiss: () -> Void

        func body(content: Content) -> some View {
            #if canImport(UIKit)
                content.toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(L10n.Shell.Common.done.key) {
                            onDismiss()
                        }
                        .accessibilityIdentifier("keyboard_done_button")
                    }
                }
            #else
                content
            #endif
        }
    }

    extension View {
        /// Attaches a shared `Done` toolbar button above numeric keypads.
        func numericKeyboardDismissToolbar(onDismiss: @escaping () -> Void) -> some View {
            modifier(NumericKeyboardDismissModifier(onDismiss: onDismiss))
        }
    }

    /// Accessible >= 44pt copy button that copies `valueToCopy` to the system
    /// pasteboard, announces the copy politely to VoiceOver, and automatically
    /// resets its label from `copiedTitle` back to `title` after 2 seconds
    /// using a cancellable Swift concurrency `Task`.
    struct TimedCopyButton: View {
        let valueToCopy: String
        var title: String = "Copy"
        var copiedTitle: String = "Copied"
        var subject: String?
        var enabled: Bool = true
        var resetDelayNanoseconds: UInt64 = TimedCopyDefaults.resetDelayNanoseconds

        @State private var copyState = TimedCopyState()
        @State private var resetTask: Task<Void, Never>?

        private var announcementText: String {
            if let subject {
                return AccessibleControlsDefaults.copyButtonAnnouncement(subject: subject)
            }
            return copiedTitle
        }

        private var accessibilityLabelText: String {
            if let subject {
                return AccessibleControlsDefaults.copyButtonLabel(subject: subject)
            }
            return copyState.label(defaultTitle: title, copiedTitle: copiedTitle)
        }

        var body: some View {
            Button {
                PlatformBridge.copyToClipboard(valueToCopy)
                resetTask?.cancel()
                let generation = copyState.markCopied()
                LinkpointAccessibilityAnnouncer.announcePolite(announcementText)
                resetTask = Task { @MainActor in
                    try? await Task.sleep(for: .nanoseconds(resetDelayNanoseconds))
                    guard !Task.isCancelled else { return }
                    _ = copyState.resetIfCurrent(generation: generation)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: copyState.isCopied ? "checkmark" : "doc.on.doc")
                        .accessibilityHidden(true)
                    Text(copyState.label(defaultTitle: title, copiedTitle: copiedTitle))
                }
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            }
            .buttonStyle(.bordered)
            .disabled(!enabled)
            .accessibilityLabel(accessibilityLabelText)
            .accessibilityValue(copyState.isCopied ? copiedTitle : "")
            .onChange(of: enabled) { _, isEnabled in
                if !isEnabled {
                    resetTask?.cancel()
                    resetTask = nil
                    copyState.resetImmediately()
                }
            }
            .onDisappear {
                resetTask?.cancel()
                resetTask = nil
            }
        }
    }

    /// Read-only >= 44pt status row explaining an unavailable capability
    /// without rendering a permanently disabled toggle, dead-end text field,
    /// or non-functional button.
    struct UnavailableCapabilityRow: View {
        let title: String
        let detail: String
        var systemImage: String = "info.circle"
        var statusLabel: String = "Unavailable"

        var body: some View {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .linkpointFont(.subheadline)
                            .fontWeight(.medium)
                        Spacer()
                        Text(statusLabel)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(detail)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(title), \(statusLabel). \(detail)")
        }
    }

#endif

#if canImport(SwiftUI)

    // MARK: - Shared directional pan bar & hold-or-toggle modifier (WCAG 2.2 SC 2.5.7 / G219)

    /// Shared inline directional pan bar providing >= 44 pt North, South, East,
    /// West, and optional Reset/Center buttons with polite VoiceOver announcements
    /// (WCAG 2.2 SC 2.5.7, Technique G219). Scrolls horizontally so labels never
    /// clip at 200% Dynamic Type.
    struct AccessibleDirectionalPanBar: View {
        let accessibilityIdPrefix: String
        var resetTitle: String?
        var resetSystemImage: String = "scope"
        var resetAccessibilityLabel: String?
        let onPan: (AccessiblePanDirection) -> String?
        var onReset: (() -> String?)?

        var body: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AccessiblePanDirection.allCases) { direction in
                        Button {
                            let announcement = onPan(direction) ?? "Panned \(direction.defaultTitle.lowercased())"
                            LinkpointAccessibilityAnnouncer.announcePolite(announcement)
                        } label: {
                            Label(direction.defaultTitle, systemImage: direction.systemImage)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(
                                    minWidth: AccessibleControlsDefaults.minControlRowHeight,
                                    minHeight: AccessibleControlsDefaults.minControlRowHeight
                                )
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(direction.defaultAccessibilityLabel)
                        .accessibilityIdentifier("\(accessibilityIdPrefix)_\(direction.rawValue)")
                    }

                    if let onReset {
                        let title = resetTitle ?? "Reset"
                        Button {
                            let announcement = onReset() ?? "View centered"
                            LinkpointAccessibilityAnnouncer.announcePolite(announcement)
                        } label: {
                            Label(title, systemImage: resetSystemImage)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(
                                    minWidth: AccessibleControlsDefaults.minControlRowHeight,
                                    minHeight: AccessibleControlsDefaults.minControlRowHeight
                                )
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(resetAccessibilityLabel ?? title)
                        .accessibilityIdentifier("\(accessibilityIdPrefix)_reset")
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("\(accessibilityIdPrefix)_bar")
        }
    }

    private struct AccessibleHoldOrToggleActionModifier<FocusShape: InsettableShape>: ViewModifier {
        let isActive: Bool
        let isDisabled: Bool
        let label: String
        let activeValue: String
        let inactiveValue: String
        let hint: String
        let activeAnnouncement: String?
        let inactiveAnnouncement: String?
        let focusShape: FocusShape
        let onActiveChanged: (Bool) -> Void

        @Environment(\.scenePhase) private var scenePhase
        @FocusState private var isFocused: Bool
        @State private var state = AccessibleHoldOrToggleAction()
        @State private var holdState = HoldActionState()

        private func nowMs() -> Int64 {
            Int64(Date().timeIntervalSince1970 * 1000)
        }

        private func announceIfConfigured(active: Bool) {
            if active, let activeAnnouncement {
                LinkpointAccessibilityAnnouncer.announcePolite(activeAnnouncement)
            } else if !active, let inactiveAnnouncement {
                LinkpointAccessibilityAnnouncer.announcePolite(inactiveAnnouncement)
            }
        }

        private func beginPress(source: HoldActivationSource) {
            guard !isDisabled else { return }
            guard holdState.press(source) == .startHold else { return }
            let wasActive = state.isActive
            let next = state.pressBegan(nowMs: nowMs())
            if next != wasActive || next != isActive {
                onActiveChanged(next)
            }
        }

        private func endPress(source: HoldActivationSource) {
            guard !isDisabled else { return }
            guard holdState.release(source) == .endHold else { return }
            let wasActive = state.isActive
            let wasLatched = state.isLatchedByToggle
            let next = state.pressEnded(nowMs: nowMs())
            if next != wasActive || next != isActive {
                onActiveChanged(next)
                announceIfConfigured(active: next)
            } else if !wasLatched && state.isLatchedByToggle {
                announceIfConfigured(active: true)
            }
        }

        private func releaseHeldState(clearLatched: Bool = false) {
            let endedHold = holdState.forceReleaseAll() == .endHold
            let deactivatedState = state.forceRelease(clearLatched: clearLatched)
            if endedHold || deactivatedState || (clearLatched && isActive) {
                state.syncExternal(isActive: false)
                onActiveChanged(false)
            }
        }

        func body(content: Content) -> some View {
            content
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            beginPress(source: .touch)
                        }
                        .onEnded { _ in
                            endPress(source: .touch)
                        }
                )
                .focusable(!isDisabled)
                .focused($isFocused)
                .linkpointFocusRing(isFocused: isFocused && !isDisabled, shape: focusShape)
                .onKeyPress(phases: .all) { keyPress in
                    guard !isDisabled else { return .ignored }
                    let activationKey = HoldActivationKey.from(character: keyPress.key.character)
                    guard HoldActionAccessibility.consumes(key: activationKey) else {
                        return .ignored
                    }
                    if keyPress.phase.contains(.down) {
                        beginPress(source: .keyboard)
                    } else if keyPress.phase.contains(.repeat) {
                        _ = holdState.press(.keyboard)
                    } else if keyPress.phase.contains(.up) {
                        endPress(source: .keyboard)
                    }
                    return .handled
                }
                .disabled(isDisabled)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(label)
                .accessibilityValue(isActive ? activeValue : inactiveValue)
                .accessibilityHint(hint)
                .accessibilityAction {
                    guard !isDisabled else { return }
                    _ = holdState.forceReleaseAll()
                    let next = state.toggle()
                    onActiveChanged(next)
                    announceIfConfigured(active: next)
                }
                .onAppear {
                    state.syncExternal(isActive: isActive)
                }
                .onChange(of: isActive) { _, newValue in
                    state.syncExternal(isActive: newValue)
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused {
                        releaseHeldState()
                    }
                }
                .onChange(of: isDisabled) { _, disabled in
                    if disabled {
                        releaseHeldState(clearLatched: true)
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active {
                        releaseHeldState(clearLatched: true)
                    }
                }
                .onDisappear {
                    releaseHeldState(clearLatched: true)
                }
        }
    }

    extension View {
        /// Applies press-and-hold touch interaction alongside single-tap latch,
        /// keyboard activation (Space/Return), contrast focus ring, and
        /// VoiceOver double-tap toggling (WCAG 2.2 SC 2.1.1, 2.4.7, 2.5.7 & 4.1.2).
        func accessibleHoldOrToggleAction<FocusShape: InsettableShape>(
            isActive: Bool,
            isDisabled: Bool = false,
            label: String,
            activeValue: String = "Active",
            inactiveValue: String = "Inactive",
            hint: String = "Double-tap or tap to toggle, or touch and hold.",
            activeAnnouncement: String? = nil,
            inactiveAnnouncement: String? = nil,
            focusShape: FocusShape,
            onActiveChanged: @escaping (Bool) -> Void
        ) -> some View {
            modifier(AccessibleHoldOrToggleActionModifier(
                isActive: isActive,
                isDisabled: isDisabled,
                label: label,
                activeValue: activeValue,
                inactiveValue: inactiveValue,
                hint: hint,
                activeAnnouncement: activeAnnouncement,
                inactiveAnnouncement: inactiveAnnouncement,
                focusShape: focusShape,
                onActiveChanged: onActiveChanged
            ))
        }

        /// Convenience overload using a 10 pt rounded-rectangle focus ring.
        func accessibleHoldOrToggleAction(
            isActive: Bool,
            isDisabled: Bool = false,
            label: String,
            activeValue: String = "Active",
            inactiveValue: String = "Inactive",
            hint: String = "Double-tap or tap to toggle, or touch and hold.",
            activeAnnouncement: String? = nil,
            inactiveAnnouncement: String? = nil,
            onActiveChanged: @escaping (Bool) -> Void
        ) -> some View {
            accessibleHoldOrToggleAction(
                isActive: isActive,
                isDisabled: isDisabled,
                label: label,
                activeValue: activeValue,
                inactiveValue: inactiveValue,
                hint: hint,
                activeAnnouncement: activeAnnouncement,
                inactiveAnnouncement: inactiveAnnouncement,
                focusShape: RoundedRectangle(cornerRadius: 10), // linkpoint-theme-opt-out: default focus ring shape
                onActiveChanged: onActiveChanged
            )
        }
    }

    // MARK: - Adaptive layout & dynamic line limits (WCAG 1.4.4 / 1.4.10)

    /// Pure policy governing when Linkpoint views switch from compact
    /// horizontal layouts and single-line caps into expanded reflow mode
    /// (WCAG 2.2 SC 1.4.4 Resize Text & SC 1.4.10 Reflow).
    ///
    /// Expanded mode activates whenever the user enables an Accessibility
    /// Dynamic Type category (`dynamicTypeSize.isAccessibilitySize`) or an
    /// in-app text scale multiplier at or above `1.25`
    /// (`AccessibilityTextScale.large` / `.extraLarge`).
    enum LinkpointAccessibleTextScalePolicy {
        /// Minimum `linkpointTextScale` multiplier that triggers expanded
        /// reflow layout and lifted line limits (`AccessibilityTextScale.large`).
        static let expandedScaleThreshold: CGFloat = 1.25

        /// Returns `true` when `dynamicTypeSize` is an accessibility size
        /// or `textScale` is at or above `expandedScaleThreshold`.
        static func isExpanded(
            dynamicTypeSize: DynamicTypeSize,
            textScale: CGFloat
        ) -> Bool {
            dynamicTypeSize.isAccessibilitySize || textScale >= expandedScaleThreshold
        }

        /// Convenience overload accepting `AccessibilityTextScale`.
        static func isExpanded(
            dynamicTypeSize: DynamicTypeSize,
            textScale: AccessibilityTextScale
        ) -> Bool {
            isExpanded(
                dynamicTypeSize: dynamicTypeSize,
                textScale: textScale.multiplier
            )
        }

        /// Resolves the line limit for the current text-scale environment:
        /// keeps `standardLimit` at standard sizes and switches to
        /// `expandedLimit` (default `nil`, unlimited wrapping) in expanded
        /// text mode.
        static func resolvedLineLimit(
            standardLimit: Int?,
            expandedLimit: Int? = nil,
            dynamicTypeSize: DynamicTypeSize,
            textScale: CGFloat
        ) -> Int? {
            isExpanded(dynamicTypeSize: dynamicTypeSize, textScale: textScale)
                ? expandedLimit
                : standardLimit
        }

        /// Convenience overload accepting `AccessibilityTextScale`.
        static func resolvedLineLimit(
            standardLimit: Int?,
            expandedLimit: Int? = nil,
            dynamicTypeSize: DynamicTypeSize,
            textScale: AccessibilityTextScale
        ) -> Int? {
            resolvedLineLimit(
                standardLimit: standardLimit,
                expandedLimit: expandedLimit,
                dynamicTypeSize: dynamicTypeSize,
                textScale: textScale.multiplier
            )
        }
    }

    /// Adaptive stack backed by SwiftUI `AnyLayout` that renders an
    /// `HStackLayout` at standard text sizes and switches to a `VStackLayout`
    /// when `LinkpointAccessibleTextScalePolicy.isExpanded` is `true`.
    ///
    /// Using `AnyLayout` preserves SwiftUI view identity and assistive
    /// technology focus state across axis changes (WCAG G179 / G206) without
    /// double-measuring children in scrolling lists.
    struct AccessibleAdaptiveStack<Content: View>: View {
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        @Environment(\.linkpointTextScale) private var textScale

        let horizontalAlignment: VerticalAlignment
        let verticalAlignment: HorizontalAlignment
        let horizontalSpacing: CGFloat?
        let verticalSpacing: CGFloat?
        @ViewBuilder let content: () -> Content

        init(
            horizontalAlignment: VerticalAlignment = .center,
            verticalAlignment: HorizontalAlignment = .leading,
            spacing: CGFloat? = nil,
            verticalSpacing: CGFloat? = nil,
            @ViewBuilder content: @escaping () -> Content
        ) {
            self.horizontalAlignment = horizontalAlignment
            self.verticalAlignment = verticalAlignment
            horizontalSpacing = spacing
            self.verticalSpacing = verticalSpacing ?? spacing
            self.content = content
        }

        var body: some View {
            let isExpanded = LinkpointAccessibleTextScalePolicy.isExpanded(
                dynamicTypeSize: dynamicTypeSize,
                textScale: textScale
            )
            let layout: AnyLayout = isExpanded
                ? AnyLayout(VStackLayout(alignment: verticalAlignment, spacing: verticalSpacing))
                : AnyLayout(HStackLayout(alignment: horizontalAlignment, spacing: horizontalSpacing))
            layout {
                content()
            }
        }
    }

    /// Adaptive action-row container backed by `ViewThatFits(in: .horizontal)`
    /// for variable-width controls that should reflow vertically before
    /// clipping on narrow viewports. Prefer `AccessibleAdaptiveStack` inside
    /// repeating list rows to avoid double-measurement scroll jank.
    struct AccessibleFittingStack<Content: View>: View {
        let horizontalAlignment: VerticalAlignment
        let verticalAlignment: HorizontalAlignment
        let horizontalSpacing: CGFloat?
        let verticalSpacing: CGFloat?
        @ViewBuilder let content: () -> Content

        init(
            horizontalAlignment: VerticalAlignment = .center,
            verticalAlignment: HorizontalAlignment = .leading,
            spacing: CGFloat? = nil,
            verticalSpacing: CGFloat? = nil,
            @ViewBuilder content: @escaping () -> Content
        ) {
            self.horizontalAlignment = horizontalAlignment
            self.verticalAlignment = verticalAlignment
            horizontalSpacing = spacing
            self.verticalSpacing = verticalSpacing ?? spacing
            self.content = content
        }

        var body: some View {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: horizontalAlignment, spacing: horizontalSpacing) {
                    content()
                }
                VStack(alignment: verticalAlignment, spacing: verticalSpacing) {
                    content()
                }
            }
        }
    }

    private struct AccessibleLineLimitModifier: ViewModifier {
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize
        @Environment(\.linkpointTextScale) private var textScale

        let standardLimit: Int?
        let expandedLimit: Int?

        func body(content: Content) -> some View {
            let limit = LinkpointAccessibleTextScalePolicy.resolvedLineLimit(
                standardLimit: standardLimit,
                expandedLimit: expandedLimit,
                dynamicTypeSize: dynamicTypeSize,
                textScale: textScale
            )
            content
                .lineLimit(limit)
                .fixedSize(horizontal: false, vertical: limit == nil)
        }
    }

    extension View {
        /// Keeps `standardLimit` at default text sizes and switches to
        /// `expandedLimit` (default `nil`, unlimited wrapping) when
        /// `LinkpointAccessibleTextScalePolicy.isExpanded` is `true`
        /// (WCAG F69 / F102).
        func accessibleLineLimit(
            _ standardLimit: Int?,
            expandedLimit: Int? = nil
        ) -> some View {
            modifier(AccessibleLineLimitModifier(
                standardLimit: standardLimit,
                expandedLimit: expandedLimit
            ))
        }
    }
#endif

/// Reminder-feedback tone as a banner role (session 1547:
/// moved verbatim from CalendarEventComposerView.swift, which
/// is SwiftPM-excluded, because the SwiftPM-included
/// GridSearchView.swift reads it).
extension EventReminderFeedbackTone {
    var bannerRole: AccessibleStatusBannerRole {
        switch self {
        case .status:
            return .status
        case .warning:
            return .warning
        case .error:
            return .error
        }
    }
}

// Moved here in session 1644 from WorldAccessibility.swift,
// which Package.swift excludes from LinkpointCore (UIKit), so
// the c819 tests importing LinkpointCore could not see these
// types (simulator emit-module failure on 3cbaabb1). This file
// is Foundation-only and core-included; API unchanged.
// Mirror cycle 819 (iOS), landing the c818 stage — Android
// 0ec2935b Privacy Shield redacted spoken readout, localized
// x11. iOS parameters: single-window touch shell; the redacted
// notice is what VoiceOver / spoken readout speaks instead of
// sender or body while Privacy Shield is active, resolved in
// the in-app locale at speak time. No macOS menu/window
// parameters. There is no iOS Privacy Shield or spoken-readout
// seam yet, so this is a pure labels policy with no fake call
// site; wiring lands with that seam. UNVERIFIED-ON-APPLE.

/// Channel whose incoming content the shield redacts.
public enum PrivacyShieldRedactedSpokenChannel: CaseIterable, Sendable {
    case localChat
    case groupChat
    case radarAlert
    case scriptDialog

    public var key: L10nKey {
        switch self {
        case .localChat:
            return L10n.Shell.PrivacyShield.redactedSpokenLocalChat
        case .groupChat:
            return L10n.Shell.PrivacyShield.redactedSpokenGroupChat
        case .radarAlert:
            return L10n.Shell.PrivacyShield.redactedSpokenRadarAlert
        case .scriptDialog:
            return L10n.Shell.PrivacyShield
                .redactedSpokenScriptDialog
        }
    }

    /// English notice, byte-identical to Android's default.
    public var english: String {
        switch self {
        case .localChat: return "New local message"
        case .groupChat: return "New group message"
        case .radarAlert: return "Radar presence alert"
        case .scriptDialog: return "New script dialog"
        }
    }
}

/// Localized redacted spoken notices (Android
/// `privacy_shield_redacted_spoken_*`).
public enum PrivacyShieldRedactedSpokenLabels {
    public static let keys: [L10nKey] =
        PrivacyShieldRedactedSpokenChannel.allCases.map(\.key)

    /// Notice for `channel` in `locale`. A blank or raw-key
    /// catalog result degrades to the English notice — the
    /// shield must never speak a key, a sender, or a body.
    public static func label(
        channel: PrivacyShieldRedactedSpokenChannel,
        in locale: Locale
    ) -> String {
        label(channel: channel) { $0.localized(in: locale) }
    }

    static func label(
        channel: PrivacyShieldRedactedSpokenChannel,
        localized: (L10nKey) -> String
    ) -> String {
        let value = localized(channel.key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty
            || value == channel.key.rawValue
            || value.hasPrefix("privacy_shield_redacted_spoken_") {
            return channel.english
        }
        return value
    }
}

/// Session 1785: unified Privacy Shield state, mirroring
/// Android `PrivacyShieldState` (PrivacyShield.kt):
/// `manualEnabled` is the persisted user toggle (Prefs
/// `privacy_shield_manual_enabled`, default false),
/// `screenRecordingActive` is live capture state and is
/// never persisted, and `isActive` is their OR. Android's
/// screenshot-notice banner and effective-visibility
/// gates (hover text, nameplates, chat bubbles, location)
/// have no iOS consumers yet -- owed, not faked here.
public struct PrivacyShieldState: Equatable, Sendable {
    /// Android Prefs KEY_PRIVACY_SHIELD_MANUAL_ENABLED.
    public static let manualDefaultsKey =
        "privacy_shield_manual_enabled"

    public var manualEnabled: Bool
    public var screenRecordingActive: Bool
    /// Android screenshotNoticeVisible (session 1787):
    /// transient, never persisted; set by a screenshot
    /// while inactive, cleared on enable/recording.
    public var screenshotNoticeVisible: Bool

    public init(
        manualEnabled: Bool = false,
        screenRecordingActive: Bool = false,
        screenshotNoticeVisible: Bool = false
    ) {
        self.manualEnabled = manualEnabled
        self.screenRecordingActive = screenRecordingActive
        self.screenshotNoticeVisible =
            screenshotNoticeVisible
    }

    public var isActive: Bool {
        manualEnabled || screenRecordingActive
    }

    /// Android effectiveShowHoverText: saved pref AND
    /// shield inactive; the saved pref is never mutated.
    public func effectiveShowHoverText(
        savedShowHoverText: Bool
    ) -> Bool {
        savedShowHoverText && !isActive
    }

    /// Android effectiveShowAvatarNameplates: saved pref
    /// AND RLVa @shownames AND shield inactive.
    public func effectiveShowAvatarNameplates(
        savedShowAvatarNameplates: Bool,
        rlvaAllowsNames: Bool
    ) -> Bool {
        savedShowAvatarNameplates && rlvaAllowsNames
            && !isActive
    }

    /// Android effectiveShowChatBubbles: saved pref AND
    /// RLVa @recvchat AND shield inactive.
    public func effectiveShowChatBubbles(
        savedShowChatBubbles: Bool,
        rlvaCanReceiveChat: Bool
    ) -> Bool {
        savedShowChatBubbles && rlvaCanReceiveChat
            && !isActive
    }

    /// Android effectiveHideLocation: RLVa @showloc OR
    /// shield active; turning the shield off never
    /// un-hides an RLVa-hidden location.
    public func effectiveHideLocation(
        rlvaHidesLocation: Bool
    ) -> Bool {
        rlvaHidesLocation || isActive
    }
}

/// Session 1788: live effective Privacy Shield state
/// carried down the view tree (manual pref OR screen
/// capture, resolved once in LinkpointApp) so world
/// consumers gate on it without re-reading prefs or
/// the capture feed. Default false: surfaces outside
/// the app root (previews, sheets) stay unshielded
/// exactly as before this wiring.
private struct PrivacyShieldActiveKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var privacyShieldActive: Bool {
        get { self[PrivacyShieldActiveKey.self] }
        set { self[PrivacyShieldActiveKey.self] = newValue }
    }
}

/// Masked top-chrome balance (Android
/// `privacy_shield_masked_balance`, translatable=false,
/// so every locale carries the same bullet form).
public enum PrivacyShieldMaskedBalanceLabels {
    public static let english =
        "L$ \u{2022}\u{2022}\u{2022}\u{2022}"

    public static let key =
        L10n.Shell.PrivacyShield.maskedBalance

    /// Masked label in `locale`; a blank or raw-key
    /// catalog result degrades to the bullet form --
    /// the shield must never show a key or a figure.
    public static func label(in locale: Locale) -> String {
        label { $0.localized(in: locale) }
    }

    static func label(
        localized: (L10nKey) -> String
    ) -> String {
        let value = localized(key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty
            || value == key.rawValue
            || value.hasPrefix("privacy_shield_") {
            return english
        }
        return value
    }
}

/// Session 1786: manual Privacy Shield toggle surface
/// labels + policy, mirroring Android QuickPrefsDrawer
/// (world_quick_prefs_privacy_shield_*): the switch reads
/// checked while the shield is active for either reason,
/// is disabled while screen recording forces it on (the
/// recording summary explains why), and writes only the
/// persisted manual toggle. Screenshot banner and
/// effective-visibility consumers stay owed.
public enum PrivacyShieldToggleLabels {
    public static let englishTitle = "Privacy Shield"
    public static let englishSummary =
        "Mask L$ balance, region title, nameplates, "
            + "hover text, and alert previews"
    public static let englishRecordingSummary =
        "Active automatically while screen recording"

    public static let titleKey =
        L10n.World.quickPrefsPrivacyShieldTitle
    public static let summaryKey =
        L10n.World.quickPrefsPrivacyShieldSummary
    public static let recordingSummaryKey =
        L10n.World.quickPrefsPrivacyShieldRecordingSummary

    /// Android checked = privacyShield.isActive.
    public static func isChecked(
        _ state: PrivacyShieldState
    ) -> Bool {
        state.isActive
    }

    /// Android enabled = !screenRecordingActive.
    public static func isEnabled(
        _ state: PrivacyShieldState
    ) -> Bool {
        !state.screenRecordingActive
    }

    public static func title(in locale: Locale) -> String {
        resolve(titleKey, englishTitle) {
            $0.localized(in: locale)
        }
    }

    public static func summary(
        _ state: PrivacyShieldState,
        in locale: Locale
    ) -> String {
        summary(state) { $0.localized(in: locale) }
    }

    static func summary(
        _ state: PrivacyShieldState,
        localized: (L10nKey) -> String
    ) -> String {
        if state.screenRecordingActive {
            return resolve(
                recordingSummaryKey,
                englishRecordingSummary,
                localized
            )
        }
        return resolve(summaryKey, englishSummary, localized)
    }

    static func resolve(
        _ key: L10nKey,
        _ english: String,
        _ localized: (L10nKey) -> String
    ) -> String {
        let value = localized(key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty
            || value == key.rawValue
            || value.hasPrefix(
                "world_quick_prefs_privacy_shield_"
            ) {
            return english
        }
        return value
    }
}

/// Session 1801: always-show-friends toggle labels,
/// mirroring Android avatar_render_settings_always_
/// show_friends_* (strings_settings.xml @3115c273;
/// English-only there, non-English catalog values are
/// new iOS translations) + Prefs.alwaysShowFriends
/// ("always_show_friends", default off). The s1800
/// engine exemption had no pref/toggle/caller before
/// this. Summary branch verbatim Android
/// AvatarRenderSettingsScreen: maxArc > 0 formats the
/// rounded k label, else the unlimited summary.
public enum AlwaysShowFriendsLabels {
    public static let defaultsKey = "always_show_friends"
    public static let defaultEnabled = false
    public static let englishTitle =
        "Always show Friends normally"
    public static let englishSummary =
        "Render friends in full detail even above "
            + "the %@ ARC limit"
    public static let englishSummaryUnlimited =
        "Render friends in full detail even when "
            + "the global ARC limit is active"

    public static let titleKey =
        L10n.World.quickPrefsAlwaysShowFriendsTitle
    public static let summaryKey =
        L10n.World.quickPrefsAlwaysShowFriendsSummary
    public static let summaryUnlimitedKey = L10n.World
        .quickPrefsAlwaysShowFriendsSummaryUnlimited

    /// Android "${(maxArc / 1_000f).roundToInt()}k".
    public static func arcLabel(maxArc: Int) -> String {
        "\(Int((Double(maxArc) / 1_000).rounded()))k"
    }

    public static func title(in locale: Locale) -> String {
        resolve(titleKey, englishTitle) {
            $0.localized(in: locale)
        }
    }

    public static func summary(
        maxArc: Int, in locale: Locale
    ) -> String {
        summary(maxArc: maxArc) {
            $0.localized(in: locale)
        }
    }

    static func summary(
        maxArc: Int,
        localized: (L10nKey) -> String
    ) -> String {
        if maxArc > 0 {
            let template = resolve(
                summaryKey, englishSummary, localized
            )
            let label = arcLabel(maxArc: maxArc)
            if template.contains("{limit}") {
                return template.replacingOccurrences(
                    of: "{limit}", with: label
                )
            }
            if template.contains("%@") {
                return template.replacingOccurrences(
                    of: "%@", with: label
                )
            }
            return englishSummary
                .replacingOccurrences(of: "{limit}", with: label)
                .replacingOccurrences(of: "%@", with: label)
        }
        return resolve(
            summaryUnlimitedKey,
            englishSummaryUnlimited,
            localized
        )
    }

    static func resolve(
        _ key: L10nKey,
        _ english: String,
        _ localized: (L10nKey) -> String
    ) -> String {
        let value = localized(key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty
            || value == key.rawValue
            || value.hasPrefix(
                "world_quick_prefs_always_show_friends_"
            ) {
            return english
        }
        return value
    }
}

/// Session 1787: screenshot-notice + header-pill policy,
/// mirroring Android PrivacyShieldController /
/// PrivacyShieldPolicy.handleHeaderPillTap and Root.kt
/// (banner shows iff notice visible && shield inactive).
public enum PrivacyShieldNoticePolicy {
    public enum HeaderTapOutcome: Equatable, Sendable {
        case noOp
        case disabledManual
        case showRecordingLockedNotice
    }

    public static func shouldShowScreenshotBanner(
        _ state: PrivacyShieldState
    ) -> Bool {
        state.screenshotNoticeVisible && !state.isActive
    }

    /// Android onScreenshotDetected: no-op while active
    /// or already visible.
    public static func afterScreenshot(
        _ state: PrivacyShieldState
    ) -> PrivacyShieldState {
        if state.isActive
            || state.screenshotNoticeVisible {
            return state
        }
        var next = state
        next.screenshotNoticeVisible = true
        return next
    }

    public static func afterDismiss(
        _ state: PrivacyShieldState
    ) -> PrivacyShieldState {
        var next = state
        next.screenshotNoticeVisible = false
        return next
    }

    /// Android setManualEnabled: enabling clears the
    /// notice; disabling leaves it as-is.
    public static func afterManualEnabled(
        _ state: PrivacyShieldState,
        enabled: Bool
    ) -> PrivacyShieldState {
        var next = state
        next.manualEnabled = enabled
        if enabled {
            next.screenshotNoticeVisible = false
        }
        return next
    }

    /// Android onScreenRecordingStateChanged: recording
    /// starting clears the notice, never the manual pref.
    public static func afterRecordingChanged(
        _ state: PrivacyShieldState,
        recording: Bool
    ) -> PrivacyShieldState {
        var next = state
        next.screenRecordingActive = recording
        if recording {
            next.screenshotNoticeVisible = false
        }
        return next
    }

    /// Android handleHeaderPillTap outcome table.
    public static func headerTapOutcome(
        _ state: PrivacyShieldState
    ) -> HeaderTapOutcome {
        if !state.isActive {
            return .noOp
        }
        if state.screenRecordingActive {
            return .showRecordingLockedNotice
        }
        return .disabledManual
    }
}

/// Session 1787: header-pill + screenshot-banner labels
/// (Android PrivacyShieldBanner.kt,
/// privacy_shield_topbar_* / _screenshot_banner_*),
/// per-field English degradation like the toggle labels.
public enum PrivacyShieldBannerLabels {
    public static let englishScreenshotTitle =
        "Screenshot detected"
    public static let englishScreenshotBody =
        "Privacy Shield is off. Enable it to mask "
            + "balances, region names, and chat previews."
    public static let englishScreenshotEnable = "Enable"
    public static let englishPillContentDescription =
        "Privacy Shield"
    public static let englishPillLabel = "Shield"
    public static let englishRecordingAction =
        "Show screen recording protection status"
    public static let englishRecordingLocked =
        "Privacy Shield stays active automatically "
            + "while screen recording is in progress."
    public static let englishStateActive = "Active"
    public static let englishStateRecording =
        "Active while screen recording"
    public static let englishTurnOffAction =
        "Turn off Privacy Shield"
    public static let englishDismiss = "Dismiss"

    public static func screenshotTitle(
        in locale: Locale
    ) -> String {
        resolve(
            L10n.Shell.PrivacyShield.screenshotBannerTitle,
            englishScreenshotTitle, locale
        )
    }

    public static func screenshotBody(
        in locale: Locale
    ) -> String {
        resolve(
            L10n.Shell.PrivacyShield.screenshotBannerBody,
            englishScreenshotBody, locale
        )
    }

    public static func screenshotEnable(
        in locale: Locale
    ) -> String {
        resolve(
            L10n.Shell.PrivacyShield
                .screenshotBannerEnable,
            englishScreenshotEnable, locale
        )
    }

    public static func pillContentDescription(
        in locale: Locale
    ) -> String {
        resolve(
            L10n.Shell.PrivacyShield.topbarPillCd,
            englishPillContentDescription, locale
        )
    }

    public static func pillLabel(
        in locale: Locale
    ) -> String {
        resolve(
            L10n.Shell.PrivacyShield.topbarPillLabel,
            englishPillLabel, locale
        )
    }

    public static func recordingLocked(
        in locale: Locale
    ) -> String {
        resolve(
            L10n.Shell.PrivacyShield
                .topbarRecordingLockedSnackbar,
            englishRecordingLocked, locale
        )
    }

    public static func dismiss(
        in locale: Locale
    ) -> String {
        resolve(
            L10n.Common.dismiss, englishDismiss, locale
        )
    }

    /// Android pill stateDescription selection.
    public static func pillStateDescription(
        _ state: PrivacyShieldState,
        in locale: Locale
    ) -> String {
        pillStateDescription(state) {
            $0.localized(in: locale)
        }
    }

    static func pillStateDescription(
        _ state: PrivacyShieldState,
        localized: (L10nKey) -> String
    ) -> String {
        if state.screenRecordingActive {
            return resolve(
                L10n.Shell.PrivacyShield
                    .topbarStateRecording,
                englishStateRecording, localized
            )
        }
        return resolve(
            L10n.Shell.PrivacyShield.topbarStateActive,
            englishStateActive, localized
        )
    }

    /// Android pill click-action label selection.
    public static func pillActionLabel(
        _ state: PrivacyShieldState,
        in locale: Locale
    ) -> String {
        pillActionLabel(state) {
            $0.localized(in: locale)
        }
    }

    static func pillActionLabel(
        _ state: PrivacyShieldState,
        localized: (L10nKey) -> String
    ) -> String {
        if state.screenRecordingActive {
            return resolve(
                L10n.Shell.PrivacyShield
                    .topbarRecordingAction,
                englishRecordingAction, localized
            )
        }
        return resolve(
            L10n.Shell.PrivacyShield
                .topbarTurnOffAction,
            englishTurnOffAction, localized
        )
    }

    static func resolve(
        _ key: L10nKey,
        _ english: String,
        _ locale: Locale
    ) -> String {
        resolve(key, english) {
            $0.localized(in: locale)
        }
    }

    static func resolve(
        _ key: L10nKey,
        _ english: String,
        _ localized: (L10nKey) -> String
    ) -> String {
        let value = localized(key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty
            || value == key.rawValue
            || value.hasPrefix("shell.privacy_shield.")
            || value.hasPrefix("privacy_shield_") {
            return english
        }
        return value
    }
}

/// Mirror cycle 820 (iOS): Traveller fallback display name.
///
/// Android origin ae0ffcbd ("localize web-link chat title and
/// Traveller fallback name"): entering a local world with a blank
/// display name resolves `world_traveller_fallback_name`
/// ("Traveller") in the app locale instead of a hardcoded string;
/// a non-blank name is trimmed and used verbatim. The web-link
/// half landed on iOS in cycle 815 (1e559f33); this is the
/// Traveller half, which had no iOS seam yet.
///
/// iOS parameters: resolve once at the local-world entry tap in
/// the single-window entry sheet (safe-area aware, VoiceOver
/// reads the resolved name), never cache across a locale change
/// or scene-phase cycle, and require no entitlement — a display
/// name is presentation only, never an identity credential.
public enum TravellerFallbackNameLabels {
    public static let english = "Traveller"

    public static let key = L10n.Shell.World.travellerFallbackName

    /// Resolved display name for local-world entry in `locale`.
    public static func resolve(displayName: String?, in locale: Locale) -> String {
        resolve(displayName: displayName) { $0.localized(in: locale) }
    }

    static func resolve(
        displayName: String?,
        localized: (L10nKey) -> String
    ) -> String {
        let trimmed = (displayName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        let value = localized(key)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty
            || value == key.rawValue
            || value == "world_traveller_fallback_name" {
            return english
        }
        return value
    }
}

/// Mirror cycle 822 (iOS): planet viewport VoiceOver label,
/// mirroring Android `c2bf41dc` planet viewport TalkBack
/// description i18n (2 keys x11 locales). A non-blank planet
/// name selects the named template with the trimmed name
/// substituted; blank selects the unnamed label.
///
/// iOS parameters: single-window touch shell; this is the
/// VoiceOver `accessibilityLabel` for the planet viewport
/// element (safe-area/full-bleed layout is the view's concern,
/// not the label's), resolved at element-build time so a
/// locale change re-resolves instead of freezing a String.
/// No iOS planet viewport surface exists yet, so there is no
/// call site — no fake caller; wiring lands with the surface.
public enum PlanetViewportDescriptionLabels {
    public static let englishUnnamed = "3D planet viewport"
    public static let englishNamedTemplate = "3D planet viewport: %1$@"

    public static let unnamedKey =
        L10n.Shell.World.planetViewportContentDescription
    public static let namedKey =
        L10n.Shell.World.planetViewportContentDescriptionNamed

    // Android source keys, rejected if a catalog lookup ever
    // returns them unresolved.
    static let androidUnnamedKey = "planet_viewport_content_description"
    static let androidNamedKey =
        "planet_viewport_content_description_named"

    /// VoiceOver label for the planet viewport in `locale`.
    public static func resolve(planetName: String?, in locale: Locale) -> String {
        resolve(planetName: planetName) { $0.localized(in: locale) }
    }

    static func resolve(
        planetName: String?,
        localized: (L10nKey) -> String
    ) -> String {
        let name = (planetName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            let value = localized(unnamedKey)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if isUsableUnnamed(value) {
                return value
            }
            return englishUnnamed
        }
        let template = localized(namedKey)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let rendered = render(template: template, name: name) {
            return rendered
        }
        // English fallback always carries the name; literal
        // placeholder replacement, never String(format:) with
        // the name anywhere near the format position, so a
        // name containing "%" cannot act as a specifier.
        return englishNamedTemplate
            .replacingOccurrences(of: "%1$@", with: name)
    }

    static func isUsableUnnamed(_ value: String) -> Bool {
        !value.isEmpty
            && value != unnamedKey.rawValue
            && value != androidUnnamedKey
            && !value.contains("%")
            && !value.unicodeScalars.contains {
                CharacterSet.controlCharacters.contains($0)
            }
    }

    /// Renders a named template, or nil to degrade to English.
    /// Exactly one placeholder is required — a template without
    /// one would silently drop the planet name (not copied
    /// from any locale; all 11 Android named values carry
    /// %1$s). The legacy Android %1$s spelling is accepted and
    /// normalized; any other "%" (second specifier, stray,
    /// %%) degrades rather than reaching VoiceOver raw.
    static func render(template: String, name: String) -> String? {
        guard !template.isEmpty,
              template != namedKey.rawValue,
              template != androidNamedKey,
              !template.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        let placeholder = template.contains("%1$@") ? "%1$@" : "%1$s"
        let parts = template.components(separatedBy: placeholder)
        guard parts.count == 2,
              !parts[0].contains("%"),
              !parts[1].contains("%")
        else { return nil }
        return parts[0] + name + parts[1]
    }
}

/// Session 1648 (iOS): expanded/collapsed VoiceOver state
/// value, mirroring Android `19487cf3` (expanded/collapsed
/// TalkBack state defaults localized from the existing
/// `a11y_state_expanded` / `a11y_state_collapsed` resources,
/// 2 keys x11 locales; no English default on the
/// non-composable modifier, so a trigger cannot silently
/// announce English state in another locale).
///
/// iOS parameters: single-window touch shell; custom
/// expandable triggers (not native `DisclosureGroup`, whose
/// state VoiceOver already announces in the system locale)
/// carry this as `.accessibilityValue`, resolved at
/// view-build time in the in-app locale so a locale change
/// re-resolves instead of freezing a String. There is
/// deliberately no English-default overload: callers pass
/// the locale, mirroring Android's required-labels rule.
public enum ExpandableStateLabels {
    static let englishExpanded = "Expanded"
    static let englishCollapsed = "Collapsed"

    public static let expandedKey =
        L10n.Shell.Accessibility.stateExpanded
    public static let collapsedKey =
        L10n.Shell.Accessibility.stateCollapsed

    // Android source keys, rejected if a catalog lookup ever
    // returns them unresolved.
    static let androidExpandedKey = "a11y_state_expanded"
    static let androidCollapsedKey = "a11y_state_collapsed"

    /// VoiceOver state value for an expandable trigger.
    public static func resolve(expanded: Bool, in locale: Locale) -> String {
        resolve(expanded: expanded) { $0.localized(in: locale) }
    }

    static func resolve(
        expanded: Bool,
        localized: (L10nKey) -> String
    ) -> String {
        let expandedValue = usable(
            localized(expandedKey),
            key: expandedKey,
            androidKey: androidExpandedKey
        )
        let collapsedValue = usable(
            localized(collapsedKey),
            key: collapsedKey,
            androidKey: androidCollapsedKey
        )
        // A pair that cannot distinguish the two states
        // (either side blank/raw-key, or both sides identical)
        // degrades to the distinct English pair rather than
        // announcing the same word for both states.
        guard let expandedValue, let collapsedValue,
              expandedValue != collapsedValue
        else {
            return expanded ? englishExpanded : englishCollapsed
        }
        return expanded ? expandedValue : collapsedValue
    }

    static func usable(
        _ value: String,
        key: L10nKey,
        androidKey: String
    ) -> String? {
        let trimmed = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - Chat sender-header labels (session 1658)

/// Session 1658 (iOS): localized transcript sender headers
/// and row announcements, mirroring Android `61634d78`
/// (transcript sender headers / row announcements) extending
/// `ChatAnnouncementLabels` with youSender / incomingSender /
/// senderHeader / rowAnnouncement (4 keys x11 locales).
/// English defaults preserve the previous hardcoded headers
/// exactly, so existing callers/tests are unchanged;
/// `localized(in:)` resolves at announcement-build time for
/// the single-window touch shell's VoiceOver row label, so a
/// locale change re-resolves instead of freezing a String
/// (no macOS parameters copied).
///
/// Degradation follows cycles 822/830: a blank, raw-key,
/// stray-`%`, placeholder-missing/duplicated, or
/// control-character template falls back to English (keeping
/// the names/body); the You/Incoming pair degrades together
/// if either side is unusable or both are identical, so
/// authorship is never announced with the same word for both
/// directions. Rendering is single-pass literal substitution,
/// so a `%2$@` inside a sender name is never a specifier.
/// Android's `String.format` path (a placeholder-less locale
/// would silently drop the sender) is not copied. Live
/// transcript call sites pass `localized(in:)` when they
/// adopt labels; no fake caller is added here.
struct ChatSenderHeaderLabels: Equatable {
    var youSender = "You"
    var incomingSender = "Incoming"
    var senderHeader = "%1$@ · %2$@"
    var rowAnnouncement = "%1$@, %2$@: %3$@"

    static let english = ChatSenderHeaderLabels()

    static func localized(in locale: Locale) -> ChatSenderHeaderLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ChatSenderHeaderLabels {
        let you = plain(
            localized(L10n.Shell.Chat.announceYouSender),
            key: L10n.Shell.Chat.announceYouSender,
            androidKey: "social_chat_announce_you_sender"
        )
        let incoming = plain(
            localized(L10n.Shell.Chat.announceIncomingSender),
            key: L10n.Shell.Chat.announceIncomingSender,
            androidKey: "social_chat_announce_incoming_sender"
        )
        let pairUsable = you != nil && incoming != nil && you != incoming
        return ChatSenderHeaderLabels(
            youSender: pairUsable ? you! : english.youSender,
            incomingSender: pairUsable
                ? incoming! : english.incomingSender,
            senderHeader: template(
                localized(L10n.Shell.Chat.announceSenderHeader),
                placeholders: 2,
                key: L10n.Shell.Chat.announceSenderHeader,
                androidKey: "social_chat_announce_sender_header"
            ) ?? english.senderHeader,
            rowAnnouncement: template(
                localized(L10n.Shell.Chat.announceRowAnnouncement),
                placeholders: 3,
                key: L10n.Shell.Chat.announceRowAnnouncement,
                androidKey: "social_chat_announce_row_announcement"
            ) ?? english.rowAnnouncement
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String,
        placeholders: Int,
        key: L10nKey,
        androidKey: String
    ) -> String? {
        var normalized = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        for index in 1 ... placeholders {
            normalized = normalized.replacingOccurrences(
                of: "%\(index)$s", with: "%\(index)$@"
            )
        }
        guard !normalized.isEmpty,
              normalized != key.rawValue,
              normalized != androidKey,
              !normalized.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        var remainder = normalized
        for index in 1 ... placeholders {
            let placeholder = "%\(index)$@"
            guard normalized.components(separatedBy: placeholder)
                .count == 2
            else { return nil }
            remainder = remainder.replacingOccurrences(
                of: placeholder, with: ""
            )
        }
        guard !remainder.contains("%") else { return nil }
        return normalized
    }

    /// Single-pass literal substitution: inserted arguments
    /// are never rescanned, so a placeholder-shaped sender
    /// name or body stays literal.
    func render(_ template: String, _ args: [String]) -> String {
        var result = ""
        var index = template.startIndex
        while index < template.endIndex {
            let rest = template[index...]
            var matched = false
            for (offset, arg) in args.enumerated() {
                let placeholder = "%\(offset + 1)$@"
                if rest.hasPrefix(placeholder) {
                    result += arg
                    index = template.index(
                        index, offsetBy: placeholder.count
                    )
                    matched = true
                    break
                }
            }
            if !matched {
                result.append(template[index])
                index = template.index(after: index)
            }
        }
        return result
    }
}

// Mirror cycle 833 (iOS, landed s1662): localized coalesced-chat
// announcement plurals, mirroring Android 9802eb64
// (5 `social_chat_announce_new_*_latest*` plurals x11
// locales). iOS gap at 28ca9a9e: the burst branches in
// AccessibleControls.formatCoalescedChatAnnouncement,
// LiveRegionsPanelFocusPolicy.formatCoalescedGroupChat-
// Announcement and LiveRegionChatCoalescer.flush hardcode
// English "%d new messages..." with no catalog keys, so
// VoiceOver bursts never localize and count==1 would read
// "1 new messages" on any path that reaches the burst form.
//
// iOS parameters: touch single-window shell, VoiceOver
// announcement built at flush time; `localized(in:)` pins
// only the locale identifier and resolves the CLDR plural
// category at announcement time (AppLocalization.plural),
// so a locale change re-resolves instead of freezing a
// String. No macOS parameters copied. English defaults
// preserve the previous hardcoded burst copy exactly for
// count != 1 and add Android's singular for count == 1.
//
// Degradation: a blank/raw-key resolved string, one still
// carrying a positional specifier, or one missing the
// sender/body verbatim degrades to the English form
// (names/body preserved). Android's String.format path
// (a placeholder-less locale silently drops the sender)
// is not copied. Count clamps at 0; the coalescers only
// call these with count >= 2 today, count == 1 is the
// Android plural contract for direct callers.
//
// Landed s1662: AppLocalization.plural stringArguments,
// 5 L10n.Shell.Chat keys + allKeys, catalog 4825 -> 4830,
// burst sites wired with a labels parameter defaulting
// .english (no live caller resolves a locale yet);
// conference formatter awaits an iOS conference coalescer
// (none at c2262aeb).
struct ChatAnnouncementPluralLabels: Equatable {
    var localeIdentifier: String?

    static let english = ChatAnnouncementPluralLabels()

    static func localized(
        in locale: Locale
    ) -> ChatAnnouncementPluralLabels {
        ChatAnnouncementPluralLabels(
            localeIdentifier: locale.identifier
        )
    }

    func newMessagesLatest(
        count: Int, sender: String, body: String
    ) -> String {
        resolve(
            key: L10n.Shell.Chat.announceNewMessagesLatest,
            count: count,
            arguments: [sender, body],
            englishOne: "1 new message. Latest from "
                + "\(sender): \(body)",
            englishOther: "\(max(count, 0)) new messages. "
                + "Latest from \(sender): \(body)"
        )
    }

    func newGroupMessagesLatest(
        count: Int, sender: String, body: String
    ) -> String {
        resolve(
            key: L10n.Shell.Chat.announceNewGroupMessagesLatest,
            count: count,
            arguments: [sender, body],
            englishOne: "1 new group message. Latest from "
                + "\(sender): \(body)",
            englishOther: "\(max(count, 0)) new group "
                + "messages. Latest from \(sender): \(body)"
        )
    }

    func newGroupMessagesLatestIn(
        count: Int, group: String, sender: String, body: String
    ) -> String {
        resolve(
            key: L10n.Shell.Chat
                .announceNewGroupMessagesLatestIn,
            count: count,
            arguments: [group, sender, body],
            englishOne: "1 new group message. Latest in "
                + "\(group) from \(sender): \(body)",
            englishOther: "\(max(count, 0)) new group "
                + "messages. Latest in \(group) from "
                + "\(sender): \(body)"
        )
    }

    func newConferenceMessagesLatest(
        count: Int, sender: String, body: String
    ) -> String {
        resolve(
            key: L10n.Shell.Chat
                .announceNewConferenceMessagesLatest,
            count: count,
            arguments: [sender, body],
            englishOne: "1 new conference message. Latest "
                + "from \(sender): \(body)",
            englishOther: "\(max(count, 0)) new conference "
                + "messages. Latest from \(sender): \(body)"
        )
    }

    func newConferenceMessagesLatestIn(
        count: Int,
        conference: String,
        sender: String,
        body: String
    ) -> String {
        resolve(
            key: L10n.Shell.Chat
                .announceNewConferenceMessagesLatestIn,
            count: count,
            arguments: [conference, sender, body],
            englishOne: "1 new conference message. Latest "
                + "in \(conference) from \(sender): \(body)",
            englishOther: "\(max(count, 0)) new conference "
                + "messages. Latest in \(conference) from "
                + "\(sender): \(body)"
        )
    }

    private func resolve(
        key: L10nKey,
        count: Int,
        arguments: [String],
        englishOne: String,
        englishOther: String
    ) -> String {
        let clamped = max(count, 0)
        let english = clamped == 1 ? englishOne : englishOther
        guard let localeIdentifier else { return english }
        let resolved = AppLocalization.plural(
            key.rawValue,
            count: clamped,
            locale: Locale(identifier: localeIdentifier),
            stringArguments: arguments
        )
        let trimmed = resolved.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              !resolved.contains("%1$"),
              !resolved.contains("%2$"),
              !resolved.contains("%3$"),
              !resolved.contains("%4$"),
              arguments.allSatisfy({ resolved.contains($0) })
        else { return english }
        return resolved
    }
}

/// MCP control-center status + preset-notice copy
/// (session 1665, Android 0b0b7d10). English defaults
/// keep the pure policy testable and existing callers
/// unchanged; the live control-center view passes
/// `localized(in:)` in the in-app locale. Degradation
/// follows cycles 822/830: blank, raw-key, stray-`%`,
/// placeholder-missing-or-duplicated, or control
/// templates fall back to English per field, so a
/// placeholder-less locale never drops a value.
/// Rendering is single-pass literal substitution: an
/// inserted scope, relay state, message, or preset
/// label is never rescanned. Scope and preset labels
/// themselves stay caller-supplied (Android resolves
/// them from their own label resources).
public struct McpControlCenterLabels: Equatable {
    public var appliedPreset = "Applied preset: %1$@"
    public var statusFailed = "Failed: %1$@"
    public var statusRunning = "Running · %1$@"
    public var statusRunningRelay =
        "Running · %1$@ (%2$@)"
    public var statusStarting = "Starting MCP server..."
    public var statusStopped =
        "Stopped · Toggle on to control & test "
            + "Linkpoint via MCP"

    public init() {}

    public static let english = McpControlCenterLabels()

    public static func localized(
        in locale: Locale
    ) -> McpControlCenterLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> McpControlCenterLabels {
        var labels = english
        labels.appliedPreset = template(
            localized(L10n.Shell.Mcp.controlCenterAppliedPreset),
            key: L10n.Shell.Mcp.controlCenterAppliedPreset,
            androidKey: "settings_mcp_control_center_applied_preset",
            placeholders: ["%1$@"]
        ) ?? english.appliedPreset
        labels.statusFailed = template(
            localized(L10n.Shell.Mcp.controlCenterStatusFailed),
            key: L10n.Shell.Mcp.controlCenterStatusFailed,
            androidKey: "settings_mcp_control_center_status_failed",
            placeholders: ["%1$@"]
        ) ?? english.statusFailed
        labels.statusRunning = template(
            localized(L10n.Shell.Mcp.controlCenterStatusRunning),
            key: L10n.Shell.Mcp.controlCenterStatusRunning,
            androidKey: "settings_mcp_control_center_status_running",
            placeholders: ["%1$@"]
        ) ?? english.statusRunning
        labels.statusRunningRelay = template(
            localized(
                L10n.Shell.Mcp.controlCenterStatusRunningRelay
            ),
            key: L10n.Shell.Mcp.controlCenterStatusRunningRelay,
            androidKey: "settings_mcp_control_center_status_running_relay",
            placeholders: ["%1$@", "%2$@"]
        ) ?? english.statusRunningRelay
        labels.statusStarting = plain(
            localized(L10n.Shell.Mcp.controlCenterStatusStarting),
            key: L10n.Shell.Mcp.controlCenterStatusStarting,
            androidKey: "settings_mcp_control_center_status_starting"
        ) ?? english.statusStarting
        labels.statusStopped = plain(
            localized(L10n.Shell.Mcp.controlCenterStatusStopped),
            key: L10n.Shell.Mcp.controlCenterStatusStopped,
            androidKey: "settings_mcp_control_center_status_stopped"
        ) ?? english.statusStopped
        return labels
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String,
        key: L10nKey,
        androidKey: String,
        placeholders: [String]
    ) -> String? {
        var normalized = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        normalized = normalized.replacingOccurrences(
            of: "%1$s", with: "%1$@"
        )
        normalized = normalized.replacingOccurrences(
            of: "%2$s", with: "%2$@"
        )
        var remainder = normalized
        for placeholder in placeholders {
            guard normalized.components(
                separatedBy: placeholder
            ).count == 2 else { return nil }
            remainder = remainder.replacingOccurrences(
                of: placeholder, with: ""
            )
        }
        guard !normalized.isEmpty,
              normalized != key.rawValue,
              normalized != androidKey,
              !remainder.contains("%"),
              !normalized.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return normalized
    }

    /// Single-pass literal substitution over the
    /// template's placeholders in order.
    func render(_ template: String, _ values: [String]) -> String {
        var result = ""
        var rest = Substring(template)
        for (index, value) in values.enumerated() {
            let placeholder = "%\(index + 1)$@"
            guard let range = rest.range(of: placeholder) else {
                return template
            }
            result += rest[..<range.lowerBound]
            result += value
            rest = rest[range.upperBound...]
        }
        result += rest
        return result
    }

    public func appliedPresetNotice(
        profileLabel: String
    ) -> String {
        render(appliedPreset, [profileLabel])
    }

    public func failed(message: String) -> String {
        render(statusFailed, [message])
    }

    public func running(scopeLabel: String) -> String {
        render(statusRunning, [scopeLabel])
    }

    public func runningRelay(
        scopeLabel: String, relayStatusText: String
    ) -> String {
        render(statusRunningRelay, [scopeLabel, relayStatusText])
    }
}

/// MCP HUD announcement + kill-switch chip copy
/// (session 1666, Android 980f368a). English defaults
/// preserve the pure formatting seam; the live chip
/// passes `localized(in:)` in the in-app locale.
/// iOS has no approval/expiry announcement poster yet,
/// so the announce formatters are policy only — no
/// fake caller. Degradation follows cycles 822/830:
/// blank, raw-key, stray-`%`, placeholder-missing-or-
/// duplicated, or control templates fall back to
/// English per field. Rendering is single-pass literal
/// substitution: inserted client/tool/category values
/// are never rescanned. Seconds and counts clamp the
/// way Android's formatters clamp them.
public struct McpHudLabels: Equatable {
    public var announceApprovalExtended =
        "Extended timer for %1$@. %2$lld seconds remaining."
    public var announceApprovalRequest =
        "Agent action request: %1$@ wants to run "
            + "%2$@ (%3$@). Expires in %4$lld seconds."
    public var announceExpiryWarning =
        "%1$lld seconds remaining to approve or deny %2$@."
    public var announceKillSwitch =
        "MCP emergency kill switch engaged. "
            + "All agent actions halted."
    public var announcePendingMany =
        "%1$lld pending MCP approvals."
    public var announcePendingNone =
        "No pending MCP approvals."
    public var announcePendingOne =
        "1 pending MCP approval."
    public var chipHalted = "MCP Halted"
    public var chipKill = "Kill MCP"
    public var chipKillCount = "Kill MCP (%1$lld)"
    public var chipKillDescription =
        "MCP Emergency Kill Switch"

    public init() {}

    public static let english = McpHudLabels()

    public static func localized(
        in locale: Locale
    ) -> McpHudLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> McpHudLabels {
        var labels = english
        labels.announceApprovalExtended = template(
            localized(L10n.Shell.Mcp.hudAnnounceApprovalExtended),
            key: L10n.Shell.Mcp.hudAnnounceApprovalExtended,
            androidKey: "settings_mcp_hud_announce_approval_extended",
            placeholders: ["%1$@", "%2$lld"]
        ) ?? english.announceApprovalExtended
        labels.announceApprovalRequest = template(
            localized(L10n.Shell.Mcp.hudAnnounceApprovalRequest),
            key: L10n.Shell.Mcp.hudAnnounceApprovalRequest,
            androidKey: "settings_mcp_hud_announce_approval_request",
            placeholders: ["%1$@", "%2$@", "%3$@", "%4$lld"]
        ) ?? english.announceApprovalRequest
        labels.announceExpiryWarning = template(
            localized(L10n.Shell.Mcp.hudAnnounceExpiryWarning),
            key: L10n.Shell.Mcp.hudAnnounceExpiryWarning,
            androidKey: "settings_mcp_hud_announce_expiry_warning",
            placeholders: ["%1$lld", "%2$@"]
        ) ?? english.announceExpiryWarning
        labels.announceKillSwitch = plain(
            localized(L10n.Shell.Mcp.hudAnnounceKillSwitch),
            key: L10n.Shell.Mcp.hudAnnounceKillSwitch,
            androidKey: "settings_mcp_hud_announce_kill_switch"
        ) ?? english.announceKillSwitch
        labels.announcePendingMany = template(
            localized(L10n.Shell.Mcp.hudAnnouncePendingMany),
            key: L10n.Shell.Mcp.hudAnnouncePendingMany,
            androidKey: "settings_mcp_hud_announce_pending_many",
            placeholders: ["%1$lld"]
        ) ?? english.announcePendingMany
        labels.announcePendingNone = plain(
            localized(L10n.Shell.Mcp.hudAnnouncePendingNone),
            key: L10n.Shell.Mcp.hudAnnouncePendingNone,
            androidKey: "settings_mcp_hud_announce_pending_none"
        ) ?? english.announcePendingNone
        labels.announcePendingOne = plain(
            localized(L10n.Shell.Mcp.hudAnnouncePendingOne),
            key: L10n.Shell.Mcp.hudAnnouncePendingOne,
            androidKey: "settings_mcp_hud_announce_pending_one"
        ) ?? english.announcePendingOne
        labels.chipHalted = plain(
            localized(L10n.Shell.Mcp.hudChipHalted),
            key: L10n.Shell.Mcp.hudChipHalted,
            androidKey: "settings_mcp_hud_chip_halted"
        ) ?? english.chipHalted
        labels.chipKill = plain(
            localized(L10n.Shell.Mcp.hudChipKill),
            key: L10n.Shell.Mcp.hudChipKill,
            androidKey: "settings_mcp_hud_chip_kill"
        ) ?? english.chipKill
        labels.chipKillCount = template(
            localized(L10n.Shell.Mcp.hudChipKillCount),
            key: L10n.Shell.Mcp.hudChipKillCount,
            androidKey: "settings_mcp_hud_chip_kill_count",
            placeholders: ["%1$lld"]
        ) ?? english.chipKillCount
        labels.chipKillDescription = plain(
            localized(L10n.Shell.Mcp.hudChipKillDescription),
            key: L10n.Shell.Mcp.hudChipKillDescription,
            androidKey: "settings_mcp_hud_chip_kill_description"
        ) ?? english.chipKillDescription
        return labels
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String,
        key: L10nKey,
        androidKey: String,
        placeholders: [String]
    ) -> String? {
        var normalized = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        for index in 1 ... 4 {
            normalized = normalized.replacingOccurrences(
                of: "%\(index)$s", with: "%\(index)$@"
            )
            normalized = normalized.replacingOccurrences(
                of: "%\(index)$d", with: "%\(index)$lld"
            )
        }
        var remainder = normalized
        for placeholder in placeholders {
            guard normalized.components(
                separatedBy: placeholder
            ).count == 2 else { return nil }
            remainder = remainder.replacingOccurrences(
                of: placeholder, with: ""
            )
        }
        guard !normalized.isEmpty,
              normalized != key.rawValue,
              normalized != androidKey,
              !remainder.contains("%"),
              !normalized.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return normalized
    }

    /// Single-pass literal substitution over the
    /// template's placeholders in order.
    func render(
        _ template: String,
        _ placeholders: [String],
        _ values: [String]
    ) -> String {
        var result = ""
        var rest = Substring(template)
        for (placeholder, value) in zip(placeholders, values) {
            guard let range = rest.range(of: placeholder) else {
                return template
            }
            result += rest[..<range.lowerBound]
            result += value
            rest = rest[range.upperBound...]
        }
        result += rest
        return result
    }

    public func approvalRequest(
        clientName: String,
        toolTitle: String,
        categoryLabel: String,
        remainingSeconds: Int64
    ) -> String {
        render(
            announceApprovalRequest,
            ["%1$@", "%2$@", "%3$@", "%4$lld"],
            [
                clientName, toolTitle, categoryLabel,
                String(max(remainingSeconds, 0)),
            ]
        )
    }

    public func expiryWarning(
        toolTitle: String, remainingSeconds: Int64
    ) -> String {
        render(
            announceExpiryWarning,
            ["%1$lld", "%2$@"],
            [String(max(remainingSeconds, 1)), toolTitle]
        )
    }

    public func approvalExtended(
        toolTitle: String, remainingSeconds: Int64
    ) -> String {
        render(
            announceApprovalExtended,
            ["%1$@", "%2$lld"],
            [toolTitle, String(max(remainingSeconds, 1))]
        )
    }

    public func pendingCountStatus(_ pendingCount: Int) -> String {
        switch pendingCount {
        case 0:
            return announcePendingNone
        case 1:
            return announcePendingOne
        default:
            return render(
                announcePendingMany, ["%1$lld"],
                [String(pendingCount)]
            )
        }
    }

    public func chipLabel(
        killSwitchEngaged: Bool, pendingCount: Int
    ) -> String {
        if killSwitchEngaged { return chipHalted }
        if pendingCount > 0 {
            return render(
                chipKillCount, ["%1$lld"],
                [String(pendingCount)]
            )
        }
        return chipKill
    }

    public func chipDescription(
        killSwitchEngaged: Bool
    ) -> String {
        killSwitchEngaged ? chipHalted : chipKillDescription
    }
}

/// MCP relay status copy (mirror cycle 837, Android
/// 97b913b3). The relay client publishes a typed
/// `McpRelayStatus`; consumers render it here in the
/// in-app locale. English defaults preserve the
/// historical statusText; `detail` is shown as-is.
/// Degradation follows cycles 822/830: blank, raw-key,
/// stray-`%`, placeholder-missing-or-duplicated, or
/// control templates fall back to English per field.
/// Rendering is single-pass literal substitution, so an
/// inserted detail is never rescanned.
public struct McpRelayStatusLabels: Equatable {
    public var closedRetry =
        "Relay closed (%1$lld) \u{00B7} retry in %2$llds"
    public var connected = "Connected via encrypted WSS relay"
    public var connecting = "Connecting to internet relay\u{2026}"
    public var disconnected = "Disconnected"
    public var off = "Off"
    public var validation = McpUrlValidationLabels.english
    public var reconnectingRetry =
        "Reconnecting (%1$@)\u{2026} \u{00B7} retry in %2$llds"

    public init() {}

    public static let english = McpRelayStatusLabels()

    public static func localized(
        in locale: Locale
    ) -> McpRelayStatusLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> McpRelayStatusLabels {
        var labels = english
        labels.closedRetry = template(
            localized(L10n.Shell.Mcp.relayStatusClosedRetry),
            key: L10n.Shell.Mcp.relayStatusClosedRetry,
            androidKey: "mcp_bridge_relay_status_closed_retry",
            placeholders: ["%1$lld", "%2$lld"]
        ) ?? english.closedRetry
        labels.connected = plain(
            localized(L10n.Shell.Mcp.relayStatusConnected),
            key: L10n.Shell.Mcp.relayStatusConnected,
            androidKey: "mcp_bridge_relay_status_connected"
        ) ?? english.connected
        labels.connecting = plain(
            localized(L10n.Shell.Mcp.relayStatusConnecting),
            key: L10n.Shell.Mcp.relayStatusConnecting,
            androidKey: "mcp_bridge_relay_status_connecting"
        ) ?? english.connecting
        labels.disconnected = plain(
            localized(L10n.Shell.Mcp.relayStatusDisconnected),
            key: L10n.Shell.Mcp.relayStatusDisconnected,
            androidKey: "mcp_bridge_relay_status_disconnected"
        ) ?? english.disconnected
        labels.off = plain(
            localized(L10n.Shell.Mcp.relayStatusOff),
            key: L10n.Shell.Mcp.relayStatusOff,
            androidKey: "mcp_bridge_relay_status_off"
        ) ?? english.off
        labels.reconnectingRetry = template(
            localized(L10n.Shell.Mcp.relayStatusReconnectingRetry),
            key: L10n.Shell.Mcp.relayStatusReconnectingRetry,
            androidKey: "mcp_bridge_relay_status_reconnecting_retry",
            placeholders: ["%1$@", "%2$lld"]
        ) ?? english.reconnectingRetry
        labels.validation = McpUrlValidationLabels.resolve(
            localized: localized
        )
        return labels
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String,
        key: L10nKey,
        androidKey: String,
        placeholders: [String]
    ) -> String? {
        var normalized = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        for index in 1 ... 2 {
            normalized = normalized.replacingOccurrences(
                of: "%\(index)$s", with: "%\(index)$@"
            )
            normalized = normalized.replacingOccurrences(
                of: "%\(index)$d", with: "%\(index)$lld"
            )
        }
        var remainder = normalized
        for placeholder in placeholders {
            guard normalized.components(
                separatedBy: placeholder
            ).count == 2 else { return nil }
            remainder = remainder.replacingOccurrences(
                of: placeholder, with: ""
            )
        }
        guard !normalized.isEmpty,
              normalized != key.rawValue,
              normalized != androidKey,
              !remainder.contains("%"),
              !normalized.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return normalized
    }

    public func text(for status: McpRelayStatus) -> String {
        switch status {
        case .off:
            return off
        case .connecting:
            return connecting
        case .connected:
            return connected
        case .disconnected:
            return disconnected
        case .closedRetry(let code, let delaySec):
            return render(
                closedRetry, ["%1$lld", "%2$lld"],
                [String(code), String(delaySec)]
            )
        case .reconnectingRetry(let detail, let delaySec):
            return render(
                reconnectingRetry, ["%1$@", "%2$lld"],
                [detail, String(delaySec)]
            )
        case .detail(let text):
            return text
        case .validation(let kind):
            return validation.text(for: kind)
        }
    }

    /// Single-pass literal substitution over the
    /// template's placeholders in order.
    func render(
        _ template: String,
        _ placeholders: [String],
        _ values: [String]
    ) -> String {
        var result = ""
        var rest = Substring(template)
        for (placeholder, value) in zip(placeholders, values) {
            guard let range = rest.range(of: placeholder) else {
                return template
            }
            result += rest[..<range.lowerBound]
            result += value
            rest = rest[range.upperBound...]
        }
        result += rest
        return result
    }
}

/// MCP URL validation copy (session 1667, Android
/// 24cffd6e). Core validation publishes a typed
/// `McpUrlValidationReason`; field/status consumers
/// render it here in the in-app locale. English
/// defaults preserve the historical reason seam.
/// Degradation follows cycles 822/830: blank, raw-key,
/// stray-`%`, or control templates fall back to
/// English per field. No placeholders in any locale.
public struct McpUrlValidationLabels: Equatable {
    public var blockedMetadataHost = "Blocked link-local or cloud metadata host."
    public var publicCredentials = "Public URL must not embed credentials."
    public var publicEmpty = "Enter your public https:// tunnel or reverse-proxy URL (ending with /mcp or domain)."
    public var publicHostMissing = "Public URL is missing a hostname."
    public var publicMalformed = "Malformed public endpoint URL."
    public var publicPlainHttp = "Use https:// for public internet access to protect Bearer tokens in transit."
    public var publicScheme = "Public URL must start with https:// (or http:// on local LAN)."
    public var relayCredentials = "Relay URL must not embed credentials."
    public var relayEmpty = "Enter a wss:// WebSocket relay URL."
    public var relayHostMissing = "Relay URL is missing a valid hostname."
    public var relayMalformed = "Malformed relay URL."
    public var relayPlainWs = "Plain ws:// is allowed only on loopback; use encrypted wss:// for internet relays."
    public var relayScheme = "Relay URL must start with wss:// (or ws:// on localhost for testing)."

    public init() {}

    public static let english = McpUrlValidationLabels()

    public static func localized(
        in locale: Locale
    ) -> McpUrlValidationLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> McpUrlValidationLabels {
        var labels = english
        labels.blockedMetadataHost = plain(
            localized(L10n.Shell.Mcp.relayValidationBlockedMetadataHost),
            key: L10n.Shell.Mcp.relayValidationBlockedMetadataHost,
            androidKey: "mcp_bridge_relay_validation_blocked_metadata_host"
        ) ?? english.blockedMetadataHost
        labels.publicCredentials = plain(
            localized(L10n.Shell.Mcp.relayValidationPublicCredentials),
            key: L10n.Shell.Mcp.relayValidationPublicCredentials,
            androidKey: "mcp_bridge_relay_validation_public_credentials"
        ) ?? english.publicCredentials
        labels.publicEmpty = plain(
            localized(L10n.Shell.Mcp.relayValidationPublicEmpty),
            key: L10n.Shell.Mcp.relayValidationPublicEmpty,
            androidKey: "mcp_bridge_relay_validation_public_empty"
        ) ?? english.publicEmpty
        labels.publicHostMissing = plain(
            localized(L10n.Shell.Mcp.relayValidationPublicHostMissing),
            key: L10n.Shell.Mcp.relayValidationPublicHostMissing,
            androidKey: "mcp_bridge_relay_validation_public_host_missing"
        ) ?? english.publicHostMissing
        labels.publicMalformed = plain(
            localized(L10n.Shell.Mcp.relayValidationPublicMalformed),
            key: L10n.Shell.Mcp.relayValidationPublicMalformed,
            androidKey: "mcp_bridge_relay_validation_public_malformed"
        ) ?? english.publicMalformed
        labels.publicPlainHttp = plain(
            localized(L10n.Shell.Mcp.relayValidationPublicPlainHttp),
            key: L10n.Shell.Mcp.relayValidationPublicPlainHttp,
            androidKey: "mcp_bridge_relay_validation_public_plain_http"
        ) ?? english.publicPlainHttp
        labels.publicScheme = plain(
            localized(L10n.Shell.Mcp.relayValidationPublicScheme),
            key: L10n.Shell.Mcp.relayValidationPublicScheme,
            androidKey: "mcp_bridge_relay_validation_public_scheme"
        ) ?? english.publicScheme
        labels.relayCredentials = plain(
            localized(L10n.Shell.Mcp.relayValidationRelayCredentials),
            key: L10n.Shell.Mcp.relayValidationRelayCredentials,
            androidKey: "mcp_bridge_relay_validation_relay_credentials"
        ) ?? english.relayCredentials
        labels.relayEmpty = plain(
            localized(L10n.Shell.Mcp.relayValidationRelayEmpty),
            key: L10n.Shell.Mcp.relayValidationRelayEmpty,
            androidKey: "mcp_bridge_relay_validation_relay_empty"
        ) ?? english.relayEmpty
        labels.relayHostMissing = plain(
            localized(L10n.Shell.Mcp.relayValidationRelayHostMissing),
            key: L10n.Shell.Mcp.relayValidationRelayHostMissing,
            androidKey: "mcp_bridge_relay_validation_relay_host_missing"
        ) ?? english.relayHostMissing
        labels.relayMalformed = plain(
            localized(L10n.Shell.Mcp.relayValidationRelayMalformed),
            key: L10n.Shell.Mcp.relayValidationRelayMalformed,
            androidKey: "mcp_bridge_relay_validation_relay_malformed"
        ) ?? english.relayMalformed
        labels.relayPlainWs = plain(
            localized(L10n.Shell.Mcp.relayValidationRelayPlainWs),
            key: L10n.Shell.Mcp.relayValidationRelayPlainWs,
            androidKey: "mcp_bridge_relay_validation_relay_plain_ws"
        ) ?? english.relayPlainWs
        labels.relayScheme = plain(
            localized(L10n.Shell.Mcp.relayValidationRelayScheme),
            key: L10n.Shell.Mcp.relayValidationRelayScheme,
            androidKey: "mcp_bridge_relay_validation_relay_scheme"
        ) ?? english.relayScheme
        return labels
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    public func text(for kind: McpUrlValidationReason) -> String {
        switch kind {
        case .blockedMetadataHost:
            return blockedMetadataHost
        case .publicCredentials:
            return publicCredentials
        case .publicEmpty:
            return publicEmpty
        case .publicHostMissing:
            return publicHostMissing
        case .publicMalformed:
            return publicMalformed
        case .publicPlainHttp:
            return publicPlainHttp
        case .publicScheme:
            return publicScheme
        case .relayCredentials:
            return relayCredentials
        case .relayEmpty:
            return relayEmpty
        case .relayHostMissing:
            return relayHostMissing
        case .relayMalformed:
            return relayMalformed
        case .relayPlainWs:
            return relayPlainWs
        case .relayScheme:
            return relayScheme
        }
    }
}

// MARK: - TeleportMilestoneStateLabels (mirror cycle 887)

/// Teleport milestone states (Android 0a6abbae,
/// teleport_milestone_state_* x11). Android's
/// TeleportModalSheet announces each stage's state as
/// its TalkBack description; the iOS teleport sheet
/// shows the same state as the row's trailing text and
/// inside the combined VoiceOver label ("Milestone
/// Resolve, In progress"), resolved in the in-app
/// locale. Per-field English degradation on blank /
/// raw-key / Android-key / %-template /
/// control-character values, like the neighbouring
/// label seams.
struct TeleportMilestoneStateLabels: Equatable {
    var completed = "Completed"
    var failed = "Failed"
    var inProgress = "In progress"
    var pending = "Pending"

    static let english = TeleportMilestoneStateLabels()

    static func localized(
        in locale: Locale
    ) -> TeleportMilestoneStateLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> TeleportMilestoneStateLabels {
        TeleportMilestoneStateLabels(
            completed: plain(
                localized(
                    L10n.Shell.Teleport.milestoneStateCompleted
                ),
                key: L10n.Shell.Teleport
                    .milestoneStateCompleted,
                androidKey: "teleport_milestone_state_completed"
            ) ?? english.completed,
            failed: plain(
                localized(
                    L10n.Shell.Teleport.milestoneStateFailed
                ),
                key: L10n.Shell.Teleport.milestoneStateFailed,
                androidKey: "teleport_milestone_state_failed"
            ) ?? english.failed,
            inProgress: plain(
                localized(
                    L10n.Shell.Teleport
                        .milestoneStateInProgress
                ),
                key: L10n.Shell.Teleport
                    .milestoneStateInProgress,
                androidKey: "teleport_milestone_state_in_progress"
            ) ?? english.inProgress,
            pending: plain(
                localized(
                    L10n.Shell.Teleport.milestoneStatePending
                ),
                key: L10n.Shell.Teleport
                    .milestoneStatePending,
                androidKey: "teleport_milestone_state_pending"
            ) ?? english.pending
        )
    }

    func label(
        for state: AccessibleControlsDefaults
            .TeleportMilestoneState
    ) -> String {
        switch state {
        case .completed: return completed
        case .failed: return failed
        case .inProgress: return inProgress
        case .pending: return pending
        }
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - Entity action button text layout (session 1956)

/// Android wave43 (`a9360ba4`, `AccessibleControls.kt`
/// `ThemedEntityActionButton`): the label's `TextLayoutResult`
/// is captured via `onTextLayout`, remembered keyed by
/// `actionLabel`, and exposed on the merged button semantics
/// as `GetTextLayoutResult` only once a result exists. The
/// inner label keeps `clearAndSetSemantics` (the merged
/// element already speaks the entity-scoped label), one line,
/// ellipsis overflow.
///
/// iOS translation: VoiceOver has no text-layout-result
/// action, so the contract carried over is the shape — one
/// merged accessibility element speaking the entity-scoped
/// label, inner label hidden from accessibility, single line
/// with tail truncation, and a captured layout exposed only
/// when it was captured for the CURRENT label (a stale layout
/// from a previous label is never exposed).
enum EntityActionButtonTextLayoutPolicy {
    struct Plan: Equatable {
        /// Merged element speaks the entity-scoped label.
        let mergedElementSpeaksLabel: Bool
        /// Inner label is hidden from accessibility.
        let innerLabelHidden: Bool
        let labelMaxLines: Int
        /// Tail truncation (Android `TextOverflow.Ellipsis`).
        let tailTruncation: Bool
        /// A layout result may be exposed for the current label.
        let exposeLayoutResult: Bool
    }

    static func plan(
        currentLabel: String,
        capturedForLabel: String?
    ) -> Plan {
        Plan(
            mergedElementSpeaksLabel: true,
            innerLabelHidden: true,
            labelMaxLines: 1,
            tailTruncation: true,
            exposeLayoutResult: capturedForLabel != nil
                && capturedForLabel == currentLabel
        )
    }
}
