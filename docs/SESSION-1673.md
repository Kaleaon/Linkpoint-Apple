# Session 1673 — object-buy next-owner perm labels

CI: e00c0450 (c843) Appetize/Swift Lint pending, ShellCheck
failure class; b7d64511 runs cancelled (superseded).
Android e3e2b16a..a708fd60 (36, Stitch merge sweep: voice/
TTS/telecom localization unify, per-cluster HUD scale,
GLES avatar reveal, lifecycle migration) — queued, not
this chunk. Taken queued e3e2b16a object-buy next-owner
permission labels ahead of declutter 4/9/12.

Landed: ObjectBuyNextOwnerPermLabels (English defaults =
previous literals; per-field degradation for blank,
raw-key, control, or placeholder values), formatNextOwner-
Perms(mask:labels:), contained-item subtitle in the buy
sheet and contents-row permission summary both localized
in the in-app locale. Catalog: commerce_object_buy_perm_
no_transfer x11 verbatim Android e3e2b16a; typed key
L10n.Shell.Upload.objectBuyPermNoTransfer + allKeys.

Catalog repair in the same chunk: shell.upload.modify/
transfer and upload_perm_modify/transfer carried polluted
"Option: Modify"-style values in 8 of 11 locales; reset
to Android upload_perm_modify/transfer verbatim x11
(en unchanged). shell.common.copy was already clean and
is reused as Android reuses upload_perm_copy.

Disclosed: contents-row Mod/No-Mod and Next: prefixes
stay English (outside Android's chunk). iOS parameters:
sheet subtitle, contents row, VoiceOver reads rendered
text, no macOS shell/settings copied.
UNVERIFIED-ON-APPLE (no Xcode here).
