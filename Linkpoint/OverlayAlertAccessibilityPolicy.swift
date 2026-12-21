// Mirror cycle 539 (iOS): Android PR #358 (merge b3e4fddb, head
// f48c0f82, 5f +261/-19) "Standardize overlay pane semantics and
// alert toast live regions", translated to iOS parameters: touch,
// single-window phone/tablet, safe-area drawer/sheet, VoiceOver
// (never TalkBack paneTitle/isTraversalGroup copied literally,
// never macOS window/menu parameters).
//
// Android delta: AccessibleControlsDefaults.buildOverlayPaneSemantics
// (paneTitle + isTraversalGroup=true, descendants NOT cleared) on
// PlacesDrawer / SnapshotPreviewSheet / NotificationCenterDrawer,
// and AlertToastAccessibility routing each AlertToastHost card to
// LiveRegionMode.Assertive when requiresCaution || modal ||
// region-restart, else LiveRegionMode.Polite.
//
// iOS translation: an overlay pane is a named VoiceOver container
// (.accessibilityElement(children: .contain) + label, so nested
// controls stay individually focusable — the .contain equivalent
// of "traversal group without clearing descendants"), announced
// politely on open through the credited live-region path; an alert
// toast posts a UIAccessibility .announcement whose speech-queue
// flag carries polite-vs-assertive (iOS has no LiveRegionMode).
//
// Credited prior iOS work, not duplicated: AccessibleControls
// (D90.2 LinkpointAnnouncementPriority, announcementPayload,
// resolveLiveRegionAnnouncement dedupe, LinkpointAccessibilityAnnouncer,
// linkpointPoliteStatus / linkpointAssertiveAlert /
// linkpointLandmarkRegion), NotificationCenterPolicy
// (NotificationRecord, cycle 434), RegionRestartAlertDetector
// (SystemDialogPolicy, cycle 470). This file adds only the PR #358
// delta: the three named overlay panes, toast classification /
// announcement composition / re-announce gate, and the two View
// modifiers live wiring attaches (G-539-1).
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed (G-539-2).

import Foundation
#if canImport(SwiftUI)
    import SwiftUI
#endif

// MARK: - Overlay panes (Android accessibleOverlayPane)

/// Overlay and HUD drawer surfaces standardized with named VoiceOver
/// container semantics. Raw values are stable identifiers for
/// tests/telemetry, not spoken text.
enum OverlayPaneKind: String, CaseIterable, Equatable {
    case places
    case snapshotPreview
    case notifications
    case quickPrefs
    case ao
    case toolsMenu
    case eepEditor

    /// Fallback spoken title when the caller passes no localized
    /// title (Android resolves R.string.world_map_places /
    /// snapshot_preview_title / shell_notification_center_notifications
    /// at the call site; iOS callers pass the localized string and
    /// this default only guards a blank).
    var defaultTitle: String {
        switch self {
        case .places: return "Places"
        case .snapshotPreview: return "Snapshot Preview"
        case .notifications: return "Notifications"
        case .quickPrefs: return "Quick Preferences"
        case .ao: return "Animation Override"
        case .toolsMenu: return "World Tools"
        case .eepEditor: return "Environment Editor"
        }
    }

    /// iOS drawer/sheet width cap in points, translated from the
    /// Android surfaces (Places/Notifications/QuickPrefs/AO: 420dp;
    /// Tools: 380dp; EEP: 400dp; Snapshot sheet: 520dp). The
    /// fraction is applied against the safe-area width by live
    /// wiring; the cap is pinned here so phone and tablet agree.
    var maxWidthPoints: Double {
        switch self {
        case .places, .notifications, .quickPrefs, .ao: return 420
        case .toolsMenu: return 380
        case .eepEditor: return 400
        case .snapshotPreview: return 520
        }
    }

    var widthFraction: Double {
        switch self {
        case .places, .quickPrefs, .ao, .toolsMenu: return 0.90
        case .notifications, .eepEditor: return 0.88
        case .snapshotPreview: return 1.0
        }
    }
}

