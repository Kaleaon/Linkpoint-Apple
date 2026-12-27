# Mirror cycle 1127 (iOS)

Android 89797bdf (Winamp compact badge clearance, merged
at 92473dc8) mirrored to iOS. Apple 7b56bef3..182be86a
was s2038's own chamfered-dot work and e711d5d2 s2039's
capsule endcap inset; neither duplicated.

`ShellTabBadgeClearancePolicy` in
`Linkpoint/ChatLinkUnreadPolicy.swift` (beside the s2021
badge surface policy): top clearance 5 pt plus half the
16 pt badge-height growth above 1x font scale; end
clearance 8 pt normally, but compact icons (<= 16 pt)
reserve 16 pt, +5 for two-digit badges, +10 for 99+,
scaled by 0.4 of the font-scale excess, capped at 32 pt.
Badged-icon x offset defaults to a 17 pt start-ward shift
(sign flips in RTL); Winamp configures 0 so its transport
icons stay centred. iOS parameters: points, single touch
window, clearance reserved inside the tab key so the
44 pt touch target and safe areas never shrink.

XCTest vectors in `ChatLinkUnreadPolicyTests.swift` carry
the Android values (16/21/26/31.2/32 compact ends, 8 pt
non-compact, 5/9/13 tops, Winamp-centred offset).

Owed: SwiftUI badged tab icon host adopting the policy
(reserved clearance + offset + badge/pip/bevel geometry),
on-device verification. UNVERIFIED-ON-APPLE (no Xcode).
