# Mirror cycle 548 (iOS) — split cockpit routing, badges, voice status, shell chrome

Android PR #353 (merge 685a4ab47d96b89d561a1e47a53b53b75c1a153f,
head bc7d1fff, base bfc2a50d, 9 files +280/-15). This leg is
the iOS translation — touch, single-window phone/tablet, safe
areas/notch, strict scene lifecycle; never the Android/macOS
shell.

Landed contract slice (policy only, UNVERIFIED-ON-APPLE):
`Linkpoint/SplitCockpitHeaderPolicy.swift` +
`LinkpointTests/SplitCockpitHeaderPolicyTests.swift`
(pbxproj C548). Ten-pane docked routing (SEARCH = grid search,
OBJECTS = area search, VOICE/OBJECTS 10 pt body padding),
world area-search chip routing (docked -> OBJECTS pane, else
AREA_SEARCH more-destination), tab unread badges (CHAT/PEOPLE
only, "99+" cap, hidden at zero, count as the tab's VoiceOver
value with the pill decorative, selected/unselected pill
colors, themed-chip trailing slot), themed cockpit reopen
chip ("Cockpit" / "Open split-screen cockpit",
split_cockpit_expand, 48 pt, wide >= 840 / not zen / not
enabled), global header voice status (label precedence call
label > Mod Muted > Listen > PTT > Live (n) > Muted > Live;
idle/closed Voice, Joining…, Leaving…, Voice Err; icon and
live/failed/neutral tone; inline 48 pt button vs overflow
"Voice (<label>)" item vs nothing without a host — exactly
one placement; voice sheet large-detent only, host loss
dismisses), PipBoy telemetry footer retained on wide screens
(keyboard-only hiding), Win95 menu-bar text flexing and
tail-truncating beside fixed header actions.

Credited, not duplicated: AdaptiveSplitCockpit.swift (cycle
348 pane tab model + header background; its 5-pane enum
predates PEOPLE/INVENTORY/MAP/OBJECTS/PARCEL/SOUND and is
widened at wiring time, not here), GridSearchView.swift,
ChatLinkUnreadPolicy (unread counts), DesignPackShells header
actions, cycle-527/537 voice session policies (this is only
the header readout).

Defects not copied: negative badge/speaker counts (clamped),
untrimmed active call label, fixed 9 pt badge text ignoring
Dynamic Type, voice flows collected conditionally on host
presence, overflow voice item beside the inline button,
source-string contract tests.

Catch-up:
- G-548-1 (pure-Swift split cockpit & header wiring): **CLOSED** — `SplitCockpitHeaderPolicy` and `AdaptiveSplitCockpitGeometry` are wired into `AppContentDispatcher.swift` (10-pane docked split cockpit on width >= 840 pt, Chat/People unread badges, collapse/reopen 48 pt controls, live header voice status button/overflow/sheet), `WorldViewportHostView.swift` (reopen chip and `areaSearchRoute`), `ThemedToolChrome.swift` (decorative trailing badge slot + `accessibilityValue`), and `DesignPackShells.swift` (voice header plan, PipBoy wide-screen telemetry footer visibility, and Win95 flexing menu-bar text).
- Remaining follow-up: G-548-2 Xcode/Appetize visual verification. Base untouched (U-67).
