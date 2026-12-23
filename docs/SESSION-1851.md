# Session 1851 (iOS): remaining guarded-host canDismiss feeds

CI 61299a62: Lint completed/failure (standing),
Swift Lint queued, Appetize pending. Android
bce15fdb..fee93dfd ahead 191 (Stitch train, icon
migration, offline PrimForge linear arrays) -- no
bounded iOS contract taken; this lands c983's owed
guarded-host audit instead.

Audit of every `interactiveDismissDisabled` host:
Appearance/LSL/Shape/Snapshot already fed (c983).
The rest now feed `linkpointSheetCanDismiss`
outside their chrome:

- Notecard editor: guard predicate extracted to
  `interactiveDismissPrevented` (single source for
  the guard and the feed; attachments/dirty/saving).
- Parcel info: draft guard lives in stage 1, chrome
  in stage 2 -- feed `!(editDraft?.interactive
  DismissDisabled ?? false)` after the chrome.
- Commerce confirmation modifier: feeds
  `dismissal.allowsSwipeDismiss` itself, covering
  every commerce sheet (buy/sell land, purchases)
  in one place; hosts already apply it outside
  the chrome.
- Rez studio-plan wizard: feeds `!isRunning`.

Nested-leak fix: SheetChromeModifier now resets
the environment to true for its content (both
modal and embedded branches). Before this, a
guarded sheet's feed would be inherited by nested
sheets (parcel access/owners/buy/sell/deed, the
notecard attachment picker), silencing their
genuine swipe-close cue while the parent guard
was up. Each nested host now starts unguarded
and feeds its own guard if it has one.

Owed: nested/programmatic marker plumbing, menu
close hosts (no SwiftUI signal), inventory undo
intake, deselect verb+signal (base first), scene
adapter hooks, hop-tour, on-device.

UNVERIFIED-ON-APPLE (no Xcode here).

Mirror out: macOS guarded window-close canDismiss
feed owed at the mac gate, in macOS parameters
(window close guard, no swipe/safe-area).
