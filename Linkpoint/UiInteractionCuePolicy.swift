// Linkpoint for iOS — UI interaction audio-cue policy
// (mirror cycle 667).
//
// Origin: Android 57b49fe2..228613a3, PR #1083 core commit
// f7185b45 "Fix drawer close, mute, and control UI audio cues"
// (NotificationCenterUi / PhototoolsDrawer / PlacesDrawer /
// PostDisconnectChatSheet / QuickPrefsDrawer / SoundScreen /
// WorldScreen / AccessibleControls + DrawerMuteAndControlCues
// compose test). AudioSettings semantics at 228613a3:
// `effectiveUiOn = uiSoundsOn` (master mute deliberately does
// NOT silence UI cues, so the mute toggle itself stays audible)
// and `effectiveUiInteractionOn = effectiveUiOn &&
// uiInteractionSoundsOn`, both toggles defaulting on.
//
// Gap at b41367ab: iOS `SoundAudioSettings` has no UI-sound
// toggles at all and no cue vocabulary, so a SwiftUI wiring
// would re-decide every rule Android just pinned — and get the
// inverted mute cue and the drawer-close double cue wrong.
//
// iOS translation (own parameters, never an Android copy):
// - Pure Foundation policy over `SoundAudioSettings`; the
//   SwiftUI call sites (notification bell, drawer close,
//   quick-prefs rows, zen toggle) and the AVAudio cue player
//   are the wiring follow-up, not claimed here. Touch targets
//   stay the shell's 44 pt minimum; this file decides only
//   WHICH cue (if any) an interaction emits.
// - Drawer close is exactly one `.drawerClose` and zero
//   `.buttonTap`, whichever layer owns playback — Android's
//   `playCloseSound = false` on Phototools / Places /
//   QuickPrefs exists because the container already plays the
//   close cue and the close button added a tap on top.
// - Master mute is an inverted toggle cue: muting emits the
//   falling `.toggleOff`, unmuting the rising `.toggleOn`
//   (Android `invertAudioCue` / `performToggle(!nextMuted)`).
// - Selection and tab cues fire only on an actual change:
//   re-tapping the selected notification filter or the current
//   post-disconnect tab is silent.

import Foundation

/// Semantic UI interaction cues, mirroring Android's
/// `UiInteractionSound` cases used by PR #1083.
enum UiInteractionCue: Equatable {
    case buttonTap
    case selectionTick
    case tabSwitch
    case toggleOn
    case toggleOff
    case drawerOpen
    case drawerClose
}

/// Synthesized tone for one cue (mirror cycle 668 wiring):
/// a short sine glide from `startHz` to `endHz`. Rising
/// glides read as on/open, falling as off/close, matching
/// the toggle direction rules above. Pure data so the
/// AVAudio player stays a dumb renderer and the mapping is
/// XCTest-covered in `LinkpointCore`.
struct UiInteractionCueTone: Equatable {
    let startHz: Double
    let endHz: Double
    let durationMs: Int
}

/// Which layer plays the drawer-close cue. Either way the
/// emitted sequence is identical: one close, no tap.
enum DrawerCloseCueOwner: Equatable {
    case container
    case drawer
}

enum UiInteractionCuePolicy {
    /// Master gate: interaction cues sound only when UI sounds
    /// and interaction sounds are both on. Master mute is not
    /// part of the gate (see header).
    static func isEnabled(
        settings: SoundAudioSettings
    ) -> Bool {
        settings.effectiveUiInteractionOn
    }

    /// The QuickPrefs interaction-cues row is editable only
    /// while UI sounds are on (Android `enabled = effectiveUiOn`).
    static func interactionRowEnabled(
        settings: SoundAudioSettings
    ) -> Bool {
        settings.effectiveUiOn
    }

    /// Apply the master gate to a resolved cue.
    static func gated(
        _ cue: UiInteractionCue?,
        settings: SoundAudioSettings
    ) -> UiInteractionCue? {
        guard isEnabled(settings: settings) else {
            return nil
        }
        return cue
    }

    /// Toggle cue for a switch moving to `next`; `invert`
    /// flips the direction for negative-sense switches.
    static func toggleCue(
        next: Bool,
        invert: Bool = false
    ) -> UiInteractionCue {
        let rising = invert ? !next : next
        return rising ? .toggleOn : .toggleOff
    }

