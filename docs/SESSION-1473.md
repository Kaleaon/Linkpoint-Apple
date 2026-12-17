# Session 1473 — RLVa touchhud host gate + HUD selector suppression

Cycle 723 landed the `@showhud` / `@touchhud` / `@touchall`
contract (`canShowHud` / `canTouchHud`, `hudHidden` /
`hudTouchLocked`); session 1472 wired `@showhud=n` into the
render engines. This session consumes the touch half in the host
and closes the selector leak:

- `RlvaUiGateDecision.hudTouchBlockedNotice(store:hudObjectId:)`
  returns nil when the touch may proceed (RLVa disabled, no lock,
  or a per-HUD `@touchhud:<uuid>=add` exception), the `@showhud`
  wording while HUDs are hidden (precedence matches
  `canTouchHud`), else the `@touchhud` wording.
- `WorldViewportHostView` gates every HUD-prim touch path through
  it: both `onActivateHudPrim` closures (via `activateHudPrim`),
  the pick-card Touch button, and the desktop context-menu Touch.
  A blocked touch sets the status banner and never reaches
  `touchObject`; non-HUD picks are untouched (`@touchall` on
  world objects remains unhosted, as before).
- `WorldBottomEndState.rlvaHudHidden` (fed from
  `RlvaUiGateDecision.hudHidden` at both host sync sites) hides
  the HUD chip menu and scale row while `@showhud=n` is held, so
  worn-HUD names do not leak and the durable displayed/showAll
  selection cannot be mutated while hidden. A touch lock alone
  does not hide the selector.

Tests: `testHudTouchBlockedNotice` (disabled, lock, exception,
nil-id probe, showhud precedence, clear) and
`testHudRowsHiddenUnderRlvaShowHud`. UNVERIFIED-ON-APPLE (no
Xcode in this sandbox).
