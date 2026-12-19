# Mirror cycle 778 — iOS leg (landed c767 staged)

Lock clear: s1571 complete 359165ef (past coordinator brief
6823dc79; Apple f6e63b02..6823dc79 = s1568 Notecard CRLF,
s1569 catalog fallback, s1570 stale-expectation batch, plus
s1571 production fixes — all iOS origin, nothing to mirror in).
Android 3eef3a51..23437bc7 (5 ahead/0 behind): Publish
#657-#660 verification-metadata/robolectric test deps, #661
software-GL surface cap (Android GLES, no iOS Metal
counterpart) + drawer scrim test tap — nothing mirrorable.
Taken oldest staged queue item c767 (Android 609e42cc
PostGroupNotice disconnected send guard), translated to iOS
parameters: pure Foundation policy for a single-window touch
sheet — empty-subject first (trimmed), disconnected surfaces
host-supplied reconnecting copy directly with draft preserved,
disconnect-race failure mapping verbatim (blank copy never
matches), dismiss only on success. No composer, protocol
call, or localized string invented; notices remain
receive-only until the post-notice composer lands, which then
wires decision/failurePresentation/shouldDismiss and adds
shell.reconnecting.action_unavailable from Android
translations. Tests carry the s1567 canImport(LinkpointCore)
SwiftPM guard. pbxproj ids 02FE/02FF/038A/038B fresh-checked
free. Replica 8/8, swift_balance ([],0)x2.
UNVERIFIED-ON-APPLE; CI/Appetize is the proof.
Catch-up: land c768-c770/c772/c774/c777 staged; composer +
reconnecting key; parcel access search guard; on-device.