    /// Master-mute cue: muting falls, unmuting rises.
    static func masterMuteCue(
        nextMuted: Bool
    ) -> UiInteractionCue {
        toggleCue(
            next: nextMuted,
            invert: true
        )
    }

    /// Notification-filter selection tick, only on change.
    static func selectionCue(
        changed: Bool
    ) -> UiInteractionCue? {
        changed ? .selectionTick : nil
    }

    /// Post-disconnect tab switch, only when the tapped tab
    /// was not already selected.
    static func tabCue(
        wasSelected: Bool
    ) -> UiInteractionCue? {
        wasSelected ? nil : .tabSwitch
    }

    /// Drawer-close sequence: exactly one `.drawerClose`,
    /// zero `.buttonTap`, regardless of the owning layer.
    static func drawerCloseCues(
        owner: DrawerCloseCueOwner
    ) -> [UiInteractionCue] {
        _ = owner
        return [.drawerClose]
    }

    /// Tone per cue: taps/ticks are short and flat, toggles
    /// and drawer cues glide in their semantic direction.
    static func tone(
        for cue: UiInteractionCue
    ) -> UiInteractionCueTone {
        switch cue {
        case .buttonTap:
            return UiInteractionCueTone(
                startHz: 880, endHz: 880, durationMs: 45
            )
        case .selectionTick:
            return UiInteractionCueTone(
                startHz: 1320, endHz: 1320, durationMs: 35
            )
        case .tabSwitch:
            return UiInteractionCueTone(
                startHz: 990, endHz: 1320, durationMs: 70
            )
        case .toggleOn:
            return UiInteractionCueTone(
                startHz: 660, endHz: 990, durationMs: 90
            )
        case .toggleOff:
            return UiInteractionCueTone(
                startHz: 990, endHz: 660, durationMs: 90
            )
        case .drawerOpen:
            return UiInteractionCueTone(
                startHz: 523, endHz: 784, durationMs: 110
            )
        case .drawerClose:
            return UiInteractionCueTone(
                startHz: 784, endHz: 523, durationMs: 110
            )
        }
    }
}

/// iOS scene phase, mirrored as a pure value so the
/// lifecycle decision below stays Foundation-only and
/// testable without SwiftUI. The app shell maps
/// `ScenePhase` onto this at the call site.
enum UiSoundScenePhase: Equatable {
    case active
    case inactive
    case background
}

/// When pooled UI-sound effects must fall silent
/// (mirror cycle 742, queued scenePhase stopAll wiring).
///
/// iOS parameters, translated — never copied from a
/// desktop shell: the single-window app is suspended
/// shortly after `.background`, so a cue left playing
/// would finish behind another app or be cut mid-tone
/// by suspension; backgrounding stops every pooled
/// effect. `.inactive` is transient on iOS (Control
/// Centre, notification shade, app-switcher peek,
/// incoming-call banner) and the user is still looking
/// at the app, so it never silences a cue. Disconnect /
/// logout also stops effects: chat/offer cues belong to
/// the signed-in session and must not sound over the
/// login screen. Cooldown state deliberately survives
/// the stop (the gate lives in the player), so returning
/// to the foreground cannot replay a burst.
enum UiSoundLifecyclePolicy {
    static func shouldStopEffects(
        on phase: UiSoundScenePhase
    ) -> Bool {
        phase == .background
    }

    static func shouldStopEffectsOnDisconnect() -> Bool {
        true
    }
}

/// Stop already-sounding UI audio when a settings
/// change disables it or drops it to inaudible
/// (mirror cycle 1086; Android 5e3ef552
/// `LocalUiSounds.onSettingsChanged`, wired from its
/// settings-apply and backup-restore hosts).
///
/// Android semantics verbatim: stop when
/// `!effectiveUiOn || effectiveUiVolume <=
/// MIN_AUDIBLE_VOLUME` (0.001f, boundary included).
/// Master mute is NOT a stop trigger --
/// `effectiveUiOn` deliberately excludes it so the
/// mute toggle cue itself stays audible (c667) --
/// and turning interaction cues off alone does not
/// stop event cues either. Re-enabling never
/// restarts anything; it only re-arms future cues.
/// iOS translation: `effectiveUiGain` is the clamped
/// `effectiveUiVolume` analog (non-finite volume
/// falls back to the 0.7 default in `clamped()`, so
/// garbage never silences a sounding cue), and the
/// stop itself is the existing c742 `stopEffects()`
/// (pooled event cues + sounding interaction tone;
/// cooldown state survives, so re-enable cannot
/// replay a burst).
enum UiSoundSettingsChangePolicy {
    /// Android `MIN_AUDIBLE_VOLUME`.
    static let minAudibleVolume: Float = 0.001

