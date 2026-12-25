# Session 1917 - relative event-day stepping

CI 679922a2 Lint failure standing, Swift Lint and
Appetize pending; 53cbb687 Lint + Swift Lint
failure standing, Appetize queued. Android
16cc41cf..a4c32bfa ahead 166 (Stitch/Dot merge
train); queued slices remain owed. Taken:
4cd2af93, relative event date step labels.

Android verified live: in By Date mode the step
chips were relabelled Yesterday -> Previous day
and Tomorrow -> Next day, and their selected
state was forced false (only Today is selected,
at offset 0). stepEventDayOffset clamps to
GridSearchFilter EVENT_DAY_OFFSET_MIN/MAX
-365...365 (Models.kt); a step chip is enabled
only when canStepDays (connected, not searching)
and the offset is inside that bound.

iOS audit at 679922a2: GridSearchEventDayFilter
is an absolute picker (Upcoming/Today/Tomorrow/
In 2 Days/In 3 Days/Yesterday) with no By Date
stepping seam. Those absolute titles are correct
and unchanged.

Landed GridSearchEventDayStepPolicy in
GridSearchModels.swift: Previous day / Today /
Next day titles, minimum/maximum offset
-365/365, steppedOffset add-and-clamp,
canStepPrevious/canStepNext with the canStepDays
gate, isPrevious/isNextSelected always false,
isTodaySelected exactly at 0. Three XCTest
cases pin labels, selection, clamp, and enable
edges. Host wiring (By Date row + SLT readout
in the touch filter sheet) is owed, not claimed.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
