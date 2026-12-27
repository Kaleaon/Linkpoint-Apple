# Mirror cycle 1128 (iOS) - shell tab badge host

Origin check: Apple 8d70f061 (c1127 badge clearance) ..
0977a245 (s2040 terrain Hi-Z) are genuine iOS-origin
landings, not duplicated. Android 3f34785d..4d999eea is
one locale-only commit (people/inventory/desktop use the
active UI locale); no new iOS contract.

Landed: ShellTabBadgeHostLayoutPolicy composing the
c1127 clearance and s2021 surface verdicts (hidden badge
reserves nothing and centres the icon; visible badge
reserves top/end clearance inside the key, shifts the
icon start-ward, Winamp zero offset centred, RTL flips),
plus ShellTabBadgedIconView, the SwiftUI host rendering
it (opaque calibrated fill supplied by the caller,
trailing-edge clearance, 44 pt minimum key, unread
accessibility label). Tab-strip caller adoption (live
counts, theme pair, font scale feed) is queued.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