    static func shouldStopEffects(
        settings: SoundAudioSettings
    ) -> Bool {
        !settings.effectiveUiOn
            || settings.effectiveUiGain <= minAudibleVolume
    }
}

/// How a modal presentation is ending (session 1847,
/// landing mirror cycle 980's staged policy; Android
/// 733d16bd modal close audio over its
/// ModalTransitionAudioController). The source decides
/// which gate applies.
enum ModalCloseAudioSource: Equatable {
    /// Swipe-to-dismiss, backdrop tap, menu dismiss.
    case userDismissal
    /// Close button nested inside the sheet content.
    case nestedCloseButton
    /// Explicit header/toolbar close action.
    case explicitHeaderClose
    /// Store cleared the binding; nobody dismissed it.
    case programmaticRemoval
}

/// Pure once-only open/close cue state for one modal
/// presentation (Android controller semantics verbatim):
/// open at most once and only when enabled (menu/popover
/// hosts pass `autoEmitOpen: false`, their anchor already
/// sounded); user/nested dismissal emits `.drawerClose`
/// at most once, only when enabled AND `canDismiss`;
/// an explicit header close emits even when backdrop
/// dismissal is guarded; programmatic removal never
/// emits; a refused emission does not consume the slot,
/// so re-enabling later in the same presentation can
/// still sound. Host ordering: emit BEFORE the dismiss
/// callback so teardown cannot cut the cue off.
/// Wired: SheetChromeModifier's toolbar dismiss
/// button (`.explicitHeaderClose`, s1847), popover
/// hosts (s1848), and swipe/backdrop dismissal via
/// `SheetSwipeBackdropCloseAttribution` (s1850, c982
/// stage): non-swipe endings mark themselves before
/// dismissal, an unmarked disappearance of the
/// current generation is attributed to the user.
/// Menu (non-popover) hosts remain owed.
/// Which presentation host a modal surface lives in,
/// for open-cue purposes (c981). iOS parameters: a
/// single-window modal sheet is a presentation entry;
/// a docked panel or embedded stack is not, and a
/// menu/popover already sounded at its anchor.
enum ModalOpenAudioHost: Equatable {
    case modalSheet
    case dockedPanel
    case embeddedNavigationStack
    case menuPopover
}

struct ModalTransitionCloseAudioPolicy: Equatable {
    var enabled: Bool
    var canDismiss: Bool
    private(set) var openCueEmitted: Bool
    private(set) var closeCueEmitted: Bool

    init(
        enabled: Bool = true,
        canDismiss: Bool = true,
        openCueEmitted: Bool = false
    ) {
        self.enabled = enabled
        self.canDismiss = canDismiss
        self.openCueEmitted = openCueEmitted
        self.closeCueEmitted = false
    }

    /// While true, nested close buttons suppress their
    /// default button-tap cue: the close cue replaces it.
    var suppressesNestedTapCue: Bool { enabled }

    /// Open cue for a presentation host (c981): only a
    /// true modal sheet sounds on entry. Docked panels,
    /// embedded navigation stacks and menu/popover hosts
    /// (whose open already sounded at the anchor tap)
    /// stay silent and do not consume the open slot.
    mutating func openCues(
        host: ModalOpenAudioHost
    ) -> [UiInteractionCue] {
        openCues(autoEmitOpen: host == .modalSheet)
    }

    /// Open cue for presentation entry. Menu/popover hosts
    /// pass `autoEmitOpen: false`; sheets pass true.
    mutating func openCues(autoEmitOpen: Bool) -> [UiInteractionCue] {
        guard autoEmitOpen, enabled, !openCueEmitted else {
            return []
        }
        openCueEmitted = true
        return [.drawerOpen]
    }

