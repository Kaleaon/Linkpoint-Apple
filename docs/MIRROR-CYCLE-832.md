# Mirror cycle 832 (iOS): upload decode + task-item copy error i18n

Origin: Android `7f9ab7a9` (image-upload decode errors,
3 keys x11) + `20c62856` (task-item copy result
reasons, 4 keys x11), the newest landing past
`b5e0d8df`. Apple head at leg start `9db1386e`
(s1659 AO test arg-order fix past c831 `56aa8fa8`).

Landed in iOS parameters (touch, single-window,
sheet/banner status strings resolved at event time
in the in-app locale; not a macOS copy):

- `Localizable.xcstrings`: 7 keys x11 locales
  verbatim from Android (`%1$s` -> `%1$@`, `\'`
  unescaped), catalog 4818 -> 4825, pre-existing
  entries asserted unchanged, placeholder parity
  asserted per locale.
  `shell.upload.error_{decode_image_file,
  open_image_file,selected_file_empty}`,
  `shell.world.unpack_copy_{delivery_unverified,
  no_copy_permission,no_permission,
  not_arrived_timeout}`.
- `LocalizedStrings.swift`: typed
  `L10n.Shell.Upload.error*` (3) +
  `L10n.Shell.World.unpackCopy*` (4), both
  `allKeys` extended.
- `SharedStateSimStatsPolicy.swift`:
  `UploadDecodeAndTaskCopyLabels` in the c831
  ReceiptLabels shape — English defaults,
  `localized(in:)`, per-field degradation (blank /
  raw-key / stray-% / placeholder-missing-or-
  duplicated / control -> English, so a
  placeholder-less locale never drops the file or
  item name), single-pass literal rendering.
- Tests: `testUploadDecodeAndTaskCopyLabelsAndDegradation`.

No fake caller: iOS has no single coordinator
emitting these reasons yet (unpack progress lives
in CommerceInventoryStore; the AssetUploadViews
decode failure is a bare string). Live adoption =
pass `localized(in:)` labels at those sites.
UNVERIFIED-ON-APPLE (no Xcode here; swift_balance
+ replica only).
