# Session 1537 — toast coalesce policy (c758)

CI verdicts at audit: 20844a62 (1536) Lint SUCCESS,
Swift/Appetize pending; 8d7275bf (1535) Lint FAILURE
(fixed in 1536), Swift/Appetize cancelled.

Chunk: land mirror cycle 758's staged ToastCoalescePolicy
(Android 21d097e0 parity). Two fixes in
NotificationPresentationCoordinator.enqueueToast:
1. In-window duplicates coalesce only onto a still-visible
   match; if it was dismissed, evicted, or auto-expired the
   new alert is presented instead of silently swallowed.
2. Coalesce identity now includes kind + source (simulator
   kind/senderId, DM partner UUID, group UUID) plus trimmed
   title/subtitle/body, so identical wording from another
   sender is a distinct alert and is not marked read by
   dismissing the visible toast.

6 XCTest mirroring the Android cases; pbxproj entries for
both files. SwiftPM discovers the policy via the Linkpoint/
path target.

Verification: anchor assertions, swift_balance, pbxproj
reference counts, decision replica. UNVERIFIED-ON-APPLE
(Linux, no Xcode).
