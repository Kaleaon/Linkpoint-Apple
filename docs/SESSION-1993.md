# Session 1993 - Script-dialog wireframe chrome

Android fe1e84c6 (script-dialog modal controls
aligned with Brutalist layout tokens,
SystemDialogSheetHost.kt read live at f9218c0a)
mirrored as a pure policy, since iOS has no
macro-record / Active-History tab / history host
yet (ScriptDialogView is the single-dialog card).

Landed:
- Theme.swift: ContrastSafeContainerColors +
  LinkpointScheme.opaqueContainerColors(tone:)
  for all four ContainerTones (Android Theme.kt
  opaqueContainerColors) -- the opaque AA pair
  iOS lacked (only subtleContainerTint existed).
  LinkpointRGB has no alpha, so opacity is
  structural.
- ScriptDialog.swift:
  ScriptDialogWireframeChromePolicy --
  recordingPlan (wireframe+recording opaque
  tertiary pair, dot onTertiaryContainer;
  recording alone tertiaryContainer 0.28 alpha;
  idle surfaceContainerHigh/onSurface both
  chromes), tabPillPlan (selected+wireframe
  opaque primary pair; selected alone
  primaryContainer 0.26 alpha; unselected
  surfaceContainerLow), historyBadgePlan
  (surfaceContainerLowest), default border =
  usesWireframeHudChrome on pills + badge,
  8 pt dot rectangle iff sharp corners
  (statusDotShape keys on CornerProfile.SHARP,
  separate from wireframe chrome), 48 pt min
  control height, Android identifiers verbatim.
- XCTest x6 in SystemDialogPolicyTests.swift
  mirroring Android's Brutalist vs Liquid Glass
  contract arms.

Queued behind it: Android 955b3528 horizontal
scroll strips + audioCombinedClickable,
ce06d5f7 soft-key capture-exit/WebView back
(D-pad surface; iOS hardware-keyboard/VoiceOver
translation owed), PipBoy rail host, macro/tab/
history host consuming this policy.
UNVERIFIED-ON-APPLE (no Xcode here).