    /// Close cue for the given ending source; play the
    /// returned cues BEFORE the host dismiss callback.
    mutating func closeCues(
        source: ModalCloseAudioSource
    ) -> [UiInteractionCue] {
        switch source {
        case .programmaticRemoval:
            return []
        case .userDismissal, .nestedCloseButton:
            guard enabled, canDismiss, !closeCueEmitted else {
                return []
            }
        case .explicitHeaderClose:
            guard enabled, !closeCueEmitted else {
                return []
            }
        }
        closeCueEmitted = true
        return [.drawerClose]
    }

    /// Popover presentation transition (s1848): the
    /// close half of the c981 menu/popover host. A
    /// popover's open already sounded at its anchor
    /// tap, so opening is silent and only re-arms the
    /// close slot; a presented-to-dismissed transition
    /// sounds `.drawerClose` exactly once. Hosts using
    /// this must close only by user action (outside
    /// tap, anchor toggle, in-popover dismissal) --
    /// a programmatic binding write would be
    /// indistinguishable here, same limit as sheet
    /// swipe/backdrop. Disabled stays silent and
    /// does not consume the slot.
    mutating func popoverPresentationCues(
        wasPresented: Bool,
        isPresented: Bool
    ) -> [UiInteractionCue] {
        if !wasPresented && isPresented {
            closeCueEmitted = false
            return []
        }
        guard wasPresented, !isPresented else {
            return []
        }
        return closeCues(source: .userDismissal)
    }

    /// New presentation lifecycle: both slots re-arm.
    mutating func reset() {
        openCueEmitted = false
        closeCueEmitted = false
    }
}

/// How a sheet ending that is NOT swipe/backdrop
/// identifies itself before dismissal (c stage).
enum SheetDismissalMarker: Equatable {
    /// Header/toolbar close; cue already emitted via
    /// closeCues(source: .explicitHeaderClose).
    case explicitHeaderClose
    /// Close button inside the sheet content; cue
    /// already emitted via .nestedCloseButton.
    case nestedCloseButton
    /// Store/host cleared the binding; must stay silent.
    case programmaticRemoval
}

/// Pure attribution state for one sheet host (c).
struct SheetSwipeBackdropCloseAttribution: Equatable {
    /// Current presentation generation; 0 = never
    /// presented (docked/embedded/preview hosts stay
    /// here and can never attribute a swipe).
    private(set) var generation: Int = 0
    private(set) var pendingMarker: SheetDismissalMarker?
    private(set) var swipeCloseEmitted: Bool = false

    /// Sheet appeared as a modal presentation: new
    /// generation, prior marker/slot discarded.
    /// Returns the generation the host stamps on its
    /// marker/disappearance calls for this presentation.
    mutating func beginPresentation() -> Int {
        generation += 1
        pendingMarker = nil
        swipeCloseEmitted = false
        return generation
    }

    /// Record a non-swipe ending before dismissing.
    /// First marker of the generation wins (the ending
    /// that started dismissal owns it); stale-generation
    /// marks are inert. Returns whether it recorded.
    @discardableResult
    mutating func mark(
        _ marker: SheetDismissalMarker,
        generation markedGeneration: Int
    ) -> Bool {
        guard markedGeneration == generation, generation > 0,
            pendingMarker == nil
        else {
            return false
        }
        pendingMarker = marker
        return true
    }

    /// Sheet disappeared. Unmarked + current generation
    /// = swipe/backdrop user dismissal: sound
    /// .drawerClose once, under the same gates as
    /// closeCues(source: .userDismissal) -- enabled AND
    /// canDismiss (a guarded sheet cannot be swiped, so
    /// an unmarked disappearance while guarded is not
    /// attributed to the user). Marked endings already
    /// sounded or must stay silent: no second cue.
    /// Refusals do not consume the slot, matching
    /// ModalTransitionCloseAudioPolicy semantics.
    mutating func disappearanceCues(
        generation disappearedGeneration: Int,
        enabled: Bool,
        canDismiss: Bool
    ) -> [UiInteractionCue] {
        guard disappearedGeneration == generation,
            generation > 0,
            pendingMarker == nil,
            enabled, canDismiss, !swipeCloseEmitted
        else {
            return []
        }
        swipeCloseEmitted = true
        return [.drawerClose]
    }
}

