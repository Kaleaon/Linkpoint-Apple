# Mirror cycle 638 — iOS

Origin: Android `8003e9d5..22137145` = `c2e53bad` fix(friends) stack
own-name header, scroll tabs on narrow panels (#853; Vince on 2.0.490:
weighted own-name Text starved to ~1 character beside CONFERENCE / My
Profile, wrapping one letter per line; segmented tabs ellipsized
"ALL FRI..." because scrolling keyed on window width) + `22137145`
test(friends) drop source-scraping regression test (guardrail ceiling;
layout fix stands). Net: PeopleScreens.kt +14/-7,
ThemedSegmentedSubViewBar.kt panel-width (`BoxWithConstraints`,
<360dp) scroll.

Apple range `c0c125db..731aaa60` (+ successor `8a145f84`) is
Apple-internal compile repair, nothing to mirror: s1338 Docked
AreaSearch body split (type-check timeout) + SocialChatStore
sendChatLine/onSendChatLine ungate; s1339 ChatComposerOutcome moved
into SocialChatStore.swift (SwiftPM LinkpointCore excludes
ChatComposer.swift). Appetize 49668321140 on 8a145f84 is the verdict
run for that stack (visionOS non-blocking by design).

iOS translation (touch, single-window, safe areas — not a copy):
this shell has no own-name header and no Conference/My Profile
actions, so there is nothing to stack verbatim. The starvable
surfaces are the Friends/Nearby segmented Picker beside the
notification bell in a narrow docked panel, and resident name text
beside fixed 48pt call/IM/menu actions.

- Header: `ViewThatFits(in: .horizontal)` — Picker + bell
  side-by-side when they fit; otherwise bell on its own trailing row
  and the Picker (extracted `peopleSegmentPicker`, same binding,
  strings, counts, `people_segment_picker` id) takes the full panel
  width so segment labels stay whole. Panel width decides, not
  window width — the Android lesson in SwiftUI parameters.
- Rows: name `Text` gains `.truncationMode(.tail)` +
  `.layoutPriority(1)` (already single-line), profile-button label
  `.frame(maxWidth: .infinity, alignment: .leading)`; 48pt touch
  targets unchanged, name ellipsizes as one line instead of
  compressing. Nearby friend badge `.fixedSize()` so it never
  squeezes the name.

No protocol, strings, counts, or navigation change.
UNVERIFIED-ON-APPLE (no Xcode on this VM; swift_balance clean,
replica layout arithmetic pass). Gaps: Appetize verdict on this
commit + on-device narrow-panel proof.
