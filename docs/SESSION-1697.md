# Session 1697 - Chat Intelligence question punctuation

s1696 START (03:50 CST) went stale with no completion
line; its posture/always-run catalog chunk landed via
mirror c863 (d4b0693d, world_posture_controls_cd x11),
so it was not duplicated. CI d4b0693d: Lint workflows
success, Swift Lint failure class, Appetize pending;
77be2da3 same failure class, Appetize cancelled.
Android e1587293..724393a2 is verify/voice-race fixes,
no shell contract.

Took the smallest genuine slice of queued Chat
Intelligence aeaafdbe: Android
ExtractiveChatDigestEngine.isQuestion recognizes ASCII
?, full-width U+FF1F, and Arabic U+061F; iOS only
checked ASCII, so Japanese/Arabic questions scored no
question bullet, catch-up count, or smart-reply
question branch. iOS isQuestion now matches all three
(after the existing whitespace trim; question openers
unchanged), with XCTest coverage. The larger
aeaafdbe semantic-model + catalog x11 localization
(digest bullets, catch-up prose, 24 smart replies)
remains queued, disclosed not faked.

UNVERIFIED-ON-APPLE (no Xcode here).
