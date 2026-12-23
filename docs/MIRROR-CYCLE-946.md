# Mirror cycle 946 — iOS leg

Target: Apple 0d1cf99b..58316983 (s1801 always_show_friends,
genuine, already landed) + Android 38021d38..bacca81e
(52 commits; genuine: SLURL /app/ dispatch, inventory
refresh-all-unloaded, desktop menu item i18n bacca81e —
queued for s1803, not duplicated here). STATE was locked
by s1802 at leg start, so this chunk was staged first
(hidden_files/shape-import-diff-preview-c946.swift.txt,
balance ([],0), replica 4/4), then landed after s1802
completed 980cc07a (c943 wizard closures).

Landed: ShapeImportDiffPreview + buildImportDiffPreview +
isMaleAvatar + diff percents in BodyShapeEditorPolicy.swift,
translating Android BodyShapeEditorLogic
.buildImportDiffPreview @bacca81e verbatim semantics
(after-sex from imported male param, opposite-sex sliders
skipped uncounted, missing/non-finite unchanged, clamp to
spec range, rounded-byte change test, category order,
blank name -> shape.xml). ShapeImportSliderDiff gained
defaulted before/afterNormalized (c945 inits unchanged).
4 XCTest. swift_balance + replica in land function.

Owed: XML import sheet consumer (picker/codec/checkboxes/
apply via c945 filter), base slider sex table population
(spec.sex nil until then — sex filter inert on real table),
desktop menu item i18n 31x11, scene adapter/hooks,
on-device. UNVERIFIED-ON-APPLE (no Xcode here).
