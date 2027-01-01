// TeleportProgressView.swift — teleport progress UI, iOS shell
// (mirror cycle 17, 2026-12-01).
//
// A SwiftUI progress sheet over the cycle-15 shell-side teleport
// session mirror (`TeleportSession.swift` + `SessionBridge.
// teleportSession`): phase + destination + elapsed + the retry /
// cancel / dismiss actions. It reads the shell mirror only — the
// core's `teleportSession` flow is observed through
// `SessionBridge.refreshTeleportSession()` (polled every 250 ms
// while the sheet is presented; a push-based StateFlow collector is
// the follow-up), and the view never claims to know what the grid
// did beyond what the mirror holds.
//
// Corrections applied this cycle (Android spec, cycle 17):
// - Phases are the TRUNK enum (Models.kt:105-113, remote
//   linkpoint-base main b23b359b): INITIATING, CONTACTING,
//   PREPARING, ARRIVING, COMPLETED, FAILED, CANCELLED. There is NO
//   LOOKING_UP phase (the map-name lookup runs inside teleport()
//   while the phase is INITIATING), NO REQUESTED phase
//   (sendTeleportRequest is instant; the nearest observable phase
//   is CONTACTING), and NO IN_PROGRESS phase (PREPARING then
//   ARRIVING). The cycle-15 `TeleportSession.swift` already mirrors
//   the trunk enum exactly, so no enum correction was needed — the
//   brief's phase list was the stale half. Display labels below map
//   the trunk cases one-to-one.
// - COMPLETED auto-clear is DECIDED, not open: the trunk clears a
//   completed session after a literal `delay(500)` (ViewerSession.kt
//   :794, remote main b23b359b; unnamed literal). The shell mirror
//   does NOT fake the timer — the core flow clears it and
//   `refreshTeleportSession` observes the nil. OPEN is only whether
//   FAILED / CANCELLED should also auto-clear, and at what value
//   (`TeleportAutoClear.failedCancelledMilliseconds`).
// - RETRY IS GATED TO FAILED (Android found the retry affordance
//   rendering always, including mid-flight — a real hardening gap).
//   `TeleportProgressLogic.canRetry` is true only while the phase
//   is FAILED; the Retry button is disabled in every other phase,
//   including mid-flight and after completion. A disconnected retry
//   stays enabled while FAILED: the s236 synchronous rule fails it
//   deterministically with "Not connected to Second Life" and
//   launches no async work, so enabling it is safe.
// - TYPED TARGET RETRY: `TeleportSessionState` carries a typed
//   `TeleportTarget` (home, landmark UUID + name, or SLurl region
//   with coordinates) that survives core progress refreshes so
//   `SessionBridge.retryTeleport()` dispatches the matching core
//   verb across all three destination types (see
//   docs/TELEPORT-UI-IOS.md for first-Xcode-build export pins).
// - No orbit / teleport-target controls are built here (U-66
//   territory). No macOS code is copied (translation, never copy).
//
// iOS parameters honoured: touch-first (large bordered buttons, no
// keyboard/mouse assumptions); VoiceOver labels on every row and
// button; Dynamic Type (system fonts, no fixed sizes); safe areas
// (the sheet lays out inside them — only the background extends
// under them). The sheet presents from the connected view when the
// mirror is non-nil; a swipe-dismiss clears the mirror through the
// bridge (the same clear the Dismiss button performs).

import SwiftUI

/// Auto-clear timeouts for teleport terminal states (mirror cycle
/// 17 correction — Android spec).
enum TeleportAutoClear {
    /// COMPLETED auto-clear, milliseconds — DECIDED, not open: the
    /// trunk clears a completed session after a literal `delay(500)`
    /// (ViewerSession.kt:794, remote linkpoint-base main b23b359b;
    /// unnamed literal). This constant records the trunk's value;
    /// the shell mirror does NOT run the timer — the core flow
    /// clears the session and `refreshTeleportSession` observes the
    /// nil. No code in this shell applies this constant to a timer.
    static let completedMilliseconds = 500

    /// OPEN: whether FAILED / CANCELLED should also auto-clear, and
    /// at what value. No value is chosen here — `nil` means no
    /// auto-clear is decided — so terminal FAILED / CANCELLED states
    /// stay until the user dismisses them.
    static let failedCancelledMilliseconds: Int? = nil
}

