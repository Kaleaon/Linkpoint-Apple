// Linkpoint for iOS — Picture-in-Picture for the 3D World
// viewport (mirror cycle 513).
// Swift translation of Android PR #390 (merge 671b9b4e, head
// 27a88e77, base 2969e570, 21 files +770/-71, read exactly via
// PAT route): opt-in PiP, PictureInPicturePolicy eligibility,
// chrome-free viewport, AgentPause suppression while PiP is
// visible, 30 FPS / 0.50-0.65x render caps, worn-HUD pause,
// settings toggle (default off).
// Credited: cycle-426 BackgroundSessionPolicy + cycle-507
// DisconnectOrderingPolicy (finite background time, strict iOS
// lifecycle). No prior iOS PiP surface existed.
// iOS parameters (translation, never Android/macOS copy):
// Swift/SwiftUI, Filament Metal, iosArm64/iosSimulatorArm64
// XCFramework; touch, single-window, safe areas owned by the
// shell, strict lifecycle/entitlements. AVKit PiP on iOS has
// NO custom RemoteAction buttons and cannot host a bare Metal
// view: it needs an AVPlayerLayer or (iOS 15+) an
// AVSampleBufferDisplayLayer content source. That pipeline is
// NOT present yet, so eligibility carries an explicit
// hasSampleBufferSource gate (shell passes false until the
// sample-buffer feed lands) — labelled, not faked. The system
// owns the PiP window, its restore/close controls, and touch;
// the app supplies frames and stops input/movement on entry.
// Pure value types only. UNVERIFIED-ON-APPLE: no Xcode here,
// Appetize owed.
import Foundation

enum PictureInPicturePolicy {
    // Android constants, exact.
    static let aspectRatioNumerator = 16
    static let aspectRatioDenominator = 9
    static let targetFps = 30
    static let minRenderScale: Double = 0.50
    static let maxRenderScale: Double = 0.65
    static let settingKey = "picture_in_picture_enabled"
    static let settingDefaultEnabled = false
    static let toggleTestTag = "settings_pip_mode_toggle"
    static let minTouchTargetPt: Double = 44

    enum ConnectionState: Equatable {
        case disconnected, connecting, connected, reconnecting, loggingOut
    }

    /// Typed tab (Android passes a String and compares
    /// case-insensitively — fragile, not copied).
    enum AppTab: Equatable {
        case world, chat, im, map, more
    }

    /// PiP only when opted in, device-supported, a sample-buffer
    /// source exists, connected/reconnecting, on the World tab.
    static func isEligible(
        connectionState: ConnectionState,
        activeTab: AppTab,
        settingEnabled: Bool,
        deviceSupported: Bool,
        hasSampleBufferSource: Bool
    ) -> Bool {
        guard deviceSupported, settingEnabled, hasSampleBufferSource else { return false }
        guard connectionState == .connected || connectionState == .reconnecting else { return false }
        return activeTab == .world
    }

    /// AVPictureInPictureController.canStartWhenEnteringBackground
    /// / canStartAutomaticallyFromInline both mirror eligibility;
    /// never arm auto-start while ineligible.
    static func autoStartArmed(eligible: Bool) -> Bool { eligible }

    /// Preferred PiP content size at a given width (16:9 exact).
    static func preferredContentHeight(forWidth width: Double) -> Double {
        guard width > 0 else { return 0 }
        return width * Double(aspectRatioDenominator) / Double(aspectRatioNumerator)
    }

    enum ScenePhase: Equatable {
        case active, inactive, background
    }

    /// Keep rendering while the scene is active, or while the
    /// system PiP window is visible even though the scene is
    /// backgrounded (Android STARTED+PiP analogue). Inactive
    /// without PiP (transition/app-switcher) pauses: iOS may
    /// snapshot and suspend from there.
    static func shouldRenderViewport(
        isActiveTab: Bool,
        scenePhase: ScenePhase,
        isInPictureInPicture: Bool
    ) -> Bool {
        isActiveTab && (scenePhase == .active || isInPictureInPicture)
    }

    /// Chrome-free while in PiP: no nav, banners, dialogs,
    /// toasts, or HUD overlays over the viewport (Android Root
    /// suppression set). Dialog state is retained, not dropped,
    /// and re-presents on restore.
    struct ChromePlan: Equatable {
        let showNavigation: Bool
        let showBannersAndToasts: Bool
        let presentDialogs: Bool
        let showHudOverlays: Bool
        let retainPendingDialogs: Bool
    }

