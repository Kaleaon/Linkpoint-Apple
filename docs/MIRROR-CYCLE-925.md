# Mirror cycle 925 (iOS): studio-plan session quote seam

Apple 6855e79d..1d50a8c3 is s1774 studio-plan texture quote (iOS origin, verified-already). Android 9004eb7b..330bc911 is one GroupActiveRoleCard extraction; live head since moved to 98296cc4 (merge/test/compile-fix only), no iOS contract. CI 1d50a8c3 + 6855e79d Lint/Swift Lint/Appetize all completed/failure standing class.

Landed the s1774-owed session quote seam: CommerceInventoryStore.requestTextureUploadQuote(name:description:) with Android's default description "Uploaded from Linkpoint" (StudioPlanRezzer.kt:735-738,779-782 @98296cc4), delegating to the existing requestNewFileAgentInventoryQuote as texture/texture at the image kind's expected cost (10), Textures folder typeDefault 0, full next-owner mask — step 1 only, no bytes, no charge. quoteStudioPlanLocalTextures(plan:sessionEntries:) supplies that seam to StudioPlanQuotePolicy, so the wizard/coordinator quotes through the real session instead of an injected stub. Wizard sheet, .pfs picker, and rez coordinator remain owed; no wire path invented. 2 XCTest (no-session failure, empty-plan summary without a session).

UNVERIFIED-ON-APPLE (no Xcode): swift_balance + python replica only; XCTest added for CI.
