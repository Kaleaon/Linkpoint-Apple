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
//   AccessibleChatEntry. No transcript host exists on iOS yet
//   (no CHAT · 2010 screen; ChatComposerView is a send bar
//   only) — wiring it to a live transcript is O90.1, spec-only.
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
//   .attemptLogin already nils focusedField; ChatComposerView
//   clears on send).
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
#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UIKit
#endif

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

#if canImport(SwiftUI) && canImport(UIKit)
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

    /// The chat announcement throttle window, milliseconds — the
    /// trunk's CHAT_ANNOUNCE_THROTTLE_MS, unchanged.
    static let chatAnnounceThrottleMs: Int64 = 1_500

    /// "75%" — `normalizedValue` is 0...1, like the trunk's
    /// PERCENT (which formats a normalized float, not a domain
    /// value).
    static func formatPercent(_ normalizedValue: Float) -> String {
        "\(Int((normalizedValue * 100).rounded()))%"
    }

    /// "15°" / "-28°".
    static func formatDegrees(_ degrees: Float) -> String {
        "\(Int(degrees.rounded()))°"
    }

    /// "256 MB".
    static func formatMegabytes(_ megabytes: Float) -> String {
        "\(Int(megabytes.rounded())) MB"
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
        "\(Int(value.rounded()))"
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

    /// Resolves "Completed", "In progress", "Pending", or
    /// "Failed" for one teleport milestone — the trunk's
    /// resolveTeleportMilestoneState, transliterated verbatim
    /// (including the active-index rule: the highest threshold
    /// reached, or 0 while initiating).
    static func resolveTeleportMilestoneState(
        milestoneIndex: Int,
        thresholds: [Int],
        percent: Int,
        isFailed: Bool
    ) -> String {
        guard !thresholds.isEmpty, thresholds.indices.contains(milestoneIndex) else {
            return isFailed ? "Failed" : "Pending"
        }
        let clamped = min(max(percent, 0), 100)
        let threshold = thresholds[milestoneIndex]
        let nextThreshold: Int? = thresholds.indices.contains(milestoneIndex + 1)
            ? thresholds[milestoneIndex + 1] : nil

        if !isFailed && clamped >= 100 {
            return "Completed"
        }

        let highestReachedIndex = thresholds.lastIndex(where: { clamped >= $0 }) ?? -1
        let activeIndex = highestReachedIndex >= 0 ? highestReachedIndex : 0

        if milestoneIndex < activeIndex {
            return "Completed"
        } else if milestoneIndex == activeIndex {
            if isFailed {
                return "Failed"
            }
            if let nextThreshold, clamped >= nextThreshold {
                return "Completed"
            }
            if clamped >= threshold || milestoneIndex == 0 {
                return "In progress"
            }
            return "Pending"
        } else {
            return "Pending"
        }
    }

#if canImport(SwiftUI) && canImport(UIKit)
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
            minRatio: ColorContrast.wcagAAChrome)
        let safeIcon = ColorContrast.ensureMinContrast(
            fg: rawIcon, bg: effectiveBg,
            minRatio: ColorContrast.wcagAAChrome)
        let safeText = ColorContrast.ensureMinContrast(
            fg: rawText, bg: effectiveBg,
            minRatio: ColorContrast.wcagAAText)

        return MilestoneAccessibleColors(
            effectiveBackground: effectiveBg,
            itemBackground: itemBg,
            borderColor: safeBorder,
            iconTint: safeIcon,
            textTint: safeText)
    }
#endif

    /// Non-colour authorship prefix ("You" vs "Incoming") so
    /// sender identity is never conveyed by colour alone
    /// (WCAG 1.4.1 / 1.3.1).
    static func chatAuthorshipPrefix(outgoing: Bool) -> String {
        outgoing ? "You" : "Incoming"
    }

    static func formatChatSenderHeader(entry: AccessibleChatEntry) -> String {
        let prefix = chatAuthorshipPrefix(outgoing: entry.outgoing)
        let sender = entry.fromName.trimmingCharacters(in: .whitespaces)
        if sender.isEmpty || sender.lowercased() == prefix.lowercased() {
            return prefix
        }
        return "\(prefix) · \(sender)"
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
        entry: AccessibleChatEntry, formattedTime: String
    ) -> String {
        let header = formatChatSenderHeader(entry: entry)
        let body = formatChatBodyText(entry: entry)
        return "\(header), \(formattedTime): \(body)"
    }

    /// Formats one or more newly arrived chat/IM entries
    /// coalesced within a single throttle window.
    static func formatCoalescedChatAnnouncement(
        entries: [AccessibleChatEntry]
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
        return "\(entries.count) new messages. Latest from \(sender): \(latestBody)"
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
    var errorLine: String? = nil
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
}

