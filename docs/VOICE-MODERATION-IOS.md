# U-62 parcel/group voice moderation + AI noise suppression — iOS shell-side piece

**Status: LANDED on iOS (mirror cycle 18, 2026-12-01).** The moderation
menu UI + self-mute banner + trust-rank badge (menu header) +
voice-processing settings UI over the U-62 core (linkpoint-base
remote main `17c9be78`, CORE LANDED — WORK-QUEUE.md:2191-2246).
Apple-side status UNVERIFIED-ON-APPLE (no Xcode compile here — see
§6). The engine APM is U-32's half (Apple VoiceProcessingIO) — never
faked here.

**Control map:** the Windows `voice-moderation-menu-spec.md`
(Session 172) is the spec this chunk translates into iOS
parameters. Its decisions D-VMM-1–D-VMM-8, K1–K7 and vectors T1–T10
are carried over unchanged except where this doc says otherwise
(§4). Session 355's landing-shape verification
(`hidden_files/test-vectors/session355-u62-landing.md`, F355.1–F355.10)
is the core surface this chunk consumes.

## §1 — Base surface consumed (all re-pinned this cycle)

Pinned by direct read of remote linkpoint-base main `17c9be78`
(GitHub API tree `2df47a4c`, commit object re-read this cycle —
parent `b23b359b`, the claim; record commit `a2ebd045`), not from
the local base-seed tree (local HEAD `1051e680` is dirty with U-63
i18n WIP).

| Surface | Pin (remote main 17c9be78) | iOS use |
|---|---|---|
| `VoiceModeration.isNearbyChatModerator` | `voice/VoiceModeration.kt:128-138` | `SessionBridge.refreshModerationContext()` — the menu's enablement, via the core's predicate on the core's context |
| `VoiceModeration.ParcelView.from` | `VoiceModeration.kt:105-115` | Mirrored in `ModerationParcelView.from` (vectors T2) |
| `GP_SESSION_MODERATOR` 1L<<37, `PF_ALLOW_VOICE_CHAT` 1<<29, `PF_USE_ESTATE_VOICE_CHAN` 1<<30 | `VoiceModeration.kt:44-53` | `VoiceModerationFlags` |
| `VoiceModeration.Operand` wire strings | `VoiceModeration.kt:55-59` | `VoiceModerationOperand.wire` (vectors T8) |
| `VoiceController.moderateMute/Unmute/MuteAll/UnmuteAll` | `voice/VoiceController.kt:216-225` | `SessionBridge.moderateMute/Unmute/MuteAll/UnmuteAll` (suspend → completion handler) |
| `VoiceChannelSession.moderate` (fail-closed, no cap → false) | `voice/VoiceSession.kt:327-334` | Status line on false (see §5) |
| `VoiceController.participants` | `voice/VoiceController.kt:75-77` | `SessionBridge.refreshVoiceParticipants()` |
| `VoiceParticipant` (level / speaking / muted) | `voice/VoiceTypes.kt:118-127` | `VoiceParticipantRow` |
| `VoiceEvent.SelfModeratorMuted` | `voice/VoiceTypes.kt:146` | `SessionBridge.noteSelfModeratorMuted` feed point + banner |
| `applyModeratorMute` (folds flag, cuts mic on self-mute, emits on change only; unmute never re-enables mic) | `voice/VoiceSession.kt:477-488` | Banner model (§6) |
| `VoiceProcessingSettings` (echo/AGC/NS 0..4, defaults 1/1/4) | `voice/VoiceProcessingSettings.kt` | `VoiceProcessingSettingsValue` + per-account file |
| `ViewerSession.voiceProcessingSettings` StateFlow + `load/update/serialize` | `ViewerSession.kt:528-530,2144-2157` | `SessionBridge.load/apply/updateVoiceProcessingSettings` |
| `ViewerSession.moderationContext()` | `ViewerSession.kt:2167-2184` | `SessionBridge.refreshModerationContext()` |
| `ViewerSession.trustRankFor` | `ViewerSession.kt:2193-2202` | `SessionBridge.trustRankLabel(for:)` |
| `TrustRank.forAvatar` / `suggestLocalMute` (thresholds 7/30/180/365, crowd 10) | `voice/TrustRank.kt:66-95` | `TrustRankValue` (vectors T5–T6) |
| `VoiceController.setPeerMuted` | `voice/VoiceController.kt:204-205` | Row personal-mute buttons |

