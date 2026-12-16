# Mirror cycle 668 — iOS leg

Origin: Apple `39597f27..08918c75` is s1385's own
dispatcher-remainder CI fix (ungate `AppContentDispatcherView`
+ `SocialChatStore` apply verbs + `AdaptiveSplitCockpitPaneView`
from UIKit to `!SWIFT_PACKAGE`, 3 files +18/-2) — Apple-internal
conformance, nothing to mirror. The macOS dispatcher remainder
from G-666-1 is therefore already landed; this leg took the
queued G-667-1 wiring instead.

## G-667-1 verdicts

`39597f27`: Lint 49814935659 + Swift Lint & Format 49814935498
SUCCESS; Appetize 49814935633 cancelled/superseded by `08918c75`.
`08918c75`: Lint 49817875153 + Swift Lint & Format 49817874897
SUCCESS; Appetize 49817874928 in progress at leg time
(visionOS job failure known non-blocking; macOS / iphoneos /
simulator jobs running — macOS past the dispatcher layer is
the owed proof, G-668-1).

## Wiring landed (iOS parameters)

- `UiInteractionCuePolicy.tone(for:)` + `UiInteractionCueTone`:
  pure tone table (taps/ticks flat and short; toggle/drawer
  glides rise for on/open, fall for off/close), XCTest-covered.
- New app-target `UiInteractionCuePlayer`: AVAudioEngine
  synthesized sine glides, no bundled assets, silent on any
  engine failure; excluded from `LinkpointCore` in
  Package.swift like `ParcelAudioPlayerController`.
- `SoundSettingsView`: master-mute toggle now emits the gated
  inverted cue (muting falls, unmuting rises, master mute
  never gates it); UI-sounds and UI-interaction-sounds rows
  added, the interaction row enabled only while
  `effectiveUiOn` (Android QuickPrefs rule). `VoiceStore`
  gains the two setters. Reachability allowlist/baseline
  entries for the policy removed — it has live callers now.

Honest line: notification-bell / drawer-close / zen call sites
remain queued; only the sound-settings surface is wired.
UNVERIFIED-ON-APPLE (no Xcode on this VM); Appetize verdict
owed on the landed commit (G-668-1).
