# Mirror cycle 697 — iOS leg (origin)

Origin delta: Apple ef16368e..b8e5a632 is session s1426 —
G-696-1 wearable guard host wiring in ShapeStudioSheet
(category chips/sliders/reset/save lock while save-or-sync,
tap-time snapshot drives request + savedBaseline) plus
SwiftFormat fixes in the c695/c696 test files. iOS-internal
shell wiring + CI conformance; nothing for other shells to
mirror (the wearable contract itself landed c696).

Queued parity advanced instead: Android burst remainder
PR #1558 ParcelEditDraft, translated to iOS parameters as
`ParcelEditDraftPolicy` (pure Foundation) + XCTest:
11 tracked fields, revert-to-baseline clears dirty, clean
fields sync / dirty fields preserve on reconcile, conflict
only when the server changed a dirty field away from the
draft (convergence and coerced negative pass price are not
conflicts), parcel-switch pending/dismissed/third-parcel
rules, keep-local / reload / discard-and-load resolutions,
scoped clear syncing to the confirmed snapshot (Android
old-baseline clear defect not copied), 4 m retry bounds.
iOS parameters: one draft per presented sheet (@State,
single-window touch), dirty sheet disables interactive
dismissal and prompts Apply/Discard/Keep Editing, toolbar
Apply gated by can-manage + dirty, inline top-of-form
banners that never steal VoiceOver focus.

Not a duplicate: ParcelAdminGatingPolicy gates who may
manage a parcel; no iOS draft/dirty/conflict state existed.

G-697-1 owed: host wiring — parcel sheet @State draft,
ParcelProperties feed into reconcile, ParcelUpdateFlags
bit mapping from base for scoped clear, banner rows,
confirmationDialog, apply path with typed feedback and
honest disconnected/wrong-parcel/unauthorized refusal.
Also still owed: G-695-1 remainder IM/group transcript
hosts, burst remainder #1486 lookbook / #1491 themed
dropdown.

UNVERIFIED-ON-APPLE (no Xcode here; balance + replica
vectors only).
