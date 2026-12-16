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
}