#if canImport(SwiftUI) && canImport(UIKit)

// MARK: - Live-region announcements (D90.2)

/// The announcement priority a call site expresses. iOS has no
/// LiveRegionMode: both priorities post a VoiceOver
/// `.announcement`; assertive posts immediately on the state
/// change, polite posts through the same path — the distinction
/// is the call-site convention, and the ordering (assertive
/// first, polite queued behind it) is what the coalescer and
/// the views preserve. TODO(first-VoiceOver-leg): verify
/// VoiceOver speaks the assertive-first ordering on device.
enum LinkpointAnnouncementPriority {
    case polite
    case assertive
}

/// Posts VoiceOver announcements. A blank string posts nothing
/// — a cleared status never speaks.
enum LinkpointAccessibilityAnnouncer {
    static func announce(
        _ text: String, priority: LinkpointAnnouncementPriority
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        UIAccessibility.post(notification: .announcement, argument: trimmed)
    }

    static func announcePolite(_ text: String) {
        announce(text, priority: .polite)
    }

    static func announceAssertive(_ text: String) {
        announce(text, priority: .assertive)
    }
}

/// The live-region view modifier: when `announcement` becomes a
/// non-empty string (on appear or on change), posts it to
/// VoiceOver at `priority`. It does NOT touch the accessibility
/// tree — the view keeps whatever label its own content gives
/// it; the modifier only speaks the status. This is the iOS
/// translation of the trunk's linkpointPoliteStatus /
/// linkpointAssertiveAlert (which set liveRegion + content
/// description on the semantics node — iOS has no such node).
private struct LinkpointLiveRegionModifier: ViewModifier {
    let announcement: String?
    let priority: LinkpointAnnouncementPriority

    func body(content: Content) -> some View {
        content
            .onAppear {
                if let announcement, !announcement.isEmpty {
                    LinkpointAccessibilityAnnouncer.announce(
                        announcement, priority: priority)
                }
            }
            .onChange(of: announcement ?? "") { _, newValue in
                if !newValue.isEmpty {
                    LinkpointAccessibilityAnnouncer.announce(
                        newValue, priority: priority)
                }
            }
    }
}

extension View {
    /// Polite VoiceOver live region (WCAG 2.2 SC 4.1.3) for
    /// non-urgent status, filter counts, validation feedback,
    /// and progress notices — the trunk's linkpointPoliteStatus.
    func linkpointPoliteStatus(_ announcement: String? = nil) -> some View {
        modifier(LinkpointLiveRegionModifier(
            announcement: announcement, priority: .polite))
    }

