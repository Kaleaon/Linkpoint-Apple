# Mirror cycle 1064 (iOS leg)

Apple f17bdbf9..fea774d5 (s1953 camera-HUD border
inset + phototools floor 160->112, s1954 group-row
accessibility) verified already landed, not
duplicated. Android b8c6698d..9583734b ahead 13
(tablet-rail/particles/UDP-polling merges, CI);
no new iOS contract taken this leg. Android head
had moved to 05a0444e by leg time, unaudited.

Landed the c1061 staged PhototoolsHostSlotPolicy,
corrected against the s1953 floor: entry threshold
is the symbolic compactMinBodyHeightPt (now 112,
not the stage's stale 160), re-pin hysteresis band
is 112+8=120 (stage tests pinned 160/168; now
112/120, 24pt tab viewport at the floor). Policy
appended to SheetPaneTitlePolicy.swift beside
PhototoolsCompactBodyPolicy (already in pbxproj);
tests appended to SheetPaneTitlePolicyTests.swift.
Host seam: body slot = sheet height minus safe
areas and pinned header/footer; garbage sheet is
unmeasured (never unpins), garbage insets count 0,
over-spent chrome clamps to a real 0 crush;
segmented bar height via the 48pt floor, segments
scroll horizontally rather than crush below 44pt
safe-area width. previousUnpinned is host-owned
per sheet (reset on sheet identity change).

Owed: phototools host GeometryReader/safe-area
measure + bar frame/scroll apply, chat
wireframe/Pip-Boy exact-token border, stargate
strip exact 10, HUD preview merged semantics,
panel-width host, on-device. Hysteresis 8pt is
host-chosen with no Android counterpart -- verify
on device rotation. Mac phototools seam owed at
the staged-only gate.

Verification (Linux, no Xcode): swift_balance,
Python replica, readback. UNVERIFIED-ON-APPLE.
