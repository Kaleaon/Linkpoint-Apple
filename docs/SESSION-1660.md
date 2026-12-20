# Session 1660 — c832 upload decode labels wired live

CI: 0538675b (c832) and 9db1386e (s1659 AO arg-order fix)
show only lint-class failures so far (Swift Lint gate,
strict SwiftFormat/SwiftLint, ShellCheck/actionlint);
build jobs not yet reported for either. 56aa8fa8 builds
failed as before (the AO argument-order cause s1659
fixed). Android delta 20c62856..0f4fd62e is six
MockGrid ping-RTT test commits (PR #2292) — test-only,
no iOS equivalent, nothing mirrored.

Chunk: live adoption of the c832
UploadDecodeAndTaskCopyLabels decode facet.
AssetUploadViews.prepareImageInspection now resolves
the labels at event time in the in-app locale, reports
selectedFileEmpty for empty data, and reports
decodeImageError(fileName:) instead of the bare
"Could not decode this image." string, so the parse
error names the file in the user's language (English
degradation per the c832 seam). The open-file label
and the four BoxUnpack copy reasons still have no
iOS site emitting them — picker read failures keep
their underlying error detail, and unpack progress
has no per-item copy-reason surface yet; no fake
caller wired for those.

Verification: swift_balance via vectors.py import;
no trailing whitespace. UNVERIFIED-ON-APPLE (Linux
sandbox, disk at the 55 GB floor, no downloads).
