# Session 2039 - capsule endcap inset

Android delta since ac846ca3 audited (12 commits to
92473dc8): mesh-physics cache bound, terrain Hi-Z
gate, launcher active-layout, Winamp badged-icon
clearance, and 903839ef capsule endcap inset.
Taken: 903839ef. Inner content of a full-pill
frosted capsule bar (liquidGlass / orbitalHud only,
Android usesFrostedCapsuleFloaterCorners) must clear
the semicircular endcaps: clearance
r - sqrt(v * (2r - v)) for radius r = barHeight/2
and clamped vertical inset v, rounded up. iOS had
no endcap policy (search: capsuleBar 0,
usesFrostedCapsule 0), so capsule dock rows could
clip leading/trailing items into the arc.

This session: CapsuleEndcapInsetPolicy in Theme.swift
(usesFrostedCapsuleCorners, endcapHorizontalInsetPt,
barHorizontalPaddingPt routing capsule vs base),
garbage inputs sanitised (non-finite height -> 0,
non-finite vertical padding -> full-radius
clearance, base floored at 0). XCTest pins the
Android heights (48/52/60/64, v 0/2), centreline
zero, capsule-only routing incl. glass-but-not-
capsule chromes, and garbage arms.

Owed: capsule dock / menu / inline-chat hosts
feeding bar height + vertical padding into
barHorizontalPaddingPt (Android DesktopChrome
menu/taskbar/chat call sites; iOS has no desktop
taskbar width-cap arm), Winamp compact badge
clearance 89797bdf, on-device. CI at probe:
182be86a queued/pending x3, 7b56bef3 cancelled x3.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
