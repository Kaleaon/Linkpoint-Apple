# Mirror cycle 1108 (iOS) - script-debug docked host

Android 8ac415b3..b0d0ecaf ahead 11: lint fixes,
verbatim extractions (NearbyChatToastItem,
RlvaReachBlockedNotice), merges. No new iOS contract
taken; the RLVa notice contract already exists on iOS
in other form and the toast item is a passive record.
Apple 13c0a8d9..9132255c is s2013 origin
(places/outfits/scriptDebug docked classification),
verified faithful, not duplicated. CI on both
13c0a8d9 and 9132255c: Lint / Swift Lint / Appetize
all completed/failure (standing class).

Chunk: owed script-debug docked-host/menu wiring, in
iOS parameters (touch, single-window, safe areas,
scene lifecycle; no Android/macOS shell copied):

- `WorldCockpitTool.scriptDebug` + `scriptDebugAvailable`
  (default false, host enables) + Tools chip active
  while open.
- `WorldToolsMenuItem.scriptDebug` chip
  (`world_script_debug_chip`, "Script Debug",
  terminal.fill), host-supported, visible only when
  available (at-rest menu unchanged).
- Coordinator: `.openDockedScriptDebug` resolution;
  host sets `activeTool = .scriptDebug`.
- `WorldDrawerMount` mounts `ScriptDebugConsoleView`
  non-modally (no scrim, scene live), drawer-close cue
  invariant, non-modal panel focus restore to the chip,
  `OverlayPaneKind.scriptDebug` (420pt, 0.90).
- Console gains optional `onClose` Done button for the
  docked host; sheet/navigation hosts unchanged.
  Console visibility still follows appear/disappear.
- XCTest: availability gating, chip metadata, toggle,
  coordinator resolution, overlay pane pins; overlay
  kind count 7 -> 8.

Not claimed / owed: outfits docked mounting (lookbook
sheet stands), terrain-sculpt host (no iOS sculpt
view), particle-owner chip host, phototools
drawer/chat-banner token consumers, minimap/
top-banner/keypad hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here; CI/Appetize owed).
Mac script-debug docked seam owed at gate, staged-only.
