# Mirror cycle 794 — iOS leg

Android `678987b5..75767650` (88 commits, mostly CI/Stitch merges).
Genuine bounded delta taken: `2b85f794` canonical badge
localization (`shell_appearance_canonical_badge`, 11 locales).
Its four clipboard labels are Android `ClipData` labels with no
iOS pasteboard equivalent, so they are not mirrored. Apple
`f2cbcb26..ef1df986` is iOS-origin (s1606 InventoryView
compile/format layer, s1607 @shownames group-composer gate);
nothing to mirror out.

iOS gap: `LiveDesignPreviewCard` rendered family + CRT/Daylight
badges only — no Canonical badge at all. This leg adds
`shell.appearance.canonical_badge` (exact Android values x11,
catalog 4683 -> 4684, sorted), the typed
`L10n.Shell.Appearance.canonicalBadge` key, and the badge in
iOS parameters: shown between the family and CRT/Daylight
badges when the active layout pack is canonical (9 of the 17
iOS packs; swiss/brutalist/skeuomorph/cyberpunk are canonical
upstream but not yet shipped on iOS), primary accent, resolved
in the environment locale. `badgeLabels` gains a locale
parameter (default en) so the pure helper and the view agree.

Replica 11/11 against the Android patch; swift_balance
([], 0) x4 via vectors.py import. UNVERIFIED-ON-APPLE (no
Xcode; CI/Appetize owed).
