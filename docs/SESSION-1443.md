# Session 1443 — Pencil squeeze context host

CI on `0eed4124` (session 1442): Lint workflows
50043348074 SUCCESS, Swift Lint & Format 50043348084
SUCCESS — the four SwiftFormat fixes are proven and
SwiftLint strict passes over the hidden Escape button;
Appetize 50043348252 still pending, so the simulator
form-control audit layer is not yet proven on this
head. `0fe9bcfd` Appetize 50042286183 still in
progress; `a0d7bff4` Appetize 50040235170 FAILURE
final (known layers), its Swift failure being the
SwiftFormat errors fixed in session 1442.

G-702-1 Pencil squeeze host: `CockpitPencilSqueezeHost`
(iOS 17.5+, inert below and off iOS behind the
unconditional `cockpitPencilPrimaryHost()`) routes
`onPencilSqueeze` through the cycle-702
`primaryActionOpensContextMenu` rising-edge policy,
only when the user's system squeeze preference is
`.showContextualPalette` — eraser/shortcut/ignore
preferences are never overridden. Wired in
`WorldViewportHostView` hostLifecycle: squeeze opens
the selected pick's Inspect sheet, resolved exactly
as the pick card's Inspect button resolves it; no
pick or Zen mode is a no-op, never an invented
target. Double-tap primary action stays queued.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified
by swift_balance, exact anchors, and CI on the landed
head.
