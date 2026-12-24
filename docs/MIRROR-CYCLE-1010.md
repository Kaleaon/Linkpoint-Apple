# Mirror cycle 1010 — iOS leg (c1008 stage landed)

Date: 2026-12-24 ~06:0x CST. Disk 58 GB (above floor),
source-only. UNVERIFIED-ON-APPLE (no Xcode).

## Audit

- s1883 landed fabcab50 (parcel media BoM masking,
  Android 9d6f706d) and released the lock; this leg
  claimed heads.py as c1010-iOS. Android head had
  churned to 53ca28ba by probe time — that delta is
  owed to the next audit, not folded in blind.
- Re-audit @fabcab50: LSLEditorRules.swift (1292 lines)
  carried no LSLPreprocessorConfig / unprocessed codec,
  so the c1008 stage was still genuine, not duplicated.

## Landed (iOS parameters)

- c1008 stage verbatim: LSLPreprocessorConfig
  (sanitized depth 1...64, bytes floor 1024, defaults
  16/65536), context, 37 diagnostic codes (raw values =
  Android names), diagnostic banner, result filters, and
  the lossless Firestorm //start_unprocessed_text codec,
  appended to Linkpoint/LSLEditorRules.swift.
- Mirror1008LSLPreprocessorCodecTests appended to
  LiveTaskInventoryAndLSLEditorTests.swift.
- Pure Foundation value types; a local include folder
  stays a caller-owned Files security-scoped reference
  (c1007 resolver), no entitlement widening, no macOS
  shell/settings copied, nothing touch/window invented.

Not taken, not faked: macro/include expansion engine,
lazy-list/switch lowerers, optimizer, editor-sheet
Save & Compile adoption (c1010 editor-adoption policy
staged in hidden_files, lands next), settings panel,
base-gateway map/dialog/parcel-media population, hop
deep-link/QR, deselect base-first, scene hooks,
on-device proof.
