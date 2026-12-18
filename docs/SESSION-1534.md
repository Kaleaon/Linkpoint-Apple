# Session 1534 — stored always-run RLVa notice gets a host surface

CI verdicts at audit: 113df7ea (1533) Lint-workflows
SUCCESS — guardrails 7-13, masked behind guardrail 6 on
the previous heads, all pass; Swift/Appetize pending.
0ed2d705 (1532) Lint FAILURE was the guardrail-6
maxTouchDistanceMeters item s1533 fixed.

Gap found by unwired-policy audit: `alwaysRunRestrictedNotice`
is carried by `setAlwaysRunDecision`'s rejectLocked case
into `RenderingSettingsStore.rlvaRunSitNotice`, which is
set on a rejected Always Run enable and cleared on allow /
restriction lift — but no view ever read it, so the user
who flipped the Quick Prefs Always Run switch under
@alwaysrun=n got a silently reverting switch and no
explanation. (The movement-pad run button is disabled
while locked, so Quick Prefs is the surface where the
rejection can happen.)

Fix: Quick Prefs shows the notice under the Always Run
row while `rlvaRunSitNotice` is set, via the new
`RlvaRunSitLockPolicy.localizedAlwaysRunRestrictedNotice(locale:)`
(nil locale = shipped English byte-for-byte) and catalog
key `shell.rlva.always_run_restricted_notice` in all 11
locales (machine-quality, no passthroughs; catalog
4614 -> 4615, pre-existing entries parse-unchanged),
typed constant + allKeys. The stored-notice contract and
its existing test are unchanged; display assertions added
beside it. No baseline change: the new policy symbol is
wired from the Quick Prefs host.

Verification: anchor assertions, swift_balance, catalog
parity 11/11 and pre-existing-entry equality.
UNVERIFIED-ON-APPLE (Linux, no Xcode).
