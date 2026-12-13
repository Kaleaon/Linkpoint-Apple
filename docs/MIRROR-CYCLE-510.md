# Mirror cycle 510 — iOS leg

Android PR #368 "feat(a11y): add contrast-verified focus ring
tokens and shared focus modifiers" (merge `5486102b`, feature head
`13bc4bb0`, base `3b4a2710`, 17 files +341/-75):
`ResolvedLook.focusRingColor` / `focusRingHaloColor` resolved by
`LookResolver.resolveFocusRingPair`, shared
`linkpointFocusRing` / `linkpointFocusable` /
`linkpointFocusableHeader` modifiers (2 dp ring + 1 dp halo),
SkinSlider thumb rings at every NavChrome branch, three canvas
call sites, four header call sites, and contrast + bare-focusable
guardrail tests. The PR's two unrelated core test files
(AppearanceBakingPipelineTest, TextureCompressionTest) are branch
drift and are not mirrored.

## Landed

- `Linkpoint/FocusRingPolicy.swift` — `FocusRingTokens`,
  `FocusRingPolicy.resolve` (Android decision order verbatim over
  the existing `ColorContrast`), theme resolution, width
  sanitisation, and the `linkpointFocusRing` /
  `linkpointFocusableHeader` SwiftUI modifiers.
- `LinkpointTests/FocusRingPolicyTests.swift` — 10 XCTest cases,
  including the full palette x layout-pack guarantee sweep.
- Xcode project entries (C510 IDs cloned from the C509 pattern).

Prior iOS credit, untouched: `ColorContrast` / `LinkpointRGB`
(Theme.swift), `linkpointHeading` (AccessibleControls.swift),
`panelHeaderColors` (ThemedToolChrome.swift), panel focus
transfer/restore (cycle 497). No focus-ring surface existed in
this repo before this cycle.

## iOS translation

No `ResolvedLook` on iOS: cardSurface -> `scheme.surface`,
panelSurface -> `scheme.surfaceContainerHigh`, headerBackground
-> `panelHeaderColors(...).background` for the active NavChrome,
preferred -> `scheme.primary`; tokens resolve on demand from the
environment theme. No `InteractionSource`: the caller owns focus
(`@FocusState` for keyboard / Switch Control / Full Keyboard
Access, `@AccessibilityFocusState` for panel headers) and passes
`isFocused`; the modifier only draws, never takes or moves focus,
and VoiceOver's own focus rectangle stays the system's. Strokes
are `strokeBorder` (inset by construction) instead of Android's
centred `drawOutline`, so nothing spills outside the bounds to
clip in fixed-height rows; overlay only, zero layout shift.
Touch / single-window / safe-area parameters are untouched.

## Defects not copied

- Android's two-colour guarantee is palette-deep only:
  preferred 0.46-grey, white card, 0.70-grey panel, black header
  returns ring 0.46-grey / white halo, max contrast vs the panel
  2.18:1. Here the Android pair is verified against all three
  invariants and replaced, only on failure, by the black/white
  pair ordered by card contrast (max >= 4.58:1 against any
  surface, 21:1 ring-vs-halo). Hue is preserved whenever
  Android's pair already guarantees.
- Unsanitised ring/halo widths (zero/negative/NaN silently
  invisible or invalid) — here non-finite falls back to the 2/1
  defaults, finite widths are floored at the defaults and capped
  at 8/4 pt.

## Verification / catch-up

UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize proof owed.
Policy + modifier only: live wiring (slider thumbs, radar /
minimap / texture-preview canvases, panel headers owning
`@FocusState`, and a bare-focusable guardrail over the iOS tree)
is follow-up and not claimed. Queue after #368: #385 next.
