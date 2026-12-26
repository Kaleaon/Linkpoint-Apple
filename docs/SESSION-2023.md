# Session 2023 - segmented-bar remainder reservation

CI 2d46cf51 pending x3; 89a30eac Swift pending,
Lint queued, Appetize cancelled. Android
5dfa0885..153cdf05 ahead 156. Taken: 7934b5fd
"Reserve segmented bar remainder pixels for intrinsic
label widths" (ThemedSegmentedSubViewBar
computeSegmentedBarWidthsPx + SegmentedBarWidthsTest).

iOS audit at 2d46cf51: SegmentedBarWidthPolicy.widths
(Theme.swift, s1984) still spent the equal-split
remainder on leading slots and only accepted the
balanced split when every intrinsic width fit its
leading-biased slot; a later label needing the extra
point fell through to the uneven-fill arm even when a
balanced allocation existed.

Landed the Android rule verbatim in whole points:
maxEqual = baseEqual + (remainder > 0), required =
labels wider than baseEqual; when required <=
remainder and every intrinsic <= maxEqual, reserve
remainder points for those labels first and spend
any discretionary remainder on leading slots. The
uneven-fill fallback is unchanged (never narrower
than intrinsic). XCTest pins the Android numbers
([64,101,64]@309/4 -> [100,101,100];
[64,64,101]@310/4 -> [101,100,101];
[64,101,101]@309/4 -> [76,113,112]) plus the
exhaustive 1...5 / spacing 0...2 / available 1...24
balanced-whenever-possible sweep.

Owed: segmented host wiring, card-stack/tab/
transcript/chat-bar/estate/material hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
