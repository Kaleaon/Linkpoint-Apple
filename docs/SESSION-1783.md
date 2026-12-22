# Session 1783 - Desktop chrome app-root adoption

CI 88b7cd86 (c931 wizard) and dcd99c3d (s1782 host):
Lint, Swift Lint and Appetize all completed/failure
(standing class). Android 91fa27ef..d4f9ded9 ahead 17:
Stitch merges, test fixes and verbatim extractions,
no iOS contract.

Landed app-root adoption of the s1782 chrome host:

- DesktopMenuActionRoutingPolicy appended to
  DesktopShellControls.swift: exact-counterpart
  mapping from DesktopMenuAction / floater ids onto
  ShellCommandRouter commands (snapshot, settings,
  appearance, outfits, AO, world map, build studio,
  parcel, diagnostics, inventory/radar floaters).
  toggleSit needs live sitting state and fails
  closed without it. Actions with no router command
  stay unrouted, disclosed, never approximated.
- DesktopChromeRootView appended to
  DockedPanelHostViews.swift: owns the
  desktop_floaters_enabled preference (Android key
  verbatim, opt-in default off), DesktopModeGate
  width verdict via background GeometryReader +
  preference (no layout-forcing GeometryReader on
  content), 30s clock refresh only while enabled
  (Root.kt:1334-1340), telemetry derivation, menu /
  dock / floater-pill dispatch into the router, and
  connected-only nearby-chat forwarding
  (Root.kt:1371-1376).
- LinkpointApp wraps ContentView in the root view,
  feeding live connected state, minimap region name
  and SocialChatStore.sendChatLine.
- 2 XCTest: routing table + fail-closed sit,
  root gate / chat gate / clock format.

Owed: balance + fps telemetry sources, sitting
state feed, balance/cam-HUD tap targets, unmapped
menu actions, floater entries/dock active states,
scene adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM; balance +
replica only).
