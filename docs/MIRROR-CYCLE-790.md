# Mirror cycle 790 (iOS) - shape-editor category labels

Android 119df818..037a55b8: ffef99ec localizes the
shape-editor category labels (9 keys x 11 locales,
shapeCategoryLabel with raw-category fallback; chips,
section titles and search-result suffixes in
BodyShapeStudio + OutfitsAppearanceScreen), 037a55b8
allowlists the Torso cognate (es/it) in Android's i18n
test. Apple b4a4c629..fd97cbca was s1599 origin work
(bare LinkpointCore test imports, unwired key), nothing
to mirror back.

iOS gap: ShapeStudioSheet rendered the raw English
category on both chip states, in the category-sliders
accessibility label and in the slider section header;
BodyShapeEditorPolicy.categoryLabelKey pointed at the
old Android resource name, absent from the catalog.

Landed in iOS parameters (touch sheet, environment
locale, stable English category ids and accessibility
identifiers unchanged): typed
L10n.Shell.ShapeStudio.category{Body,Chin,Ears,Eyes,
Head,Legs,Mouth,Nose,Torso} + allKeys,
shell.shape_studio.category_* in Localizable.xcstrings
x 11 locales with the exact Android ffef99ec values
(incl. improved ja/ko/zh-Hans over the old shape_cat
strings), categoryLabel switch in ShapeStudioSheet
wired to chips, a11y label and section header with
raw-category fallback, categoryLabelKey repointed to
the typed namespace. Tests: 5 exact-value asserts,
policy key assert updated; catalog parity via the
existing allKeys test. UNVERIFIED-ON-APPLE (no Xcode).
