# Mirror cycle 1032 (iOS) -- split-specular allowed set pin

CI b103931d Lint completed/failure (standing), Swift
Lint + Appetize queued. Android 74799b29..510e3782
ahead 4: 23aeefa6 luminance pin (landed s1910),
850a96bb + 510e3782 gates/layout/localization churn
with no iOS contract, a35df814 split-specular pin.

Android a35df814: IMG_TRANSPARENT joins the split-
specular sentinel refusal list in either key slot,
and blank / default-avatar stay allowed (real
fetchable textures), matching the luminance-bump
caches' disallowed set.

iOS audit at b103931d: transparent refusal was
already pinned in either slot (session 1868,
testSplitSpecularRefusesSentinelSourceIds1868), but
nothing pinned the blank/default-avatar allowance
for SplitSpecularSentinelPolicy -- exactly the drift
Android just closed.

Landed: that test gains blank (FaceAppearance.blankId)
and default-avatar predicate-false, hasDisallowed
false, and mayPack/mayUpload true in either slot
(plus blank+default together); the policy comment
names the allowance. No behaviour change -- pin only.
iOS has no split-specular pack/upload cache yet; this
seam is what that cache must consult, in the single-
window touch shell exactly as in any other host.

Mac split-specular seam owed at the staged gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
