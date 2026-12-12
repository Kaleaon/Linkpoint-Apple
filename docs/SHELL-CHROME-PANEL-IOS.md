# Shell chrome + themed panel policy (iOS, mirror cycle 468)

Android PR #122 (merge `34ca9f65`, feature head `6e710471`,
9 files +2249/-2702) extracted `ShellChromeState` in `Root.kt`
so every shell takes one state value instead of 12 repeated
parameters, and collapsed `ThemedToolPanel` to a single
skeleton driven by a resolved `PanelChromeStyle` token table
(`panelChromeStyle`) across all 17 `NavChrome` layout packs,
pinned by `ThemedToolPanelStyleTest`.

iOS form: `Linkpoint/ShellChromePanelPolicy.swift` (pure
Foundation policy, no SwiftUI) + 6 XCTest in
`ShellChromePanelPolicyTests.swift`.

- `ShellChromeState` mirrors the Android fields minus the
  Compose/host handles (`SnackbarHostState`, `ViewerHost`),
  which stay host-owned on iOS; `selectedTab` is the existing
  `DesignPackTab`, `isWide` is the horizontal size class
  (regular = tablet / landscape phone, single window), and
  host-supplied safe-area insets pad header/dock for notch and
  home indicator.
- `PanelChromeStyle` carries the colour/typography-free token
  half (rectangle shape set, container alpha, border width —
  incl. Stargate 1.25 and PSP/Compact 0.75 — elevated set of
  exactly five packs, top strip 4/2, spine, leading badge,
  divider, subtitle placement, close style and pinned icon
  size 13/18/default). Colours remain resolved from the live
  `LinkpointScheme` by the view, as `ThemedToolChrome.swift`
  already does; rewiring that view's per-branch bodies onto
  this table is the follow-up, not claimed here.
- iOS touch floor: close target is 44 pt minimum whatever icon
  size the pack pins; identifier stays `tool_panel_close`.

Also landed: duplicate `TeleportHistoryEntry` removed from
`RadarParity.swift` (identical fields/labels to the public
contract in `McpControlTeleportUiPolicy.swift`; no field
mutation anywhere; RadarParityTests construction unchanged).
This was the sole compile error in Appetize run 48907154037.

UNVERIFIED-ON-APPLE: no Xcode/Swift toolchain on the Linux VM;
verified by swift_balance + python token cross-check.
Appetize verdict owed on the landing commit.
