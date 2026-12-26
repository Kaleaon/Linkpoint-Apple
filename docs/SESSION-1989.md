# Session 1989 - adaptive sheet body height

CI 1024540e and 8e762fae all completed/failure
standing. Android delta since d22d70f8 ahead0.
Queued sheet e0f244df taken (425aa110 localized
errors spans 23 files, playlist HLS f8e0c37c and
region-transition ea360ba8 remain queued).

Android resolveAdaptiveSheetBodyHeightPolicy /
resolveAdaptiveSheetListSizingMode
(CompactLayoutPrimitives.kt): unified scroll always
bounded-bottom-sheet clamp (window*fraction, at
most maxHeight default 620, at least 240; maxHeight
alone for non-positive window height); trailing
side sheet fills drawer height; centered modal
unbounded (host modal ceiling governs); bottom
sheet clamped. Lists: fill weight / wrap weight /
bounded cap (default 360, optional wrap weight on
bottom sheets only when unified scroll inactive).

iOS audit at 1024540e: archetype presentations
(c1056) + compact-height unified scroll (s1941)
exist, no body-height/list-sizing resolver (code
search 0). Landed AdaptiveSheetBodyHeightPolicy in
SheetPaneTitlePolicy.swift mirroring the Android
vectors exactly (544/620/240/760, unified 306),
nil effective height for Dp.Unspecified, non-finite
inputs falling back to Android defaults. XCTest x6.

Owed: sheet-host wiring (presentation + unified
verdict into frame/detent + list layout, no double
clamp with BottomSheetTopInsetPolicy.maxHeight),
425aa110, f8e0c37c, ea360ba8, disabled-surface /
floaters / segmented / chip hosts, SeeAVs, badge,
background host, on-device. Mac sheet-height seam
owed at gate, staged-only. UNVERIFIED-ON-APPLE.