/// Resolved VoiceOver semantics for one overlay pane: the iOS
/// equivalent of Android `paneTitle = title; isTraversalGroup = true`
/// with `isClearingSemantics == false`.
struct OverlayPaneSemantics: Equatable {
    /// Spoken container label (trimmed localized title, never blank).
    let title: String
    /// Descendants remain individually focusable (.contain), never
    /// combined into one stop and never cleared.
    let containsDescendants: Bool
    let clearsDescendantSemantics: Bool
    /// VoiceOver sort priority: above the world HUD, below toasts,
    /// so a swipe sequence reaches the pane before HUD chrome but
    /// an assertive toast still wins.
    let sortPriority: Double
    /// Pane-open announcement queues behind ongoing speech: opening
    /// a drawer is user-initiated, never an interruption.
    let openAnnouncementPriority: LinkpointAnnouncementPriority

    init(title: String) {
        self.title = title
        self.containsDescendants = true
        self.clearsDescendantSemantics = false
        self.sortPriority = OverlayAlertAccessibilityPolicy.paneSortPriority
        self.openAnnouncementPriority = .polite
    }
}

// MARK: - Alert toasts (Android AlertToastAccessibility)

/// One resolved toast announcement: composed text plus the
/// polite/assertive routing live wiring hands to the credited
/// announcer. `queueBehindSpeech` is the iOS speech-queue flag
/// (true = polite, false = assertive interrupt).
struct AlertToastAnnouncement: Equatable {
    let recordId: String
    let text: String
    let priority: LinkpointAnnouncementPriority
    let isCriticalOrError: Bool

    var queueBehindSpeech: Bool { priority == .polite }
    var sortPriority: Double {
        isCriticalOrError
            ? OverlayAlertAccessibilityPolicy.assertiveToastSortPriority
            : OverlayAlertAccessibilityPolicy.politeToastSortPriority
    }
}

/// Re-announce gate for the toast host. The credited live-region
/// modifier suppresses consecutive identical *text* (SwiftUI
/// re-renders); a toast host additionally keys on record identity,
/// so a new toast with identical wording still announces, and the
/// same record escalating routine -> critical re-announces
/// assertively instead of being swallowed as a duplicate.
struct AlertToastAnnouncementGate: Equatable {
    private(set) var lastRecordId: String?
    private(set) var lastText: String?
    private(set) var lastWasCritical: Bool

    init() {
        self.lastRecordId = nil
        self.lastText = nil
        self.lastWasCritical = false
    }

    /// Returns the announcement to post, or nil when this exact
    /// record+text+criticality was already announced (re-render).
    mutating func announcement(
        for record: NotificationRecord
    ) -> AlertToastAnnouncement? {
        guard let resolved = OverlayAlertAccessibilityPolicy
            .toastAnnouncement(for: record) else { return nil }
        let isDuplicate = resolved.recordId == lastRecordId
            && resolved.text == lastText
            && resolved.isCriticalOrError == lastWasCritical
        if isDuplicate { return nil }
        lastRecordId = resolved.recordId
        lastText = resolved.text
        lastWasCritical = resolved.isCriticalOrError
        return resolved
    }

    /// Toast dismissed / host emptied: the next toast announces
    /// even if it repeats the dismissed one's wording.
    mutating func reset() {
        lastRecordId = nil
        lastText = nil
        lastWasCritical = false
    }
}

// MARK: - Policy

enum OverlayAlertAccessibilityPolicy {
    static let paneSortPriority: Double = 10
    static let politeToastSortPriority: Double = 20
    static let assertiveToastSortPriority: Double = 30

