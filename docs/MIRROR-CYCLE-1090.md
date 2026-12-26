# Mirror cycle 1090 (iOS) - COF link expansion policy

Apple origin since c1089: 91b9e6c7 (s1987, genuine:
additive-attach exemption narrowed to raw 0x80, Android
46fded2d). CI 91b9e6c7: Lint, Swift Lint & Format and
Appetize all completed/failure (standing).

Android 46fded2d..44e39e91 (head had moved to e1bcfe66
by leg time; the extra train is cyberpunk/HUD token
migration + merges, 05baf9da disabled-dimming queued):
genuine cbff4914 extracts COF link expansion
(expandAttachmentItemIdsWithCofLinks) from the
group/notecard handler, no behaviour change there;
425aa110 localizes controller error strings (queued,
string-host work); rest merges/CI.

iOS audit at 91b9e6c7: no expandAttachmentItemIds /
attachmentItemIds seam (code search 0); COF handling
exists (coordinator, stale/sync policies) but nothing
widens an attachment id set across COF links.

Landed AttachmentItemIdExpansionPolicy.expandWithCofLinks
in WearablesController.swift: empty input stays empty,
input order preserved, link entry in set adds target,
target in set adds entry, nil-target (non-link) entries
never expand, unrelated links ignored, dedupe. Host
owns COF lookup + AT_LINK classification (iOS
parameters: pure value policy, no UI/lifecycle surface;
touch/safe-area not applicable). XCTest mirrors the six
Android vectors plus the single-pass pin.

Defects flagged, preserved verbatim from origin:
expansion is single-pass, not transitive closure (an
added id does not trigger its own link); nil UUID is
not gated (host must not feed it, as elsewhere).

Owed: host wiring (session COF lookup feeding the
policy where Android calls expandAttachmentItemIds),
05baf9da disabled-dimming, 425aa110 localized errors,
playlist HLS f8e0c37c, region-transition ea360ba8,
sheet e0f244df, floaters/segmented/chip hosts, SeeAVs,
badge grouping, background-notification host, hover
host wiring + slider reconciliation, on-device. Mac
COF-expansion seam owed at gate, staged-only.
UNVERIFIED-ON-APPLE (no Xcode; replica + balance only).
