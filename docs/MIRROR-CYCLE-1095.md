# Mirror cycle 1095 (iOS leg)

Android f9218c0a..33abd6b1 (ahead 1): local-mesh SAF
pickers routed through `safeLaunch` — launch failure
clears the pending request and surfaces the localized
load-failed status instead of throwing
`ActivityNotFoundException`. Apple origin
2e752300..6e78cbfa (s1993 script-dialog wireframe
chrome) audited; s1994 landed 17a67116 mid-cycle and
queued this fileImporter arm.

iOS has no LocalMesh host and SwiftUI `fileImporter`
cannot throw on presentation, so the contract lands
as failure classification: `DocumentPickerFailurePolicy`
(`CocoaError.userCancelled` = silent cancel, every
other failure = surface + clear pending), routed into
all six fileImporter hosts. Four hosts previously
showed an import-failed banner on user cancellation
(Settings backup, custom theme, chat auto-replace,
shape XML); the studio-plan picker swallowed real
failures as cancels; asset upload already classified
correctly and now shares the policy. Non-cancel
studio-plan failure surfaces the load error while the
loaded plan survives (safeLaunch clears pending only).

UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.
Catch-up: LocalMesh host itself, fileExporter failure
arms (same classification owed), on-device.