**Correction to the session-355 pin table:** the moderate verbs and
the `participants` flow live on `VoiceController`, not on
`VoiceSession` — `VoiceSession.kt` in the tree holds the
`VoiceChannelSession` class (`moderateMute` :316-325,
`setPeerMuted` :297, `applyModeratorMute` :477-488), while the
controller fronts it (`moderateMute` :216-225, `participants`
:75-77, `setPeerMuted` :204-205). The bridge calls the controller,
as the viewer-facing surface. The `moderate()` cap lookup
(`VoiceSession.kt:327-334`) reads `caps()["SpatialVoiceModerationRequest"]`
— the cap URL comes from the target's region for individual mutes
and the moderator's own region for `_all` (core-side, not a shell
choice).

## §2 — What landed

| File | What |
|---|---|
| `Linkpoint/VoiceModeration.swift` (new) | Pure-Swift mirror: `VoiceModerationOperand` + `VoiceModerationFlags`, `ModerationParcelView.from`, `ModerationContext` + `isNearbyChatModerator` / `canManageEstate` / `isParcelOwnedByAgent`, `VoiceParticipantRow`, `TrustRankValue` (+ `forAvatar` / `suggestLocalMute`), `VoiceProcessingSettingsValue` (+ `parse` / `serialize` / `toBase`), `VoiceModerationStatus` lines, `SelfModeratorMuteBanner` |
| `Linkpoint/VoiceProcessingSettingsStore.swift` (new) | Per-account file store for the core v1 text (`linkpoint/voice/<grid>_<name>/voice-processing.txt`, CameraPresetStore pattern, sanitized) |
| `Linkpoint/VoiceModerationView.swift` (new) | SwiftUI: participant list + moderation context menu + self-mute banner + voice-processing settings section |
| `Linkpoint/SessionBridge.swift` | U-62 section: published `isVoiceModerator` / `voiceParticipants` / `voiceProcessingSettings` / `selfModeratorMuted` / `selfModeratorMutedNotice` / `voiceModerationStatus`; `refreshModerationContext` / `refreshVoiceParticipants` / `trustRankLabel` / four moderate verbs / `setPeerMuted` / `noteSelfModeratorMuted` feed point / settings load-apply-update; login load + logout clear; header doc entry |
| `Linkpoint/LinkpointApp.swift` | "Voice moderation" button + sheet in ConnectedView; self-mute notice line; `refreshModerationContext` + `refreshVoiceParticipants` on appear |
| `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` | 3 new files (build ids `...60089` / `...6008B` / `...6008D`, file refs `...6008A` / `...6008C` / `...6008E` — above the verified max `0x88`) |
| `docs/VOICE-MODERATION-IOS.md` | This doc |
| `hidden_files/test-vectors/cycle18-ios-voice-moderation-vectors.py` | Vectors V1–V11, 87 checks |

## §3 — iOS parameters (translation, not copy)

- **Touch input:** the moderation menu is a long-press
  `contextMenu` on a participant row (the iOS translation of the
  WinUI right-click `MenuFlyout`). No keyboard-only path is
  assumed; VoiceOver labels come from the row text.