    /// Assertive VoiceOver live region (WCAG 2.2 SC 4.1.3,
    /// 3.3.1) for urgent security prompts and failure alerts —
    /// the trunk's linkpointAssertiveAlert.
    func linkpointAssertiveAlert(_ announcement: String? = nil) -> some View {
        modifier(LinkpointLiveRegionModifier(
            announcement: announcement, priority: .assertive))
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
}

// MARK: - Accessible rows (D90.1, D90.7)

/// The combined label for a control row: title, plus the
/// summary after a comma when one exists — one VoiceOver stop
/// for the whole row, like the trunk's merged rows.
private func accessibleRowLabel(title: String, summary: String?) -> String {
    guard let summary, !summary.isEmpty else { return title }
    return "\(title), \(summary)"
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

/// Accessible >= 44pt multi-action row container that groups child
/// elements with `.accessibilityElement(children: .contain)` so
/// nested buttons remain individually focusable by VoiceOver, while
/// optionally exposing named `.accessibilityAction` custom rotor
/// actions (WCAG 2.2 SC 4.1.2, 2.1.1).
struct AccessibleActionRow<Content: View>: View {
    let customActions: [AccessibleRowAction]
    let minHeight: CGFloat
    private let content: Content

    init(
        customActions: [AccessibleRowAction] = [],
        minHeight: CGFloat = AccessibleControlsDefaults.minControlRowHeight,
        @ViewBuilder content: () -> Content
    ) {
        self.customActions = AccessibleControlsDefaults.normalizedRowActions(customActions)
        self.minHeight = max(minHeight, AccessibleControlsDefaults.minControlRowHeight)
        self.content = content()
    }

    var body: some View {
        content
            .frame(minHeight: minHeight)
            .accessibilityElement(children: .contain)
            .modifier(AccessibleRowCustomActionsModifier(actions: customActions))
    }
}

/// Accessible >= 44pt switch row merging title, optional
/// summary, and a native Toggle into a single VoiceOver focus
/// stop — the trunk's ThemedSwitchRow, in iOS parameters (the
/// native Toggle already carries the toggle trait and the
/// on/off value; the row adds the 44pt floor and the combined
/// label).
struct AccessibleSwitchRow: View {
    let title: String
    let summary: String?
    @Binding var isOn: Bool
    var enabled: Bool = true

    init(
        title: String, isOn: Binding<Bool>,
        summary: String? = nil, enabled: Bool = true
    ) {
        self.title = title
        self.summary = summary
        self._isOn = isOn
        self.enabled = enabled
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let summary {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(!enabled)
        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibleRowLabel(title: title, summary: summary))
        .accessibilityValue(isOn ? "On" : "Off")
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
                    if let summary {
                        Text(summary)
                            .font(.caption)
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
                        .fontWeight(isSelected ? .bold : .regular)
                    if let summary {
                        Text(summary)
                            .font(.caption)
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
/// domain-formatted value (`%`, `°`, `MB`, `mm`, `m`, `x`) so
/// VoiceOver announces both the control's name and a
/// real-world value instead of a raw normalized float — the
/// trunk's ThemedLabeledSlider, in iOS parameters (WCAG 2.2
/// SC 4.1.2). The header's value text is hidden from
/// VoiceOver (it duplicates the slider's value); the slider
/// itself carries label + formatted value.
struct AccessibleLabeledSlider: View {
    let label: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let step: Float?
    let unit: SliderValueUnit
    var summary: String? = nil
    var enabled: Bool = true

    init(
        label: String, value: Binding<Float>,
        range: ClosedRange<Float> = 0...1,
        step: Float? = nil,
        unit: SliderValueUnit = .percent,
        summary: String? = nil, enabled: Bool = true
    ) {
        self.label = label
        self._value = value
        self.range = range
        self.step = step
        self.unit = unit
        self.summary = summary
        self.enabled = enabled
    }

    private var formattedValue: String {
        AccessibleControlsDefaults.formatSliderValue(value, unit: unit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.subheadline)
                Spacer()
                Text(formattedValue)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            if let summary {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let step {
                Slider(value: $value, in: range, step: step)
                    .disabled(!enabled)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityLabel(label)
                    .accessibilityValue(formattedValue)
            } else {
                Slider(value: $value, in: range)
                    .disabled(!enabled)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityLabel(label)
                    .accessibilityValue(formattedValue)
            }
        }
    }
}

/// Accessible >= 44pt filter / preset chip conveying selection via
/// non-color cues (checkmark icon, bold text, heavier border) plus
/// the `.isSelected` accessibility trait (WCAG 1.4.1, 4.1.2, 2.5.8).
struct AccessibleFilterChip: View {
    let label: String
    let isSelected: Bool
    var tint: Color = .accentColor
    var isFullWidth: Bool = false
    var accessibilityLabelText: String? = nil
    let action: () -> Void

    init(
        label: String,
        isSelected: Bool,
        tint: Color = .accentColor,
        isFullWidth: Bool = false,
        accessibilityLabel: String? = nil,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.isSelected = isSelected
        self.tint = tint
        self.isFullWidth = isFullWidth
        self.accessibilityLabelText = accessibilityLabel
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                Text(label)
                    .font(.subheadline)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .padding(.horizontal, 12)
            .frame(
                maxWidth: isFullWidth ? .infinity : nil,
                minHeight: AccessibleControlsDefaults.minControlRowHeight
            )
            .foregroundStyle(isSelected ? tint : .primary)
            .background(
                isSelected ? tint.opacity(0.15) : Color(.secondarySystemBackground),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? tint : Color(.separator), lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabelText ?? label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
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
            UIPasteboard.general.string = valueToCopy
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
    let message: String
    var tint: Color = .red

    init(message: String, tint: Color = .red) {
        self.message = message
        self.tint = tint
    }

    private var bannerText: String {
        AccessibleControlsDefaults.errorBannerText(message)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(bannerText)
                .font(.footnote)
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(bannerText)
        .linkpointAssertiveAlert(bannerText)
    }
}

// MARK: - Shared interaction guardrails

/// Adds a keyboard-accessory `Done` button above `.numberPad` (or any
/// numeric keypad lacking a return key) so users can always dismiss the
/// keyboard in one tap to reach primary action buttons.
struct NumericKeyboardDismissModifier: ViewModifier {
    let onDismiss: () -> Void

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    onDismiss()
                }
                .accessibilityIdentifier("keyboard_done_button")
            }
        }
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
    var subject: String? = nil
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
            UIPasteboard.general.string = valueToCopy
            resetTask?.cancel()
            let generation = copyState.markCopied()
            LinkpointAccessibilityAnnouncer.announcePolite(announcementText)
            resetTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: resetDelayNanoseconds)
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
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Spacer()
                    Text(statusLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(statusLabel). \(detail)")
    }
}

#endif
