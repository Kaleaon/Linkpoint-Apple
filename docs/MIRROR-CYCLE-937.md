# Mirror cycle 937 — iOS leg

Date: 2026-12-22 ~17:24 CST. UNVERIFIED-ON-APPLE
(no Xcode on this VM; balance + replica only).
Disk 59 GB free, source-only.

## Origin contract

Apple 12870e75..c4eb9192 ahead 2: s1790 desktop
chrome hideLocation gate + s1791 blocked_tport
classification. Genuine iOS-origin, already landed,
not duplicated. Android 1ccbe86f..9c6528bd ahead 3:
60832571 blocked_tport (classification half already
mirrored by s1791; arrival-retry half base-owned,
iOS shell has no arrival resend/handshake),
6b7c83c9 chat extraction and 9c6528bd BuildStudio
extraction (verbatim moves, no iOS contract).

## Landed: overhead chat-bubble settings seam

Queued bubble wiring, verified against Android
truth live at 9c6528bd (correcting the c936 spec,
which guessed a shield-only bubble gate):

- Prefs: show_chat_bubbles default true,
  show_object_chat_bubbles default false,
  chat_bubble_opacity 0.40...1.00 default 0.80,
  chat_bubble_fade_seconds 5/12/20 default 12
  (sanitize else 12).
- PrivacyShield.effectiveShowChatBubbles =
  saved AND rlvaCanReceiveChat (@recvchat) AND
  shield inactive. @shownames has no bubble term;
  @recvchat has no name/hover term.

iOS translation (touch/single-window shell; the
billboard system is the receiving surface):
WorldBillboardLabelSettings gains the four saved
fields, clamped() sanitizes opacity/fade,
isAnyLabelEnabled gains the bubble term,
effective(...) gains rlvaCanReceiveChat (default
true, existing callers unchanged) suppressing
only bubbles under shield/@recvchat, and
WorldBillboardLabelKind gains .chatBubble.
Decode is legacy-tolerant (decodeIfPresent):
pre-937 persisted JSON keeps its saved prefs
instead of resetting to defaults in
RenderingSettingsStore. Object bubbles ride the
master gate, so their saved pref is untouched
by effective(...). 6 XCTest pin defaults, gate
independence, restore, clamp, legacy decode.

## Owed

- Utterance consumer: no OverheadChatBuffer /
  bubble projector / renderer labels on iOS yet;
  settings seam only, no surface faked.
- Engine/host feed: iOS RlvaUiGateDecision and
  the restriction store do not model @recvchat
  yet, so rlvaCanReceiveChat has no live host
  source; add decision field + engine var + host
  sync with the consumer.
- Base arrival-retry extension (60832571 half),
  region-access provenance/maturity feed, wizard
  coordinator closures, scene adapter/hooks,
  sitting-state feed, floater entries/dock
  active, on-device.
