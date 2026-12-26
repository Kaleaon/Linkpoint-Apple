# Session 1986 - Zen preserves desktop floaters host

Android head unchanged since 0a6567a1 (ahead 0); CI
19c6d681 Lint x2 completed/failure standing, Appetize
in progress; 1a7b0b5b + e23fa7cd all failure standing.
Took queued ba2bfc4f (Preserve DesktopFloatersHost in
Zen): Root previously unmounted the floaters host in
Zen, losing floater state; now the host stays mounted
and receives the real zen flag, while the desktop More
modal inside it is suppressed during Zen.

iOS audit at 19c6d681: shouldUseDesktopFloaters /
shouldShowDesktopMoreModal code-search 0; no
DesktopFloaters host yet. RootMcpNavPolicy already
carries the sibling split-cockpit Zen gates
(useSplitCockpit unmounts in Zen). Landed beside them
in McpControlTeleportUiPolicy.swift (existing file, no
pbxproj change): useDesktopFloaters(isWorldTab:
pocketModeEnabled:isDesktopFloatersMode:) with Zen
deliberately not an input, and
shouldShowDesktopMoreModal(desktopMoreModalOpen:
isZen:). Both recorded in
scripts/policy-reachability-baseline.json until a
floaters host consumes them. XCTest matrix in
testRootNavAndSplit. The ba2bfc4f secondary-inventory
arms (dispose secondary panes on pack switch / backup
restore; open-visible instead of open-floating) have
no iOS inventory-pane host and stay queued.

Verification: python replica 8/8, swift_balance
([],0) x2 via vectors.py import, baseline JSON parses,
no trailing whitespace. UNVERIFIED-ON-APPLE (no Xcode
on this VM).

Catch-up: desktop floaters host wiring (mount per
useDesktopFloaters, pass real zen to viewport, More
modal per shouldShowDesktopMoreModal), secondary
inventory lifecycle, playlist HLS f8e0c37c,
region-transition ea360ba8, sheet e0f244df,
segmented/chip hosts, SeeAVs, badge grouping,
background-notification host, on-device.
