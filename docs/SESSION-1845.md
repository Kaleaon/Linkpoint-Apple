# Session 1845 (iOS)

CI f1f88f5a pending/queued x3; 6e16e302 Lint failure
standing, Swift Lint/Appetize queued. Android
15e73e1b..4de09776 ahead133 Stitch merge train (42
non-merge: chrome tokens/packs, guardrail and compile
fixes, roster eject controls, grid-search a11y); no
bounded iOS contract taken from it this session.

Landed the mirror cycle 978 staged chunk (staged
under the s1844 lock): PromotionDispatchStatus in
BuildStudioTextureLogic.swift plus
BuildStudioWorkingState.promotionDispatchStatus over
the same bound/dispatched counts c977 computes, wired
into the BuildStudioSheetView promoted-upload handler.
Full dispatch still claims the promoted status exactly
as c977; a partial or empty dispatch now replaces the
banner with its shortfall message (error styling,
polite-status announcement) instead of staying silent
behind the apply status; nothing bound leaves the
apply status untouched. Counts clamp, so a negative or
over-bound other-dispatched count cannot manufacture a
full dispatch. 1 XCTest covering nothing/full/
other-only/partial/none/clamped counts.

Still owed: deselect verb+signal (base verb first),
scene adapter hooks, on-device.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
out: macOS partial-dispatch shortfall surfacing owed
at the mac gate, in macOS parameters, never copied.
