# Session 1595 — hostLifecycle type erasure, chat drop host

CI on 05e026e9 (s1594): guardrails and ShellCheck SUCCESS,
Swift Lint FAILURE pre-existing, visionOS unknown-platform
infra, simulator still running at audit. Device narrowed to
one error: compiler unable to type-check
WorldViewportHostView:1176 (hostLifecycleStage3) in
reasonable time — s1594's opaque stage split was not enough,
the nested ModifiedContent type is still too large for the
solver. macOS had the same error plus MessagesView:716:
VStack has no member cockpitInventoryDropDestination (that
modifier and cockpitDropZoneOverlay are #if os(iOS)-only in
CockpitDragDropHost, but the chat view called them
unconditionally). 004edbc8 simulator finished 4647 tests /
0 failures, then failed the app build on the escaping-
closure error s1594 fixed; 54d5b3e8 only ran lint checks.

Fixes:

- WorldViewportHostView: AnyView type erasure at each
  hostLifecycle stage boundary (stage2 wraps stage1, stage3
  wraps stage2) and stage3 split into stage3/stage4 at the
  clientAoStore onChange, stage4 wrapping stage3. Modifier
  order and closures unchanged; each stage's inferred type
  now starts from AnyView instead of the full nested chain.
- MessagesView: chat drop destination + targeted overlay
  now go through the existing cross-platform
  cockpitWorldDropHost(isTargeted:onDrop:) (session 1440),
  which applies both iOS modifiers on iOS and is inert off
  iOS. Same binding, same handleChatDrop, same overlay.

Verify: swift_balance ([], 0) x2 via vectors.py import, no
trailing whitespace. UNVERIFIED-ON-APPLE (no Xcode here;
device/macOS/simulator CI is the proof).

Next: CI verdicts on this commit (device/macOS compile
past hostLifecycle + chat drop? simulator verdict on
05e026e9; visionOS infra; Swift Lint debt); land the c785
MCP clipboard l10n stage if the mirror leg has not; L10n
intercardinal; @shownames audit; PiP sample-buffer;
on-device.
