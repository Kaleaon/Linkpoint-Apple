# Whole-UI font scaling (iOS)

Mirror cycle 144 — be19cf5b slice 6, "whole-UI font scaling",
from linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (local twin
`c257520` in `~/workspace/linkpoint-repos-work/pc-seed`).
Slices 1–5 were mirrored in cycles 138–142; slice 7 (O4 panel
migrations + PANELS launcher) is a LATER cycle and is NOT
folded in here.

Design anchor: the official viewer's font scaling covers the
whole UI; accessibility is Linkpoint's lead lane.

## The pc surface (pins)

| pc piece | location |
|---|---|
| `TextScale` enum (SYSTEM 1.0x / LARGE 1.25x / EXTRA_LARGE 1.50x; `scaled(basePt) = basePt * multiplier`; `fromKey` fails safe to SYSTEM) | `app/src/main/kotlin/app/linkpoint/pc/AccessibilitySettings.kt:66-78` |
| `PcUiFontScale` object | `AccessibilitySettings.kt:321-348` |
| `scaledSize(basePt, scale)` — pure | `AccessibilitySettings.kt:325` |
| `applyToTree(root, scale)` — walks the whole component tree, re-derives every font from the ORIGINAL size captured on first walk (client property `"linkpoint.baseFontSize"`), returns the count of components whose font was (re)set | `AccessibilitySettings.kt:331-348` |
| `applyTextScaleToChatPanes` now calls `PcUiFontScale.applyToTree(frame, accessibilitySettings.textScale)` — the whole session frame, not just the three chat panes | `app/src/main/kotlin/app/linkpoint/pc/Main.kt:4986-4991` (called from `:2687` and `:4839`) |
| SelfTest vector: `scaledSize(12f, LARGE) == 15f`, `SYSTEM == 12f`; `applyToTree` EXTRA_LARGE → 18f, repeat → no compounding, SYSTEM restores 12f | `app/src/main/kotlin/app/linkpoint/pc/SelfTest.kt:18038-18055` |

Before this chunk, TextScale reached only the three chat
panes. The pc goldens: 12 pt LARGE → 15 pt, EXTRA_LARGE →
18 pt, SYSTEM → 12 pt (spec §10 T2/T3: 16 pt → 20.0 / 24.0;
14 pt → 17.5 / 21.0).

## The iOS translation

| pc piece | iOS piece |
|---|---|
| `TextScale` (1.0 / 1.25 / 1.50) | `AccessibilityTextScale` — already existed (cycle 43) with the same multipliers: `AccessibilitySettings.swift:92-113` (`system` / `large` / `extraLarge = "extra_large"`, `multiplier` 1.0 / 1.25 / 1.50, `displayName` "System" / "Large" / "Extra Large"). No new enum — the values are pc-verbatim already. |
| `PcUiFontScale.scaledSize` (pure) | `UiFontScale.scaledSize(_:scale:)` — `UiFontScale.swift`, pure: `basePt * scale.multiplier`. Same goldens: 12 LARGE → 15, EXTRA_LARGE → 18, SYSTEM → 12. |
| `PcUiFontScale.applyToTree` (Swing walk) | Two halves, in iOS parameters — never a copy of the Swing walk: (1) SwiftUI: `.linkpointFont(_ basePt:)` (`UiFontScale.swift`) reads the `linkpointTextScale` environment value the app root publishes and applies `UiFontScale.font(basePt:scale:)`; (2) UIKit: `UiFontScale.apply(to:scale:)` walks a `UIView` tree (UILabel / UITextField / UITextView / UIButton titleLabel), captures each font's original point size on first pass in an associated object keyed `"linkpoint.baseFontSize"` — the same key string as the pc's client property — re-derives from that original on every later pass, and returns the count. |
| Whole-frame application (`Main.kt:4991`) | The app root already publishes the scale for the whole tree (`LinkpointApp.swift:60`: `.environment(\.linkpointTextScale, bridge.accessibilitySettings.textScale.multiplier)`); this cycle wires the two root surfaces through the token: `LoginView` (all 18 font sites) and the connected session header in `LinkpointApp.swift` (`sessionHeaderSection`). |
| Persistence | Per account already (D144.1): `AccessibilitySettingsStore` writes `text_scale=` into the per-account `accessibility-settings.txt` file (cycle 43); the bridge republishes on Apply, so the tree follows live. |
| Settings UI | The Accessibility sheet's Text size picker (cycle 43) already surfaces it; no new row, no visible-string change. |