/// Display labels for the trunk teleport phases.
extension TeleportPhase {
    /// The user-facing phase label, one-to-one with the trunk enum
    /// (Models.kt:105-113). No LOOKING_UP / REQUESTED / IN_PROGRESS
    /// labels exist because the trunk has no such phases.
    var displayName: String {
        switch self {
        case .initiating: return "Initiating"
        case .contacting: return "Contacting"
        case .preparing: return "Preparing"
        case .arriving: return "Arriving"
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }

    // `isTerminal` lives on the enum in TeleportSession.swift:
    // this file is excluded from the SwiftPM core target, and
    // NavigationCoordinator (included) reads the property.
}

/// The pure view-model rules for the teleport progress sheet.
/// Vector-tested by a Python transliteration of this exact logic
/// (`hidden_files/test-vectors/cycle17-ios-teleport-ui-vectors.py`).
enum TeleportProgressLogic {
    /// Retry is offered ONLY while the session is FAILED (mirror
    /// cycle 17 correction — the Android gap: retry rendered always,
    /// including mid-flight). Connection does not gate it: a
    /// disconnected retry fails synchronously per the s236 rule and
    /// launches no async work, so it is safe to offer while FAILED
    /// and disconnected.
    static func canRetry(session: TeleportSessionState?) -> Bool {
        session?.phase == .failed
    }

    /// Cancel is offered while a session exists and is not terminal
    /// — cancelling a terminal state is meaningless; terminal
    /// states are dismissed instead.
    static func canCancel(session: TeleportSessionState?) -> Bool {
        guard let session else { return false }
        return !session.phase.isTerminal
    }

    /// Dismiss is offered only for terminal states (COMPLETED,
    /// FAILED, CANCELLED) — an explicit user clear of a finished
    /// teleport. Terminal states stay until dismissed: no timed
    /// auto-clear is applied to FAILED / CANCELLED (see
    /// `TeleportAutoClear` — OPEN).
    static func canDismiss(session: TeleportSessionState?) -> Bool {
        guard let session else { return false }
        return session.phase.isTerminal
    }

    /// The destination line: the region name once the core knows it,
    /// else the destination the attempt started with (a region name,
    /// a landmark name, or "Home").
    static func destinationDisplay(for session: TeleportSessionState) -> String {
        session.regionName ?? session.destination
    }

    /// Elapsed time as `m:ss` (minutes unbounded: `61:05`). The end
    /// is `completedAt` for a finished attempt, else the given
    /// moment. A non-positive interval reads `0:00`, never a
    /// negative clock.
    static func elapsedText(from start: Date, to end: Date) -> String {
        let seconds = max(0, Int(end.timeIntervalSince(start)))
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
    }

    /// The debug-only attempt-id line. `attemptId` 0 means the state
    /// came from the core flow, which carries no epoch until the
    /// base s236 port lands — shown as unstamped, never as a
    /// fabricated id. `nil` hides the row entirely (no session).
    static func attemptDebugText(for session: TeleportSessionState?) -> String? {
        guard let session else { return nil }
        if session.attemptId > 0 { return "Attempt #\(session.attemptId)" }
        return "Attempt — unstamped (core)" // linkpoint-copy-opt-out: Debug-only helper gated by #if DEBUG in TeleportProgressView
    }
}

/// The teleport progress sheet: phase + destination + elapsed +
/// retry / cancel / dismiss over one `TeleportSessionState`.
///
/// The view is state-driven, not timer-driven: it renders the
/// session it is handed, and the parent re-presents it with the
/// fresh session whenever the bridge publishes a new one. Elapsed
/// time ticks through a `TimelineView`, not a `Timer` the view
/// owns.
struct TeleportProgressView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    /// The session to display. The parent passes the bridge's
    /// published `teleportSession`; a nil session never reaches
    /// this view (the sheet presents only while it is non-nil).
    let session: TeleportSessionState
    /// Whether the bridge reports a connected session. Shown as a
    /// hint while FAILED and disconnected — the retry stays enabled
    /// (the s236 synchronous rule fails it deterministically), but
    /// the user is told why it will fail.
    let isConnected: Bool
    /// Retry the teleport through the bridge's epoch guard
    /// (`SessionBridge.retryTeleport`). The button is enabled only
    /// while FAILED (`TeleportProgressLogic.canRetry`).
    let onRetry: () -> Void
    /// Cancel the teleport (`SessionBridge.cancelTeleportSession` —
    /// clears the shell mirror and the core session; it does NOT
    /// abort the grid-side teleport, which has no abort verb pinned
    /// — see docs/TELEPORT-UI-IOS.md). Enabled only while the
    /// session is non-terminal.
    let onCancel: () -> Void
    /// Explicit user dismiss of a terminal state (same bridge clear
    /// as cancel, offered only once the teleport is over).
    let onDismiss: () -> Void

