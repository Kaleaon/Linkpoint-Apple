# Session 1955 — nearby chat toast border policy (Android wave43 a9360ba4)

Android delta since 9583734b: ahead 3 (05a0444e mcpSchema
classpath, a9360ba4 wave43 gate fixes, a58795fc Spotless CI).
Taken from a9360ba4: M3_EXPRESSIVE nearby-chat toast border
moves STANDARD_UNFOCUSED -> NONE in
LookResolver.worldChatChromeFor, joining STARGATE_COMMAND and
LEFT_RAIL. Other wave43 arms (metro callerBorder presence,
mixer 48dp wrapper, entity-button text-layout semantics,
voice FGS resync, notification IPC dispatcher, Collada SAF
error) queued, not folded in.

iOS audit at e8edc3cb: no toast-border seam (search 0);
WorldChatBarGeometry.border is the chat BAR border, a
different surface (pipBoy/stargate/m3 all draw there).

Landed: NearbyChatToastBorderPolicy in
WorldChatBarGeometry.swift — exhaustive over the 17 iOS
NavChrome cases: none (stargate/leftRail/m3Expressive, nil
stroke plan = Android null BorderStroke), bevelTransparent
(winamp/win95, present 0.5pt stroke at alpha 0),
standardUnfocused (remaining 12 incl. pipBoy; width nil =
host control-border width, caller borderAlpha sanitised
0...1, non-finite 0). XCTest x3 appended to
SheetPaneTitlePolicyTests.swift.

Defects / owed, flagged not copied: Android
BRUTALIST_HUD/CYBERPUNK_CONTRAST_CLAMPED/SKEUOMORPH_CONTROL
arms have no iOS NavChrome case (17 vs 21) — land with
those chromes, not invented here. Android standard arm
contrast-clamps via ResolvedLook.borderStroke; iOS host
must apply equivalent clamping to its unfocused colour or
parity is incomplete. Toast pill host call site applying
the plan still owed. UNVERIFIED-ON-APPLE (Linux sandbox,
no Xcode); CI on e8edc3cb/fea774d5 all failure standing.
