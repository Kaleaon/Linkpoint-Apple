# Session 1538 — policy ratchet after typing expiry (c759/c760)

CI verdicts at audit: c7cc4d6c (1537) Lint SUCCESS,
Swift/Appetize cancelled (superseded); 20844a62 (1536)
Lint SUCCESS, Swift/Appetize cancelled.

This session set out to land c759's staged
TypingPeerExpiryPolicy. Mirror cycle 760 landed the same
chunk first (93ffe25a: policy + SocialChatStore wiring +
5 XCTest + pbxproj), while this session's equivalent commit
was still unpushed — head moved before the ref PATCH, so
nothing was overwritten and the duplicate was dropped.

93ffe25a Lint then failed the policy-reachability ratchet:
wiring noteTypingEvent to the expiry policy gave
NotificationCenterPolicy.imTypingStart / imTypingStop live
callers, leaving their baseline entries stale (actual
unwired count 1875 vs ceiling 1877). This session advances
the ratchet: both entries removed from
scripts/policy-reachability-baseline.json and
max_unwired_policy_symbols lowered 1877 -> 1875. No code
change; guardrails behind the policy step were masked by
the failure and get their verdict on this commit.

Verification: baseline JSON parses, entry count equals the
new ceiling, parsed diff is exactly the two symbols plus
the ceiling. UNVERIFIED-ON-APPLE (Linux, no Xcode).