    static func chromePlan(isInPictureInPicture: Bool) -> ChromePlan {
        ChromePlan(
            showNavigation: !isInPictureInPicture,
            showBannersAndToasts: !isInPictureInPicture,
            presentDialogs: !isInPictureInPicture,
            showHudOverlays: !isInPictureInPicture,
            retainPendingDialogs: true
        )
    }

    /// Render caps while in PiP (Android WorldRenderOptimization
    /// PiP profile + AdaptiveVSync 30 FPS cap, exact values).
    /// PiP caps compose with, never loosen, thermal/battery caps:
    /// the shell takes the minimum scale / fps of all profiles.
    struct RenderCaps: Equatable {
        let targetFps: Int
        let minScale: Double
        let maxScale: Double
        let highQualityUpscaling: Bool
        let capOptionalPostFx: Bool
        let pauseWornHud: Bool
        let inputEnabled: Bool
    }

    static func renderCaps(isInPictureInPicture: Bool) -> RenderCaps? {
        guard isInPictureInPicture else { return nil }
        return RenderCaps(
            targetFps: targetFps,
            minScale: minRenderScale,
            maxScale: maxRenderScale,
            highQualityUpscaling: false,
            capOptionalPostFx: true,
            pauseWornHud: true,
            inputEnabled: false
        )
    }

    static func composedMaxScale(pipMax: Double?, otherMax: Double) -> Double {
        guard let pipMax else { return otherMax }
        return min(pipMax, otherMax)
    }

    /// Foreground / AgentPause suppression (Android
    /// SessionLifecycleTracker): app counts as foreground while
    /// any scene is visible OR PiP is visible, so AgentPause
    /// throttling is skipped until PiP closes and no scene
    /// remains. Transitions fire exactly once per change.
    struct ForegroundTracker: Equatable {
        private(set) var visibleSceneCount: Int = 0
        private(set) var inPictureInPicture: Bool = false
        private(set) var appInForeground: Bool = false

        init(initialVisibleCount: Int = 0) {
            visibleSceneCount = max(0, initialVisibleCount)
            appInForeground = visibleSceneCount > 0
        }

        private mutating func recompute() -> Bool? {
            let next = visibleSceneCount > 0 || inPictureInPicture
            guard next != appInForeground else { return nil }
            appInForeground = next
            return next
        }

        mutating func sceneBecameVisible() -> Bool? {
            visibleSceneCount += 1
            return recompute()
        }

        mutating func sceneBecameHidden() -> Bool? {
            visibleSceneCount = max(0, visibleSceneCount - 1)
            return recompute()
        }

        mutating func setPictureInPicture(_ inPip: Bool) -> Bool? {
            inPictureInPicture = inPip
            return recompute()
        }

        /// AgentPause may only be sent when truly backgrounded.
        var agentPauseAllowed: Bool { !appInForeground }
    }

    enum SessionAction: Equatable {
        case none
        case entered(haltMovement: Bool, clearHeldInput: Bool)
        case exited(restoreChrome: Bool)
        case stopPictureInPicture
    }

    /// Entry/exit state machine. Movement halt + held-input
    /// clear fire exactly once per entry (Android re-halts on
    /// every lifecycle sync while in PiP — not copied). If
    /// eligibility is lost while PiP is up (disconnect, tab
    /// change, setting off), the shell must stop PiP (Android
    /// only disarms auto-enter and leaves a stale PiP running —
    /// not copied).
    struct Session: Equatable {
        private(set) var isInPictureInPicture: Bool = false
        private(set) var generation: Int = 0
        private(set) var haltMovementCount: Int = 0

        mutating func didStart() -> SessionAction {
            guard !isInPictureInPicture else { return .none }
            isInPictureInPicture = true
            generation += 1
            haltMovementCount += 1
            return .entered(haltMovement: true, clearHeldInput: true)
        }

        mutating func didStop() -> SessionAction {
            guard isInPictureInPicture else { return .none }
            isInPictureInPicture = false
            return .exited(restoreChrome: true)
        }

        func eligibilityChanged(eligible: Bool) -> SessionAction {
            (isInPictureInPicture && !eligible) ? .stopPictureInPicture : .none
        }
    }

