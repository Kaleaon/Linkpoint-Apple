# Session 1819 (iOS): studio-plan wizard preflight supplier

CI 0d5c81c6 Lint/Swift Lint completed/failure standing class, Appetize queued; 5a877687 all failure. Android 0a3f3aa2..1a5b5020 ahead2 (collectAsState migration + verbatim LoginFailedErrorCard extraction), no iOS contract.

Landed `StudioPlanPreflightSupplier` beside the s1802 closures in DockedPanelHostViews.swift: builds the wizard `preflightForPlan` closure from live snapshots the app already holds (ParcelSnapshot, self/active-group/group memberships, connection, rlvaAllowsRez input), mapping parcel flags/max/total prims and group powers (raw bit pattern) into `StudioPlanPreflightPolicy.evaluate` with requiredPrims = plan prim count. Unreported parcel flags map to no parcel, so preflight reports parcelUnavailable rather than a fabricated verdict. Android reference: BuildStudioSheet.kt:545 rlvaAllowsRez, RezStudioPlanWizardDialog.kt:173. The rez/cancel half still has no iOS session, so the s1816 entry stays hidden until a rez session supplies onRez; no restriction name invented for RLVa (no iOS canRez equivalent). One XCTest. UNVERIFIED-ON-APPLE (no Xcode here).

Next: rez-session onRez/cancel supplier (createPrim loop + progress/outcome), scene adapter/hooks, on-device. Mirror out: mac preflight supplier at gate.