    /// Trimmed localized title, falling back to the pane default
    /// on blank/whitespace so VoiceOver never gets an empty
    /// container label (Android paneTitle is always a resolved
    /// string resource; the guard is the iOS-side equivalent).
    static func paneTitle(
        kind: OverlayPaneKind, localizedTitle: String?
    ) -> String {
        let trimmed = (localizedTitle ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? kind.defaultTitle : trimmed
    }

    static func paneSemantics(
        kind: OverlayPaneKind, localizedTitle: String? = nil
    ) -> OverlayPaneSemantics {
        OverlayPaneSemantics(
            title: paneTitle(kind: kind, localizedTitle: localizedTitle)
        )
    }

    /// Android `AlertToastAccessibility.isCriticalOrErrorAlert`,
    /// verbatim classification: caution, modal, or region restart.
    static func isCriticalOrErrorAlert(
        _ record: NotificationRecord
    ) -> Bool {
        record.requiresCaution || record.modal
            || RegionRestartAlertDetector.isRegionRestartAlert(record)
    }

    static func toastPriority(
        for record: NotificationRecord
    ) -> LinkpointAnnouncementPriority {
        isCriticalOrErrorAlert(record) ? .assertive : .polite
    }

    /// Composed spoken text for a toast card. Android's live region
    /// speaks the card's own semantics; iOS posts one announcement
    /// string, so title and body join deterministically: blank
    /// parts drop, an exact title/body repeat speaks once, and a
    /// title already ending in terminal punctuation takes a space
    /// rather than a second period. Nil when both are blank —
    /// VoiceOver never gets an empty announcement.
    static func toastText(for record: NotificationRecord) -> String? {
        let title = record.title
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let body = record.body
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty && body.isEmpty { return nil }
        if body.isEmpty || body == title { return title }
        if title.isEmpty { return body }
        if title.hasSuffix(".") || title.hasSuffix("!")
            || title.hasSuffix("?") || title.hasSuffix(":") {
            return title + " " + body
        }
        return title + ". " + body
    }

    static func toastAnnouncement(
        for record: NotificationRecord
    ) -> AlertToastAnnouncement? {
        guard let text = toastText(for: record) else { return nil }
        let critical = isCriticalOrErrorAlert(record)
        return AlertToastAnnouncement(
            recordId: record.id,
            text: text,
            priority: critical ? .assertive : .polite,
            isCriticalOrError: critical
        )
    }
}

#if canImport(SwiftUI)
    private struct AlertToastLiveRegionModifier: ViewModifier {
        let record: NotificationRecord
        @Environment(\.locale) private var locale
        @State private var gate = AlertToastAnnouncementGate()

        private func announceIfNeeded(for record: NotificationRecord) {
            if let announcement = gate.announcement(for: record) {
                LinkpointAccessibilityAnnouncer.announce(
                    announcement.text,
                    priority: announcement.priority,
                    speechLanguageTag: LocalePackCatalogPolicy.speechLanguageTag(for: locale)
                )
            }
        }

        func body(content: Content) -> some View {
            content
                .onAppear {
                    announceIfNeeded(for: record)
                }
                .onChange(of: record) { _, nextRecord in
                    announceIfNeeded(for: nextRecord)
                }
                .onDisappear {
                    gate.reset()
                }
        }
    }

    extension View {
        /// Marks a modal drawer/sheet surface as a named VoiceOver
        /// overlay pane (WCAG 2.2 SC 2.4.3, 4.1.2): `.contain` keeps
        /// nested controls individually focusable (Android traversal
        /// group without clearing descendants), the label names the
        /// pane, and opening announces the title politely through the
        /// credited live-region path without moving VoiceOver focus.
        /// Attach inside the safe area on the pane surface itself —
        /// never on the scrim, which stays accessibility-hidden by
        /// the caller's existing wiring.
        func linkpointOverlayPane(
            _ kind: OverlayPaneKind, localizedTitle: String? = nil
        ) -> some View {
            let semantics = OverlayAlertAccessibilityPolicy.paneSemantics(
                kind: kind, localizedTitle: localizedTitle
            )
            return self
                .accessibilityElement(children: .contain)
                .accessibilityLabel(semantics.title)
                .accessibilitySortPriority(semantics.sortPriority)
                .linkpointPoliteStatus(semantics.title)
        }

        /// Alert-toast live region (WCAG 2.2 SC 4.1.3): critical/error
        /// toasts announce assertively (interrupt), routine simulator
        /// toasts politely (queue), gated by `AlertToastAnnouncementGate`
        /// so re-renders are suppressed while new records and routine ->
        /// critical escalations announce reliably. A blank record attaches
        /// no live region at all.
        @ViewBuilder
        func linkpointAlertToastLiveRegion(
            _ record: NotificationRecord
        ) -> some View {
            if let announcement = OverlayAlertAccessibilityPolicy
                .toastAnnouncement(for: record) {
                self
                    .accessibilitySortPriority(announcement.sortPriority)
                    .modifier(AlertToastLiveRegionModifier(record: record))
            } else {
                self
            }
        }
    }
#endif