    // Body split into sections (s1378): the single-expression
    // body timed out the macOS type-checker at this line in CI
    // (Appetize 49783648043, df17c43f); each section below is
    // type-checked independently. Rendering is unchanged.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerSection
                progressSection
                milestonesSection
                destinationSection
                statusSection
                elapsedSection
                debugSection
                notConnectedSection
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            actionsBar
        }
        .linkpointSheetChrome(
            title: L10n.Screen.teleport,
            showsDismissButton: false
        )
    }

    @ViewBuilder
    private var headerSection: some View {
        // Phase + progress: a determinate bar while the
        // teleport is in flight; the terminal phase label
        // once it is over.
        HStack {
            Text(L10n.Screen.teleport.key)
                .linkpointFont(.title2)
                .linkpointHeading(.h1)
            Spacer()
            Text(session.phase.displayName)
                .linkpointFont(.headline)
                .accessibilityLabel(L10n.Shell.Ui.teleportPhase.formatted(in: locale, ["v1": "\(session.phase.displayName)"]))
        }
    }

    @ViewBuilder
    private var progressSection: some View {
        if !session.phase.isTerminal {
            ProgressView(value: Double(session.stepPercent), total: 100)
                // Mirror cycle 90 (PR #12): the trunk's
                // determinate progress semantics
                // (contentDescription "Teleport progress" +
                // ProgressBarRangeInfo current = percent /
                // 100) — the iOS translation is the label
                // + the percent value.
                .accessibilityLabel(L10n.Shell.Ui.teleportProgress.key)
                .accessibilityValue("\(session.stepPercent)%")
        }
    }

    @ViewBuilder
    private var milestonesSection: some View {
        // Milestones (mirror cycle 90, PR #12): the trunk's
        // four TELEPORT_MILESTONES stages (Resolve /
        // Contact / Prepare / Arrive, thresholds 15 / 40 /
        // 65 / 90) with resolveTeleportMilestoneState state
        // descriptions + contrast-verified colours. Each
        // row is ONE combined VoiceOver stop ("Milestone
        // Resolve, In progress"). `reached` is the trunk's
        // rule (percent >= the stage's minPercent); the
        // error colour is the scheme error (the trunk's
        // errColor = cs.error).
        VStack(spacing: 8) {
            ForEach(Array(TeleportMilestones.all.enumerated()), id: \.element.key) { index, milestone in
                let state = AccessibleControlsDefaults.resolveTeleportMilestoneState(
                    milestoneIndex: index,
                    thresholds: TeleportMilestones.thresholds,
                    percent: session.stepPercent,
                    isFailed: session.phase == .failed
                )
                let stateLabel = TeleportMilestoneStateLabels
                    .localized(in: locale)
                    .label(for: state)
                let colors = AccessibleControlsDefaults.resolveTeleportMilestoneColors(
                    reached: session.stepPercent >= milestone.minPercent,
                    isFailed: session.phase == .failed,
                    surface: theme.scheme.surface,
                    surfaceVariant: theme.scheme.surfaceVariant,
                    onSurface: theme.scheme.onSurface,
                    onSurfaceVariant: theme.scheme.onSurfaceVariant,
                    primary: theme.scheme.primary,
                    error: theme.scheme.error,
                    outlineVariant: theme.scheme.outlineVariant
                )
                HStack {
                    Text(milestone.label)
                        .linkpointFont(.subheadline)
                    Spacer()
                    Text(stateLabel)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .background(colors.itemBackground.color, in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                .overlay {
                    RoundedRectangle(cornerRadius: theme.layout.cornerSmall).stroke(colors.borderColor.color, lineWidth: 1)
                }
                .foregroundStyle(colors.textTint.color)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.Shell.Ui.milestone.formatted(in: locale, ["v1": "\(milestone.label)", "v2": "\(stateLabel)"]))
            }
        }
        // Destination: the region once known, else the
    }

    @ViewBuilder
    private var destinationSection: some View {
        // starting destination (region / landmark / Home).
        // The region gets its own row when it differs from
        // the destination (a landmark teleport arriving in
        // its region).
        HStack {
            Text(L10n.Session.teleportDestination.key)
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(TeleportProgressLogic.destinationDisplay(for: session))
                .linkpointFont(.body)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.Shell.Ui.destination.formatted(in: locale, ["v1": "\(TeleportProgressLogic.destinationDisplay(for: session))"]))
        if let region = session.regionName, region != session.destination {
            HStack {
                Text(L10n.Shell.Teleport.region.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(region)
                    .linkpointFont(.body)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L10n.Shell.Ui.region.formatted(in: locale, ["v1": "\(region)"]))
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        // Status text from the core / shell mirror, and the
        // error when the attempt failed.
        if !session.statusText.isEmpty {
            Text(session.statusText)
                .linkpointFont(.body)
                .accessibilityLabel(L10n.Shell.Ui.status.formatted(in: locale, ["v1": "\(session.statusText)"]))
                // Mirror cycle 90 (PR #12): the status
                // text is a polite live region on the trunk.
                .linkpointPoliteStatus(session.statusText)
        }
        if let error = session.error {
            Text(error)
                .linkpointFont(.body)
                .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                .accessibilityLabel(L10n.Shell.Ui.error.formatted(in: locale, ["v1": "\(error)"]))
                // Mirror cycle 90 (PR #12): the error
                // banner is an assertive live region on
                // the trunk.
                .linkpointAssertiveAlert(error)
        }
    }

    @ViewBuilder
    private var elapsedSection: some View {
        // Elapsed time, ticking once a second. The end is
        // `completedAt` for a finished attempt, else now.
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            HStack {
                Text(L10n.Shell.Teleport.elapsed.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(TeleportProgressLogic.elapsedText(
                    from: session.startedAt,
                    to: session.completedAt ?? timeline.date
                ))
                .linkpointFont(.body, monospacedDigit: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L10n.Shell.Ui.elapsedTime.formatted(in: locale, ["v1": "\(TeleportProgressLogic.elapsedText(from: session.startedAt, to: session.completedAt ?? timeline.date))"]))
        }
    }

    @ViewBuilder
    private var debugSection: some View {
        #if DEBUG
            // Attempt id — debug display only, never a user
            // action. Unstamped (0) means the state came from
            // the core flow, which carries no epoch until the
            // base s236 port lands.
            if let attemptText = TeleportProgressLogic.attemptDebugText(for: session) {
                Text(attemptText)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(attemptText)
            }
        #endif
    }

    @ViewBuilder
    private var notConnectedSection: some View {
        if !isConnected && session.phase == .failed {
            Text(L10n.Shell.Teleport.notConnectedRetryWillFail.key)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L10n.Shell.Ui.notConnectedRetryWillFailImmediately.key)
        }
    }

    private var actionsBar: some View {
        VStack(spacing: 0) {
            Divider()
            // Actions: Retry only while FAILED (the cycle-17
            // gate); Cancel only while non-terminal; Dismiss
            // only once terminal.
            VStack(spacing: 10) {
                Button(L10n.Shell.Teleport.retryTeleport.key) {
                    onRetry()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .disabled(!TeleportProgressLogic.canRetry(session: session))
                .accessibilityLabel(L10n.Shell.Ui.retryTeleportTo.formatted(in: locale, ["v1": "\(TeleportProgressLogic.destinationDisplay(for: session))"]))
                Button(L10n.Common.cancel.key, role: .cancel) {
                    onCancel()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .disabled(!TeleportProgressLogic.canCancel(session: session))
                .accessibilityLabel(L10n.Shell.Ui.cancelTeleport.key)
                if TeleportProgressLogic.canDismiss(session: session) {
                    Button(L10n.Common.dismiss.key) {
                        onDismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(L10n.Shell.Ui.dismissTeleportProgress.key)
                }
            }
            .padding()
        }
        .background(theme.translucentBarStyle(reduceTransparency: reduceTransparency))
    }
}

/// Non-conflicting root/sheet overlay host for `TeleportProgressView`.
///
/// Using an overlay rather than a SwiftUI `.sheet` avoids iOS's
/// one-modal-at-a-time conflict so teleports initiated from inside
/// presented sheets (such as `TextModeView`, `MinimapView`, or
/// directory inspector sheets) surface immediately without dismissing
/// the presenter.
/// Teleport error recovery sheet (G-692-2): typed code title
/// and reason from the catalog, target exactly as dispatched,
/// attempt label from the second attempt, simulator reason
/// verbatim when present. Retry re-runs the pre-check;
/// client-offline offers reconnect; Home is absent into a
/// dead session; dismiss is shell-local.
struct TeleportRecoveryView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    let sheet: TeleportRecoverySheet
    let onRetry: () -> Void
    let onHome: () -> Void
    let onReconnect: () -> Void
    let onDismiss: () -> Void

    private var titleKey: L10nKey {
        switch sheet.code {
        case .regionOffline: return L10n.Teleport.recoveryRegionOfflineTitle
        case .regionFull: return L10n.Teleport.recoveryRegionFullTitle
        case .transferTimeout: return L10n.Teleport.recoveryTransferTimeoutTitle
        case .regionUnreachable: return L10n.Teleport.recoveryRegionUnreachableTitle
        case .clientOffline: return L10n.Teleport.recoveryClientOfflineTitle
        }
    }

    private var reasonKey: L10nKey {
        switch sheet.code {
        case .regionOffline: return L10n.Teleport.recoveryRegionOfflineReason
        case .regionFull: return L10n.Teleport.recoveryRegionFullReason
        case .transferTimeout: return L10n.Teleport.recoveryTransferTimeoutReason
        case .regionUnreachable: return L10n.Teleport.recoveryRegionUnreachableReason
        case .clientOffline: return L10n.Teleport.recoveryClientOfflineReason
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: sheet.code.iconName)
                    .foregroundStyle(theme.statusChromeColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    .accessibilityHidden(true)
                Text(titleKey.key)
                    .linkpointFont(.title2)
                Spacer()
                if let attemptLabel = sheet.attemptLabel {
                    Text(attemptLabel)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(sheet.targetText)
                .linkpointFont(.headline)
            if let simulatorReason = sheet.simulatorReason,
               !simulatorReason.isEmpty {
                Text(simulatorReason)
                    .linkpointFont(.body)
            } else {
                Text(reasonKey.key)
                    .linkpointFont(.body)
            }
            VStack(spacing: 10) {
                if sheet.code == .clientOffline {
                    Button(L10n.Settings.reconnectGrid.key) {
                        onReconnect()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("teleport-recovery-reconnect")
                } else {
                    Button(L10n.Common.retry.key) {
                        onRetry()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("teleport-recovery-retry")
                    Button(L10n.Teleport.teleportHome.key) {
                        onHome()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("teleport-recovery-home")
                }
                Button(L10n.Common.dismiss.key, role: .cancel) {
                    onDismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("teleport-recovery-dismiss")
            }
        }
        .padding()
        .accessibilityElement(children: .contain)
    }
}

struct TeleportProgressOverlayModifier: ViewModifier {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(NavigationCoordinator.self) private var navigation
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.linkpointReduceMotion) private var linkpointReduceMotion
    @Environment(\.linkpointTheme) private var theme

    private var isConnected: Bool {
        if case .connected = lifecycleStore.state { return true }
        return false
    }

    func body(content: Content) -> some View {
        ZStack {
            content
            if let recoverySheet = teleportStore.teleportRecovery.sheet {
                theme.scheme.scrim.color.opacity(0.45)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                TeleportRecoveryView(
                    sheet: recoverySheet,
                    onRetry: { teleportStore.retryTeleportRecovery() },
                    onHome: { teleportStore.teleportHomeFromRecovery() },
                    onReconnect: {
                        teleportStore.dismissTeleportRecovery()
                        navigation.cancelTeleport()
                        lifecycleStore.reconnectSession()
                    },
                    onDismiss: { teleportStore.dismissTeleportRecovery() }
                )
                .background(.background)
                .frame(maxWidth: 500)
                .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerLarge, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 18, x: 0, y: 8)
                .padding()
                .zIndex(101)
            } else if let teleportSession = navigation.teleportSession {
                theme.scheme.scrim.color.opacity(0.45)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                TeleportProgressView(
                    session: teleportSession,
                    isConnected: isConnected,
                    onRetry: { navigation.retryTeleport() },
                    onCancel: { navigation.cancelTeleport() },
                    onDismiss: { navigation.cancelTeleport() }
                )
                .frame(maxWidth: 500, maxHeight: 580)
                .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerLarge, style: .continuous))
                .shadow(color: .black.opacity(0.28), radius: 18, x: 0, y: 8)
                .padding()
                .transition(
                    AccessibilityMotion.overlayTransition(
                        inApp: linkpointReduceMotion,
                        system: systemReduceMotion
                    )
                )
                .zIndex(100)
            }
        }
        .animation(
            AccessibilityMotion.overlayAnimation(
                inApp: linkpointReduceMotion,
                system: systemReduceMotion
            ),
            value: navigation.teleportSession != nil || teleportStore.teleportRecovery.sheet != nil
        )
    }
}

extension View {
    /// Mounts the non-conflicting `TeleportProgressView` overlay above
    /// this view whenever `NavigationCoordinator.teleportSession` is active.
    func teleportProgressOverlay() -> some View {
        modifier(TeleportProgressOverlayModifier())
    }
}