// Session 1936: bounded cold-start cue replay
// (Android c1b33db6). When the system-audio policy
// cache is still cold at cue time, Android no longer
// drops the cue outright: if the app is foreground,
// no voice is active, nothing higher than media
// holds focus, and the volume is audible, the cue is
// deferred in a single slot and replayed once the
// cache warms -- but only inside a 350 ms window and
// only if voice/ringtone focus has not activated in
// the meantime (a monotonic focus revision cancels
// the waiter immediately). A newer cue replaces the
// slot; a cue that plays immediately cancels any
// deferred one; a non-bypass stop keeps only a
// bypass-DND effect. The policy cache itself is
// observer-owned: backgrounding no longer
// invalidates it, so an active background observer
// keeps it warm (host wiring owed on iOS -- there
// is no policy-cache observer here yet, and none is
// invented). UNVERIFIED-ON-APPLE.

enum UiAudioColdStartCuePolicy {
    /// Android DEFAULT_COLD_START_REPLAY_WINDOW_MS.
    static let replayWindowMs: Int64 = 350
    /// Android UiAudioPolicyCoordinator.MIN_VOLUME.
    static let minVolume: Float = 0.001

    /// Android `canDeferWhilePolicyCold`, exact gate
    /// order. Non-finite volume never defers (iOS
    /// sanitisation; Android compares NaN false).
    static func canDeferWhilePolicyCold(
        cacheWarm: Bool,
        volume: Float,
        isForeground: Bool,
        voiceActive: Bool,
        higherThanMediaFocus: Bool
    ) -> Bool {
        if cacheWarm { return false }
        if !volume.isFinite || volume <= minVolume {
            return false
        }
        if !isForeground { return false }
        if voiceActive { return false }
        if higherThanMediaFocus { return false }
        return true
    }

    /// Cache invalidation is observer-owned: only
    /// stopping the observer clears it; a background
    /// transition alone never does.
    static func shouldInvalidatePolicyCache(
        observerStopping: Bool
    ) -> Bool {
        observerStopping
    }
}

/// Single deferred-cue slot with Android token
/// semantics. The host owns the payload (effect or
/// interaction cue), the timer, and the replay call;
/// this owns replace/cancel/expire decisions.
struct ColdStartCueSlot<Payload> {
    private(set) var token: Int64 = 0
    private(set) var pending: Payload?
    private(set) var startFocusRevision: Int64 = 0

    /// Schedule (or replace) the deferred cue.
    /// Returns the token the host stamps on its
    /// waiter; a replaced cue's token goes stale.
    mutating func schedule(
        _ payload: Payload,
        focusRevision: Int64
    ) -> Int64 {
        token += 1
        pending = payload
        startFocusRevision = focusRevision
        return token
    }

    /// Resolve a waiter wake-up. Returns the payload
    /// exactly once when the cache warmed inside the
    /// window with no voice/ringtone activation;
    /// consumes the slot on focus change or expiry;
    /// keeps waiting (nil, slot intact) while cold
    /// inside the window. Stale tokens are inert.
    mutating func resolve(
        token waiterToken: Int64,
        cacheWarm: Bool,
        focusRevision: Int64,
        elapsedMs: Int64
    ) -> Payload? {
        guard waiterToken == token, pending != nil
        else { return nil }
        if focusRevision != startFocusRevision
            || elapsedMs
                >= UiAudioColdStartCuePolicy
                    .replayWindowMs {
            pending = nil
            return nil
        }
        guard cacheWarm else { return nil }
        let payload = pending
        pending = nil
        return payload
    }

    /// Immediate play / stop / release: cancel the
    /// deferred cue. Token advances only when a cue
    /// was actually pending (Android parity), so an
    /// idle cancel cannot stale a future waiter.
    mutating func cancel() {
        if pending != nil {
            token += 1
            pending = nil
        }
    }

    /// Non-bypass stop: a bypass-DND effect survives,
    /// everything else is cancelled.
    mutating func cancelUnlessBypass(
        isBypass: (Payload) -> Bool
    ) {
        guard let payload = pending,
            !isBypass(payload)
        else { return }
        cancel()
    }
}
