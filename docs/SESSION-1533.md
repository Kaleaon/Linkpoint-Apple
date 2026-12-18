# Session 1533 — policy-reachability guardrail: maxTouchDistanceMeters wired from hosts

CI verdicts at audit: 0ed2d705 (1532) Lint-workflows
FAILURE (job 155455164873), Appetize/Swift queued;
00f6cbb2 (1531) Lint FAILURE, Swift FAILURE, Appetize
cancelled. The Lint failure is guardrail 6, policy file
reachability, identical on both heads:

    ERROR: Unwired policy symbol count (1879) exceeds
    max_unwired_policy_symbols ceiling (1878).
      - Linkpoint/RlvaSharedFolderPolicy.swift::RlvaRestrictionStore.maxTouchDistanceMeters

Localization lint itself passed (0 errors) — the s1532
catalog key is clean. The symbol was unwired because its
only production caller was `farTouchBlockedNotice` in the
same policy file; the ratchet counts a symbol wired only
from a live non-policy caller, and growing the baseline
is exactly what it forbids.

Fix, following the `touchAllowed(maxTouchMeters:)`
precedent in the same file: `farTouchBlockedNotice` now
takes the limit value (`maxTouchMeters: Float?`) instead
of the store, and both hosts read it at the seam —
quick-touch dispatch (`rlvaStore.maxTouchDistanceMeters()`)
and the pick-card / desktop-menu Touch gate
(`commerceInventoryStore.rlvaRestrictions.maxTouchDistanceMeters()`).
Behaviour is unchanged: same limit derivation, same gate,
same localized/English notice. Tests pass the read limit
the same way. Unwired count returns to the 1878 ceiling
with no baseline change; guardrails 7-13 were masked
behind this failure and get their verdict on this head.

Verification: anchor assertions, swift_balance, symbol
present in two non-policy callers and only as definition
+ doc mention in the policy file. UNVERIFIED-ON-APPLE
(Linux, no Xcode).
