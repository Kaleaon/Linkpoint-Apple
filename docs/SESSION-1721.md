# Session 1721 (iOS) - mesh packaging quote error i18n

CI 84aafad7 + 2e6be36d: Lint, Swift Lint, and Appetize
all completed/failure. Android d5bbd617..040fe0b8:
9db6023b localizes the mesh-packaging-incomplete quote
error; 040fe0b8 decomposes oversized composables
(strings/test tags unchanged, no iOS contract).

Mirrored 9db6023b: catalog
shell.upload.error_mesh_packaging_incomplete 1x11
verbatim Android (6179->6180, pre-existing unchanged),
typed L10n.Shell.Upload.errorMeshPackagingIncomplete
+allKeys, and a meshPackagingIncomplete field on
UploadDecodeAndTaskCopyLabels with per-field English
degradation (blank/raw-key/stray-% fall back; English
byte-identical).

Wiring: iOS mesh readiness already requires a .mesh
inspection, so Android's throw site is defensive here.
requestMeshFeeQuote previously returned silently for a
not-ready mesh; it now surfaces the localized failure
(markFailed + meshConfigError, in-app locale) when the
inspection is not a packaged mesh, while a
packaged-but-not-ready mesh (stage/GLB) keeps the
silent return. Batch quote candidates are ready-gated
(inspection present), so no second site is claimed.

2 XCTest. UNVERIFIED-ON-APPLE (no Xcode here).
