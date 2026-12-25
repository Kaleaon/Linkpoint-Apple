# Mirror cycle 1042 — iOS leg

Target: Android 8735b292..0a5adade / Apple
a73a0576..442c6f27 (s1922 multiply/screen material
selection + s1923 tab-indicator suppression, both
verified-already, not duplicated). Queued genuine
delta taken: Try-on revert per-item attachment points
(Android 822a9aaf); AO reconcile 53f3391c, audio-cache
c1b33db6, hypergrid COF 1fb1cd49, unloaded-move
fcf8348f, pipboy rail ef97aa45 remain queued, not
folded.

iOS audit at 442c6f27: code search finds no try-on /
hypergrid session seam (docs only), so this lands the
pure policy half in Outfits.swift:
TryOnRevertAttachmentPolicy — sanitizedPointId
(max(0) & 0x7F, add-flag bit never a point),
attachmentPoint target-key > item-key > 0 resolution
OR-ed with 0x80, restorePlan skipping currently-worn
snapshot entries, point map keyed by both link target
and item id, fallback records only for point > 0.
Session bridge still owns snapshot/current sets, the
attach gate (on the sanitized point), blocked-slot
reporting, and batch transmit when the try-on seam
lands. No macOS shell code copied; wire values are
platform-independent, shell stays touch/single-window.

XCTest TryOnRevertAttachment1042Tests x3.
UNVERIFIED-ON-APPLE (no Xcode here).