## Test vectors (mirroring the pc SelfTest vector)

- V-FS-1: `UiFontScale.scaledSize(12, scale: .large) == 15`.
- V-FS-2: `UiFontScale.scaledSize(12, scale: .system) == 12`.
- V-FS-3: `UiFontScale.scaledSize(12, scale: .extraLarge) == 18`.
- V-FS-4: `UiFontScale.scaledSize(16, scale: .large) == 20`
  and `scaledSize(16, scale: .extraLarge) == 24` (spec §10
  T2/T3).
- V-FS-5 (no compounding, UIKit walk): `apply(to: view,
  scale: .extraLarge)` twice on a 12 pt label leaves it at
  18 pt; `apply(to: view, scale: .system)` restores 12 pt
  exactly. Vectors-only until a UIKit font host lands
  (D144.5) — the walk's capture logic is pinned by text
  vectors in `vectors.py` (R53i), not by a runtime run.
- V-FS-6 (no compounding, SwiftUI token): `.linkpointFont`
  re-derives from the base point size on every render, so
  repeated scale switches cannot compound — structural, by
  construction; SYSTEM renders the base size exactly.

## Decisions (D144.1–D144.6)

- D144.1 — persistence: the scale already persists per
  account in the accessibility-settings file store (cycle
  43). No duplicate UserDefaults copy is created — one
  source of truth. The cycle-144 brief's UserDefaults line
  is answered by the existing per-account store, the same
  pattern family as `CameraPresetStore` /
  `LanguagePreferenceStore`.
- D144.2 — NOT Dynamic Type as the mechanism: the trunk
  behaviour is an explicit scale, so Dynamic Type is never
  wired as the mechanism. Dynamic Type still applies ON TOP
  of the shell multiplier (D-A11Y-1 / O347.2, preserved):
  the token builds its `Font` through `UIFontMetrics`, so a
  base size is first multiplied by the shell scale and then
  scaled by the device's Dynamic Type category.
- D144.3 — no compounding: structural on the SwiftUI side
  (each render re-derives from the base point size) and by
  original-capture on the UIKit side (associated object,
  never overwritten after first walk).
- D144.4 — NO visible string changes: no string is edited
  anywhere in this cycle. The LoginView catalogue case
  question (D143.2 — catalogue "Avatar Name" vs literal
  "Avatar name") is untouched; only `.font(...)` calls
  become `.linkpointFont(...)` with the same base sizes
  (largeTitle 34, title2 22, body 17, subheadline 15,
  footnote 13, caption 12 — Apple's semantic sizes).
- D144.5 — UIKit walk has no live host: the tree today has
  no UIKit font host — the only UIViews are the `WKWebView`
  in `JoinWebView` (web content, not shell type) and the
  `WorldSurfaceView` accessibility container (no font) — so
  `apply(to:scale:)` is verified by vectors only until a
  UIKit font host lands; the first Xcode build confirms it.
  No font is guessed for the web view.
- D144.6 — remainder: buttons, sheets, and every other
  surface keep their semantic fonts until the K19
  typography-token pass (O-U74-IOS-1); the token exists for
  them to adopt. The login screen + session header are the
  whole-UI first step, matching the pc's whole-frame call.

## Renderer / UI remainder

- None from this slice: font scaling is shell type only.
  The Metal world view does not exist yet (O116.5), so no
  in-world text is scaled by this chunk — nameplates and
  the 3D HUD take the token when they land.

## Apple proof (first Xcode build)

- `UiFontScale.swift` compiles; the `.linkpointFont`
  modifier resolves against the `linkpointTextScale`
  environment key; `Font(UIFont)` + `UIFontMetrics` behave
  as documented.
- LoginView renders at SYSTEM exactly as before (same
  base sizes); Large / Extra Large visibly scale the
  login chrome and the session header; Apply in the
  Accessibility sheet re-renders live.
- The UIKit walk: first run against a real UIKit font
  host, when one lands.
