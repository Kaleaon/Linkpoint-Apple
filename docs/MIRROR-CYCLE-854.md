# Mirror cycle 854 — iOS leg (2026-12-20 ~23:55 CST)

Lock: s1687 START 23:50 CST in flight at leg start, so the chunk
was staged first; s1687 completed mid-leg (0a4812b8), lock clear,
heads.py claimed c854-iOS and the stage landed on 0a4812b8.
Disk 60 GB, above the 55 GB floor, no downloads.

## Range findings

- Apple ac1bec5c..86cf037f = s1686 live cockpit wiring, iOS-origin
  (iOS shell parameters: single-window touch cockpit, @AppStorage
  hud_show_*/minimap_visible/show_lag_meter keys QuickPrefs writes,
  >=44 pt restore chip in the top row, zen/pick gating). Contract
  OUT for other shells to translate, nothing to mirror into iOS.
  The brief's "cockpit live wiring/chip render owed from c853" is
  already closed by s1686 — not re-landed. Disclosed remainders:
  no live Mini-Map mount in the host (plan computed only; the
  Minimap sheet strip remains the live surface, M3 overlay is
  specified-not-built per Minimap.swift), drawers/Landmark/Stand
  band zen-only.
- Slash-usage i18n already Apple a3ca81e0 (s1685) — checked, not
  duplicated. Share-picker c851 stage already found duplicate
  (s1685); QuickTouch landed c843; mic shell landed c849/s1680.
- Android 96b394e3..eb3506e4 = 2 fix commits (source pins,
  phototools/benchmark, no contract) per s1687 audit — nothing
  to mirror.

## Landed chunk

HudCockpitGateExhaustiveTests (appended to
HudOverlayLayoutPolicyTests.swift, no pbxproj change) — exhaustive truth table for
HudCockpitGatePolicy (128 combinations: 4 primary flags x
Mini-Map opt-in x zen x pick) plus restore idempotence over all
16 primary masks. Landed tests sample 7 cases (c852) + 2 (s1686);
this pins the full contract so future flag/wiring edits cannot
silently break zen/chip/pick semantics. Performance-overlay
derivation asserted only for zen-off; its input mapping stays
pinned by c850/s1686 tests, not re-guessed here.

No catalog, no production-code change.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).
