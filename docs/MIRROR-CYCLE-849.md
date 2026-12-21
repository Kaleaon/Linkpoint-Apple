# Mirror cycle 849 (iOS): mic recorder shell policy

Apple `dfd0d972..543ba699` is iOS-origin (s1679 chat-assist
collapse, Android `86f23a98`) — contract out, nothing to
mirror in. Android `d609245e..382c0ad3` is a spotless-format
commit with no contract. This leg lands the cycle-848 staged
mic recorder shell (staged under the s1678 lock), the shell
half queued after cycle 847 landed typed mic failures with
no recorder surface. Android origin: mic recorder `6049d9a1`.

`MicRecorderShellPolicy` is a pure reducer in iOS parameters:
single-window sheet, AVAudioSession interruption/route-loss
pause keeping the partial capture, background finalize under
iOS lifecycle limits, microphone-permission denial, 0.5 s
empty-capture floor, 120 s cap auto-review, upload only from
review, cancel/reset. Appended to `VoiceParityPolicy.swift`
beside the cycle-847 failure policy (no pbxproj change).
No `upload_mic_*` catalog strings invented; the x11 keys and
sheet wiring remain queued.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