    /// iOS PiP controls are system-owned: restore + close only.
    /// Android's Voice Mute / Full Screen RemoteActions have no
    /// AVKit equivalent — mute stays in-app / system audio
    /// routes, never a faked PiP button. Labels kept for the
    /// settings/help copy that explains this.
    struct ControlPlan: Equatable {
        let systemRestoreAvailable: Bool
        let systemCloseAvailable: Bool
        let customMuteActionAvailable: Bool
        let muteLabel: String
        let unmuteLabel: String
        let fullscreenLabel: String
    }

    static func controlPlan(voiceMuted: Bool) -> ControlPlan {
        ControlPlan(
            systemRestoreAvailable: true,
            systemCloseAvailable: true,
            customMuteActionAvailable: false,
            muteLabel: voiceMuted ? "Unmute voice" : "Mute voice",
            unmuteLabel: "Unmute voice",
            fullscreenLabel: "Full screen"
        )
    }

    struct ToggleRow: Equatable {
        let key: String
        let title: String
        let summaryOn: String
        let summaryOff: String
        let testTag: String
    }

    static let toggleRow = ToggleRow(
        key: settingKey,
        title: "Picture-in-Picture Mode",
        summaryOn: "Active — leaving the 3D World tab shrinks the live viewport into a floating 30 FPS Picture-in-Picture window",
        summaryOff: "Off — leaving Linkpoint backgrounds the app without opening a floating Picture-in-Picture window",
        testTag: toggleTestTag
    )
}

// Mirror cycle 816 (iOS), session 1639 — Android e2a1a1ba:
// announce PiP enter/exit politely to VoiceOver (WCAG 2.2
// SC 4.1.3), transition-only, initial observation silent,
// 2 keys x11. iOS parameters: single-window touch shell;
// system owns the PiP window, so the announcement posts
// through LinkpointAccessibilityAnnouncer.announcePolite
// when Session transitions fire — never a fake live-region
// view, never focus theft. Labels resolve in the in-app
// locale at transition time. UNVERIFIED-ON-APPLE.

/// Localized VoiceOver announcements for PiP transitions
/// (Android `pip_announcement_entered` / `_exited`).
public struct PictureInPictureAnnouncementLabels: Equatable, Sendable {
    public var entered: String
    public var exited: String

    public static let english = PictureInPictureAnnouncementLabels(
        entered: "Entered picture-in-picture",
        exited: "Exited picture-in-picture"
    )

    /// Resolve both announcements in `locale` from the catalog
    /// via typed L10n.Shell.Pip keys.
    public static func localized(
        in locale: Locale
    ) -> PictureInPictureAnnouncementLabels {
        PictureInPictureAnnouncementLabels(
            entered: L10n.Shell.Pip.announcementEntered
                .localized(in: locale),
            exited: L10n.Shell.Pip.announcementExited
                .localized(in: locale)
        )
    }

    /// Announcement for a transition; blank/raw-key values
    /// degrade to the English text rather than speaking a key.
    public func announcement(enteredPiP: Bool) -> String {
        let raw = enteredPiP ? entered : exited
        let fallback = enteredPiP
            ? Self.english.entered : Self.english.exited
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.pip.")
            || trimmed.hasPrefix("pip_announcement")
        {
            return fallback
        }
        return raw
    }
}

/// Transition-only announcement gate (Android Root.kt contract):
/// the initial observation is not a transition and stays
/// silent; each later flip announces exactly once; repeated
/// observations of the same state stay silent. State is
/// in-memory only, so relaunch/rotation re-entry is silent,
/// matching Android's non-saveable remember.
public struct PictureInPictureAnnouncementTracker: Equatable {
    private var previous: Bool?

    public init() {
        previous = nil
    }

    /// Observe the current PiP state; returns the announcement
    /// to post politely, or nil when silent.
    public mutating func observe(
        isInPictureInPicture: Bool,
        labels: PictureInPictureAnnouncementLabels
    ) -> String? {
        defer { previous = isInPictureInPicture }
        guard let previous, previous != isInPictureInPicture else {
            return nil
        }
        return labels.announcement(
            enteredPiP: isInPictureInPicture
        )
    }

    /// Forget the observed state (logout / session teardown),
    /// so the next observation is again a silent initial.
    public mutating func reset() {
        previous = nil
    }
}
