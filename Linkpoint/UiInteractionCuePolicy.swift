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
