# Session 1517 — OutfitsView verbatim remainder localized

Full audit of `Linkpoint/*.swift` (558 files) for
verbatim UI strings found only `OutfitsView` (plus a
numeric MinimapView placeholder). While this session
prepared the full 25-string migration, Stitch landed
its own OutfitsView migration (ada47d3c, in #347) —
the head moved before PATCH, so nothing here was
pushed over it. Stitch's slice left the ternary and
notice sites verbatim; this slice finishes those.

- 12 new `shell.outfits.*` keys, all 11 locales
  (machine-quality, native review owed, no English
  passthroughs): display-mode toggle a11y, no-pinned
  empty state, pin/unpin (card + sheet), save-look
  detail lines, item-picker empty states, thumbnail
  viewport notice.
- Typed constants + `allKeys` entries in
  `L10n.Shell.Outfits`; catalog entries inserted
  textually (every pre-existing entry unchanged,
  verified by parse compare).
- Post-edit sweep: zero capitalised verbatim UI
  strings left in OutfitsView.

CI at session start: s1516 head 9e5e7c46 runs
cancelled (superseded); c0b54969 / 3b0d640e runs
pending. Prior pattern Lint SUCCESS, Swift /
Appetize FAILURE on pre-existing layers.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance +
catalog parse/parity replica only.