- **Single-window phone/tablet:** the participant list lives in
  the "Voice moderation" sheet. The iOS shell has no CHAT · 2010
  floater yet, so the sheet IS the host until the chat surface
  lands (follow-up: move this list into CHAT · 2010 LOCAL mode
  when it exists — D-VMM-1's host decision is preserved, only the
  host's arrival is pending).
- **Safe areas/notch:** the sheet lays out inside the safe area
  (standard SwiftUI `List` + `NavigationStack`); nothing extends
  under the notch except the background.
- **Sandbox:** the settings file lives in Application Support
  (`linkpoint/voice/<grid>_<name>/`) — app-private, no file
  provider, no shared container, no iCloud sync; grid key and
  avatar name are sanitized so `../../x` can never escape the
  account directory.
- **No macOS code:** this chunk contains no macOS code and copies
  none — the macOS shell translates the same spec into its own
  parameters in Kaleaon/linkpoint-mac.

## §4 — Spec decisions carried over (and the two deltas)

D-VMM-3 (hidden when not a moderator, never disabled), D-VMM-4 (no
toggle — all four items always offered), D-VMM-5 (moderator actions
only in the submenu), D-VMM-6 (enablement fresh at every menu
open), D-VMM-7 (every action reports via the status line), D-VMM-8
(same-region only) are all implemented as specified. The trust-rank
badge is the menu header (`<name> — <rank>`, display-only, §7);
the nameplate badge is the follow-up (O-VMM-6).

**Delta 1 — personal mute has TWO buttons, not a toggle.**
The spec's row affordance (§2.4) is a "Mute them" toggle, but the
`muted` flag conflates moderator mute with the personal-mute echo
(K3), so no on/off state can be read back honestly. The iOS row
offers two plain buttons — "Mute for me only" and "Unmute for me"
— both always available, the D-VMM-4 no-toggle rule applied to the
personal affordance. A toggle that showed the conflated flag as
personal state would lie.

**Delta 2 — the false-cause line is conflated, honestly.**
The spec §5.3 distinguishes "cap not granted" from "POST failure",
but the core returns `false` for both with no signal telling them
apart (`VoiceSession.kt:327-334`). The shell uses
`Voice moderation is not available in this region.` for every
false — the common case (OpenSim has no cap) and the T6 vector —
and records the conflation in `VoiceModerationStatus.unavailable`
instead of guessing. The POST-failure distinction is a core
follow-up, not a shell invention.

## §5 — Enablement and actions

The submenu is shown iff the core's `isNearbyChatModerator` over the
core's `moderationContext()` is true at menu-open time (D-VMM-6:
re-read when the sheet appears and after every action). The
decision tree, in the core's order: WebRTC region → spatial
channel → voice connected → parcel allows voice → restricted
parcel goes to the parcel owner, everything else to the estate.
The shell NEVER probes a verb for enablement.

The two exclusive branches the survey never spelled out (F355.3)
are pinned as vectors: an estate manager is NOT enough on a
restricted parcel (T3a), and a parcel owner is NOT enough on an
estate-channel parcel (T4a). The no-parcel-yet fall-through stands
(§4.1): an estate manager sees the menu immediately, a parcel
owner does not see it until parcel data arrives — the menu appears
late; that is correct, not a bug to fix by guessing.

The four verbs POST fire-and-forget; the effect arrives over
SLData as `"m"` frames and the row tag updates when the echo
arrives, not before. Mute-all is sticky server-side (late joiners
arrive muted); no state is shown for it (O-B8.12-3).

## §6 — Self-mute, trust rank, settings

- **Self-mute:** `VoiceEvent.SelfModeratorMuted` is emitted on
  change only; the core cuts the microphone on mute and never
  re-enables it on unmute. The shell shows the banner (no
  moderator name — O-B8.12-7, the event carries only the bool)
  and NEVER re-enables the mic. The event arrives over the core
  `events` flow, which has replay=0 (O355.5) — a collector must
  subscribe before the emission. No Swift-side SharedFlow
  collector exists in this shell yet, so the bridge carries a
  `noteSelfModeratorMuted` feed point (the `noteLodDebugSnapshot` /
  `updateLight` precedent); wiring the collector is a
  first-Xcode-build task (TODO in the bridge). Until then the
  banner shows only events fed through the feed point, never
  invented ones.
- **Trust rank:** the menu header shows the rank from
  `trustRankFor` with `ageDays` nil (no profile fetch exists in
  this shell yet — follow-up) and empty groups: unknown age never
  promotes above Visitor on its own; friend status and the mute
  list still apply. The rank is a badge + local defaults, never
  moderation power (F355.8). `suggestLocalMute` is modelled
  (`TrustRankValue.suggestLocalMute`) but not yet applied — the
  local default-mute application via `setPeerMuted` is a
  follow-up once the participant list is live.
- **Voice-processing settings:** echo / AGC / noise 0..4,
  defaults 1/1/4 = VeryHigh, per-account v1 file (the core's text,
  not JSON). Loaded at login before the first join, applied on
  update. The APM itself is the engine's (U-32's half — Apple
  VoiceProcessingIO, output-subtraction black box, no knobs); the
  UI promises no per-knob control. A bad file can never silently
  disable processing (tolerant parse: unknown keys ignored, bad
  bool keeps default, out-of-range level clamps).

## §7 — Test vectors

