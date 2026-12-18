# Session 1484 — @shownames group list, notices, offers

CI on 00ceaceb: Lint 50216246423 SUCCESS, Swift Lint &
Format 50216246553 + Appetize 50216246410 FAILURE — the
pre-existing SwiftFormat / XCFramework+guardrails layers,
unchanged (6bac1c3c same pattern).

Audit: s1481–s1483 gated radar, nearby chat, IM/group
transcripts, Messages, and the detached sheet. Still
rendering real resident names under `@shownames=n` /
`@shownametags=n`: the group list (last-message preview
sender, ChatterBox invitation sender), group notice
summary rows and cards ("From sender" meta line,
inline-link sender name) in both the session panel and
the docked notices host, and the pending-offers banner
(per-kind body sender + VoiceOver announcement for
inventory, group-invite, lure, teleport-request, and
friend offers).

Landed:

- `shownamesDisplaySender(_:hideResidentNames:
  emptyFallback:)` pure helper in GroupChat.swift;
  `groupChatPreview` gains a defaulted hide flag
  (incoming preview sender anonymises, outgoing keeps
  the signed-in name).
- Group list reads the live lock from the commerce
  store and threads it to the row preview and the
  invitation row ("From Resident" while held).
- Notice summary/card read the live lock themselves, so
  the session panel and docked host gate alike without
  threading; meta sender anonymises, card inline-link
  sender is nil while held. Group names stay.
- Offers banner reads the live lock; announcement and
  body senders anonymise for every kind. A scripted-
  object inventory sender keeps its object name (object
  exemption, as in local chat) with its suffix.
- XCTest for the pure helper.

Display only: ids, stored notices/offers, accept/decline
paths, and the .ics export header keep real names.
iOS shell wiring; nothing to mirror (Android @shownames
hosts are their own gap). UNVERIFIED-ON-APPLE.

Remainder: 3D nametags, showloc telemetry/SLURL/minimap,
@tplure offer surface, G-702-1, G-715-1, G-701-1
SellLand, burst #1546, on-device.
