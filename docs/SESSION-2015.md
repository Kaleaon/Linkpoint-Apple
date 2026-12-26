# Session 2015 - chat-banner density-token consumer

CI 8088f53b + 9132255c: Lint / Swift Lint / Appetize
all completed/failure (standing class). Android delta
since 93baec5f: ahead 0. Mirror c1108 targets (nearby
toast, RLVa reach-block, docked-menu wiring) not
duplicated.

Landed the owed chat-banner token consumer (s2012
next list): LargeTypeBreakpointPolicy gains layout-key
overloads in UiFontScale.swift resolving through the
s2011 DensityTokenPolicy producer and the s2012
canonical per-pack table, so a chat top-banner host
(reconnecting / incoming call / incoming-call
feedback) no longer hand-supplies compact/micro
values.

- Vertical: compactSpacing, microSpacing for
  incoming-call feedback (c1106 token roles verbatim).
- Horizontal: listSpacing for all three banners.
- Unknown/nil/blank pack key: STANDARD-identical
  literals Android replaced (6 / 4 vertical, 10
  horizontal), never a guessed profile.
- Compact-density forcing passes through the
  producer verbatim (Swiss 8/4/16 -> 4/2/6).
- Stale "producer owed" doc on the token-value
  overload corrected.

3 XCTest (resolved packs Swiss/terminal/liquid-glass,
compact-density forcing, unknown-key fallback).
Owed: chat-banner host view consuming the verdict,
phototools drawer host, material-editor dialog host,
docked-host mounting/menu wiring
places/outfits/script-debug/terrain, particle-owner
chip host, minimap/top-banner/keypad hosts,
on-device. UNVERIFIED-ON-APPLE.
Mac chat-banner token seam owed at gate, staged-only.
