# Mirror cycle 131 (iOS) — O5 layout-pack switcher

Target: O5 layout-pack switcher (Windows bridge milestone), LANDED on
linkpoint-pc remote main 67d11c48 ("O5 layout-pack switcher: switchPack +
header quick-switcher + per-pack persistence (V-O5-1..12)").

## Code

Remote `f751f877` (local twin `61906d9`, parent `4585b0bb`,
tree `b062427f` == local tree). 5 files:

- `Linkpoint/DockedSessionWindow.swift` — pack switcher wiring in the
  docked session window (header quick-switcher, `setLayout` bridge).
- `Linkpoint/LayoutModel.swift` — O5 switchPack model (per-pack
  persistence, unknown-key fallback, Zen composition).
- `Linkpoint/LinkpointApp.swift` — app-level layout store wiring.
- `README.md` — cycle-131 status line.
- `docs/O5-LAYOUT-PACK-SWITCHER-IOS.md` — parity doc.

## Verification

- Vectors R42 `--landed`: 2,131 passed / 0 failed / 2 pending
  (standing pins, flagged).
- R42 tree-mode counts were not recorded by the leg (it timed out
  mid-follow-up); not re-run here, not invented.
- No Xcode compile — Apple proof pending; no live leg claimed.

## Follow-up

Record commit: e0c5810f (remote; local twin 774ff60).
