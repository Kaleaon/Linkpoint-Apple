# Session 1454: BuyLand commerce-confirmation host

CI verdicts first: 9fd16c20 (s1453) Lint success,
Appetize cancelled, Swift Lint & Format queued;
e0383cb3 (s1452) Lint success, Swift + Appetize queued;
main had moved through mirror cycle 714 (75e5b877,
landmark favorites unbound guard) and merge-sweep
#316 to 409c674c, its three runs queued/pending.

Chunk (G-701-1 remainder): BuyLand is one of the four
irreversible L$ flows named by mirror cycle 700
(BuyLand, SellLand, LindenPayment, ObjectBuy), and
BuyLandSheetView — hosted since the Stitch merges —
was the only hosted one without
`linkpointCommerceConfirmation` (code search: only
ShoppingSheetsViews and LindenPaymentModal used it).
Swipe could abandon the sheet mid-flow, there was no
warning border, and Escape had no blocked feedback;
the explicit Cancel was already disabled while
submitting.

Fix: wire the modifier exactly as the ObjectBuy host
does — canDismiss = !submitting, submitting passed
through, blocked dismissal surfaces the existing
"Submitting Purchase…" line in the sheet's banner
(no new string). Escape dismissal still runs
onDisappear, which cancels covenant tasks, matching
the Cancel button. SellLand remains unhosted: there
is no sellLand parcel-admin action or sell verb seam
in the shell yet, so nothing was invented for it.

One XCTest pins the host dismissal composition
(idle explicit/Escape only; submitting nothing
dismisses, Escape blocked-feedback).

Verification: python replica of the dismissal
composition, `swift_balance` via vectors.py import
on touched Swift, exact-anchor subs, tree/commit
readback. No Xcode in this sandbox —
UNVERIFIED-ON-APPLE; on-device swipe/Escape/
VoiceOver check on the Buy Land sheet still owed.
iOS shell wiring of the cycle-700 contract, Android
already has it, nothing to mirror.

Catch-up: SellLand host (needs sell verb seam),
G-702-1 texture/landmark-insertion/Pencil hosts,
G-693-1 renderer host, burst #1546, on-device
badge/transcript VoiceOver + Face ID/kicked banner.
