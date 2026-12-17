# Mirror cycle 704 — iOS leg

Android `3139bdc7..dc4cfe77`: toggle/selection semantics
across 21 audited controls plus renderer source-guardrail
test updates. iOS native SwiftUI controls already expose
toggle/selection to VoiceOver and the guardrails are
Android renderer tests, so nothing genuine to mirror.
Apple `c7091990..d6b242c1` is session 1438's internal
announcer host. This leg advances G-702-1 instead.

Landed the chat drop verb host:

- `Payload` captures owner permissions at drag start
  (`canTransfer`/`isCopyable` from
  `canOwnerTransfer`/`canOwnerCopy`, default false so a
  payload without them can never share); policy gains the
  payload-field `chatDropAction` host form.
- IM thread detail is a drop destination over the typed
  payload with the targeted drop-zone overlay (accent
  stroke, hit-testing and VoiceOver untouched).
- Drops route through the cycle-702 policy: only
  confirm-share is accepted, presented with the existing
  give catalog strings (no new literals), and confirming
  runs the existing `giveInventoryItem` verb, which
  re-checks every permission guard at send time.
- Pending share clears on thread switch and disappear;
  it never carries into another conversation.
- 1 XCTest: permission round-trip, confirm-share,
  no-copy rejection, legacy-payload rejection.

Catch-up G-702-1 remainder: landmark insertion (payload
must carry a landmark target first — no invented SLURL),
world drop verb host (rez/texture/wear), RLVa restriction
state feeding the host, Pencil hover/squeeze host,
Xcode/VoiceOver proof. UNVERIFIED-ON-APPLE: no Xcode.
