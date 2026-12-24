# Session 1911 (iOS) -- segmented-meter RTL placement

CI 618a6e85 Lint completed/failure (standing), Swift
Lint queued, Appetize pending; b103931d Lint + Swift
Lint failure standing, Appetize queued. Android
510e3782..7cd02a62 ahead 51: Stitch merge train
(IAR/LRU bounds, MCP tier scaling, chime gating,
audio opt-outs, LCARS tabletop/IME, frosted scope,
tonal borderless, container-aware border clamping,
notification rotation, PBR aerial fog + transmission/
thickness packer) owed as their own slices.

Taken: b390a469 Mirror SegmentedMeter fill order in
RTL locales -- resolveSegmentedMeterSegmentLeftPx
mirrors logical segment placement right-to-left so a
partial fill grows from the leading edge, with
segments/index clamped, in all three corner styles.

iOS audit at 618a6e85: no SegmentedMeter seam at all
(code search 0, LagMeterPolicy has no placement
geometry). Landed SegmentedMeterPlacementPolicy in
LagMeterPolicy.swift: segmentLeft (exact Android
clamp/mirror arithmetic) + segmentLefts, pure
Foundation; the SwiftUI host supplies block width/gap
in points and layout direction from the environment,
VoiceOver order stays logical. XCTest pins partial
(5 of 15) active slots leftmost LTR / rightmost RTL,
empty/full slot-set reversal, single segment, narrow
clamped width, and out-of-range clamping.

Mac segmented-meter seam owed at the staged gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
