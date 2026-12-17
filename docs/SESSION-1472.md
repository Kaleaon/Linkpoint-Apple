# Session 1472 — RLVa `@showhud=n` host consumption

Mirror cycle 723 landed the `canShowHud` / `canTouchHud`
contract and `RlvaUiGateDecision.hudHidden` /
`hudTouchLocked`, but nothing consumed them: worn HUDs stayed
rendered and pickable under `@showhud=n`. This session wires
the showhud half into the host, following the existing
snapshot-suppression pattern:

- `WorldHudLayoutState.suppressedByRlva` (default false);
  `visibleHudRootIds` returns empty while it holds. Durable
  `displayedHudId` / `showAllHuds` / scale / offset are never
  mutated, so lifting the restriction restores exactly what
  was shown (Android 5eb564ab).
- `WorldRenderEngine.setHudSuppressedByRlva(_:)` protocol
  requirement; `BaseWorldRenderEngine` implements it
  (change-guarded, overlay/virtual-node invalidation) and
  `visibleHudRenderPlans` refuses plans while suppressed —
  that guard also covers HUD picking (`pickObject` plans +
  ray-picker fallback via `visibleHudRootIds`), hover labels,
  accessibility virtual nodes, the Metal overlay renderer,
  and Filament HUD prims (`visibleHudPrims` /
  `hasVisibleHuds`). Filament overrides to mark HUD entities
  dirty; Metal re-reads plans per frame.
- `WorldViewportHostView` controller pushes
  `RlvaUiGateDecision.decide(store:).hudHidden` into the
  engine at creation and on every store sync (the existing
  `rlvaRestrictions` onChange already routes through
  `syncFromStore`).
- XCTest: show-all and single-HUD suppression, durable state
  preserved, lift restores.

Catch-up: `@touchhud` / `@touchall` touch-lock host (render
but refuse HUD touch, per-HUD `@touchhud:<uuid>=add`
exception needs the HUD root object id at pick time), the
hidden/touch-locked notice, HUD selector panel gating while
hidden, cancelling an active HUD grab/layout edit on
restriction change.

UNVERIFIED-ON-APPLE (no Xcode in this sandbox; balance +
replica checks only).
