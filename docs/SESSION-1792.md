# Session 1792 — @recvchat gate feed

Date: 2026-12-22 ~17:50 CST. UNVERIFIED-ON-APPLE
(no Xcode on this VM; balance + replica only).
Disk 59 GB free, source-only.

## Context

CI fff8f76a (c937) Lint + Swift Lint completed/
failure, Appetize queued; c4eb9192 (s1791) Lint +
Appetize failure, Swift Lint cancelled — standing
class. Android 9c6528bd..871a483d ahead 18:
Stitch merge train (shortcut catalog, wearable
layer, mouse-camera modifiers, extractions), no
bounded iOS contract taken this session.

## Landed: @recvchat decision/store + engine/host

c937 landed the overhead chat-bubble settings
seam with rlvaCanReceiveChat defaulting true
because iOS modelled no @recvchat source. This
session wires the real source, Android truth
read live at 871a483d:

- RlvaEngine.canReceiveChat() =
  !isRestricted("recvchat") (core RlvaEngine.kt).
- Host rlvaCanReceiveChat =
  !rlvaEnabled || canReceiveChat()
  (WorldScreenStateHost.kt), fed only into
  PrivacyShield.effectiveShowChatBubbles.
  Android does not suppress the chat list under
  @recvchat; iOS matches that scope exactly.

iOS translation:

- RlvaRestrictionStore.canReceiveChat().
- RlvaUiGateDecision.canReceiveChat (default
  true, existing constructors unchanged);
  decide() sets !on || store.canReceiveChat().
  applyingPrivacyShield leaves it untouched —
  effective() composes shield and @recvchat.
- WorldRenderEngine.rlvaCanReceiveChat protocol
  requirement; BaseWorldRenderEngine stored
  default true, overlay bump on change (Filament
  and Metal engines subclass Base, no other
  conformer); effectiveNameTagSettings passes it
  into the c937 effective(...) gate.
- Host syncHostFromStores feeds it beside
  rlvaHideNames; sync re-runs on rlvaRestrictions
  change, so @recvchat=n/y takes effect live.
- 2 XCTest: gate/decision/release, disabled-
  RLVa, default-allow, shield-copy independence,
  no name/location term.

## Owed

- Bubble utterance consumer + projector (no
  OverheadChatBuffer on iOS yet; gate now live
  end to end for when it lands).
- Base arrival-retry, region maturity
  provenance, wizard coordinator, scene
  adapter/hooks, sitting feed, floater
  entries/dock active, on-device.
