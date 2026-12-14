# Mirror cycle 555 (iOS) — D625 planet hold-pad total release

Target: design→app follow-up D625 (linkpoint-design `95bfa0a3`,
DESIGN_LANGUAGE Appendix C.7): planet hold pads improved over
Android PR #574. Extends the cycle-552 `PlanetHoldPadPolicy`
(`5b0cd596`) in place — no duplicate catalogue, no new files, no
pbxproj change.

## Landed

- `Linkpoint/PlanetHoldPadPolicy.swift` (extended):
  - **Total release**: touch up / drag-exit / cancel and key up
    release that pad (key repeat ignored entirely); focus loss,
    scene backgrounding, panel close, view dispose and
    LEAVE/FLY/JUMP activation release every pad. Superseding a
    pulse on another pad releases the pulsing pad first, so no
    pad sticks held without a finger or timer on it.
  - **Polite atomic status**: "Held: <pad>" / "Released: <pad>"
    as a UIAccessibility announcement at polite priority (the
    priority type has no assertive case), atomic, into a status
    region that exists before its first change. Announcements
    fire only on actual held-set changes, catalogue order.
  - **Named pads + HELD sublabel**: every pad's
    accessibilityLabel resolves through the one label table;
    visible HELD sublabel while held; pressed state via the
    selected trait (aria-pressed equivalent).
  - **One label table** (`PlanetPadLabelTable`): pad names,
    Leave/Fly/Jump, Held/Released, HELD sublabel, status
    formats. Cycle-552 label switches now read the table;
    missing/blank entries fall back to the identifier, never a
    blank name.
  - Values unchanged: yaw ±0.03, pitch ±0.02, strafe/forward
    ±1, 180 ms assistive pulse, Leave/Fly outlined, Jump filled.
- `LinkpointTests/PlanetHoldPadPolicyTests.swift`: +10 tests
  (per-pad/total triggers, action pads, key repeat, polite/
  atomic/pre-existing region, one-table non-blank, HELD
  sublabel + pressed trait, pulse announcements, superseded
  pulse, trigger classification).

iOS translation: no window minimise — scenePhase background/
inactive + view disappearance are the equivalents, release on
the transition under strict lifecycle limits; touch drag-exit
is pointer-leave; VoiceOver announcement replaces the web live
region. No macOS shell code copied.

## Defects not copied (Android PR #574 / mirror-noted)

- Finally-cancel race: generation tokens (cycle 552), late
  pulse expiry is a no-op.
- No dispose release: `viewDisposed` is a total-release trigger.
- Scattered hardcoded English: one label table.
- Blank name / focus-loss sticking: named pads, `focusLost`
  releases everything.

## Catch-up

- G-555-1: wire `handle(PlanetPadEvent)` + status region +
  HELD sublabel into the iOS planet panel when it exists (no
  iOS PlanetScreen yet; B0 is Android-side; G-552-1).
- G-555-2: Xcode/Appetize run — UNVERIFIED-ON-APPLE (no Xcode
  in the mirror sandbox; swift_balance + Python replica only).
