# Session 1738 (iOS) - mouselook visibility selector

Apple head ea057c73 (s1737 Texture Refresh); CI there
Lint completed/failure, Swift Lint + Appetize pending;
68b7e124 Lint failure, rest queued. Android
9971412c..938a6d76 ahead129 Stitch merges/theme/CI/
refactors, no new bounded iOS contract taken.

Landed the c895-owed selector: catalog
shell.controls.mouselook_self_visibility_* 7 keys x11
verbatim Android settings_mouselook_self_visibility_*
@938a6d76 (6255->6262, pre-existing unchanged,
77/77 verbatim), typed
L10n.Shell.Controls.mouselookSelfVisibility* + allKeys,
MouselookSelfVisibilityLabels seam (Android order,
per-field English degradation incl. U+FFFD refusal),
and a Controls Form section in WorldInputSettingsView:
segmented Picker bound to MouselookSelfVisibilityStore
(load on appear, save on change; pick filter already
loads the store), summary footer, 48 pt floor,
controls_mouselook_visibility_picker identifier.
4 XCTest. Texture Refresh caller/catalog still owed.
UNVERIFIED-ON-APPLE (no Xcode here).