`hidden_files/test-vectors/cycle18-ios-voice-moderation-vectors.py`
— **87/87 pass.** T1 enablement matrix (12: spec T1a–T1j +
non-WebRTC + godlike), T2 `ParcelView.from` flag math (9), T3
restricted-parcel exclusivity (5), T4 estate-channel exclusivity
+ public land (5), T5 rank boundaries (13), T6 `suggestLocalMute`
(8), T7 settings parse/serialize + tolerant parse (13), T8 operand
wire strings (5), T9 status lines (5), T10 self-mute banner (4),
T11 participant row tags (8).

**Correction found by the vectors:** the first T1a/T1b fixtures
used a restricted parcel owned by someone else, and the mirror
correctly returned false for an estate manager / region owner —
the fixture was wrong, not the code (the estate branch applies
only on an estate-channel parcel). The fixtures now use an
estate-channel parcel, and T3a/T4a pin the exclusive branches
explicitly.

## §8 — Verification (this cycle)

- Swift balance: all 26 Swift files balanced by the proper
  scanner (strings with interpolation + comments handled;
  `hidden_files/test-vectors/cycle18-ios-check.py`) — 0 errors.
- pbxproj: 68 definitions / 68 unique ids, 0 duplicated, 0
  dangling, 0 unreferenced (`cycle18-ios-pbxproj-scan.py`,
  the cycle-16 lesson); 26 Sources entries == 26 files on disk;
  new ids `...60089`–`...6008E` above the verified max `0x88`.
- Vectors: 87/87 pass (see §7).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — Joe-gated.

**NOT verified (needs real Apple tooling):** no Xcode compile
here — the `VoiceModeration.shared.isNearbyChatModerator(ctx:)`
object spelling, the `moderateMute/Unmute/MuteAll/UnmuteAll`
completion-handler shapes, the `Map<Uuid, VoiceParticipant>` →
Swift dictionary bridging, the `trustRankFor` export spelling and
`TrustRank.label` read, and the `VoiceProcessingSettings`
constructor labels are TODO(first-Xcode-build) pins in the
bridge; the XCFramework is not built; no Simulator/device login
run and no live moderation leg (OpenSim has no moderation cap —
the verbs return false with no cap, T6).

## §9 — Honest gaps (recorded, not hidden)

- G-U62-1 — No `events`-flow collector yet (O355.5): the
  self-mute banner needs a Swift-side SharedFlow collector (or a
  Kotlin helper) wired to `noteSelfModeratorMuted`; until then it
  shows only fed events.
- G-U62-2 — No profile fetch yet: `trustRankFor` is called with
  `ageDays` nil and empty groups, so ranks are Visitor-based
  unless friend/muted; the `member_since` → days input is a
  follow-up (profile fetch).
- G-U62-3 — `suggestLocalMute` not yet applied: the local
  default-mute suggestion exists as a model; applying it via
  `setPeerMuted` once the participant list is live is a follow-up.
- G-U62-4 — No CHAT · 2010 host yet: the participant list lives
  in the moderation sheet; it moves into CHAT · 2010 LOCAL mode
  when the chat surface lands.
- G-U62-5 — POST-failure vs cap-not-granted are conflated in the
  status line (Delta 2, §4): the core returns false for both.
- G-U62-6 — Display names are short-UUID fallbacks until the
  names cache lands (spec §2.1 pattern).
- G-U62-7 — Live moderation proof needs a real grid (OpenSim has
  no moderation cap; O-B8.12-5, Joe-gated). The base never
  requests parcel properties on region entry (O-VMM-4, base
  follow-up), so parcel owners may see the menu late or never on
  grids that do not volunteer parcel events.
- G-U62-8 — First Xcode build, Simulator/device login, renderer
  remainder (Filament world view replacing ConnectedView) — the
  standing Apple gaps.

## §10 — Open items

- O-U62-1 — G1/G2 viewer-string pins: confirm the four item
  labels + the notification strings against the official viewer
  sources at implementation time.
- O-U62-2 — Participants-JSON flag split (O-VMM-2): W12b claim
  question; until answered, the row tag stays unattributed (K3).
- O-U62-3 — Mute-all readback (O-B8.12-3): B8.12 claim-time pin.
- O-U62-4 — Moderator identity in the self-mute event
  (O-B8.12-7): whether the SLData `"m"` frame carries a moderator
  id.
- O-U62-5 — Live-grid cap grant (O-B8.12-5): whether Agni grants
  `SpatialVoiceModerationRequest`.
- O-U62-6 — Parcel-properties request on region entry (O-VMM-4):
  base follow-up, not a shell workaround.
