# Session 1729 (iOS) - Appearance-XML labels i18n

Lands the mirror c890 staged seam (staged under the
s1728 lock). Android 6566fcfa translated 42 missing
keys x11; c889 landed the 15 thermal keys, this is
the remainder: appearance-XML 25 + unpack_not_owner,
minus the import-cancel key, which reuses the
existing generic iOS cancel instead of duplicating
it. Sun/Moon shadow key still excluded (Android
OpenGL ES wording; iOS Filament/Metal wording owed).

Catalog shell.outfits.appearance_xml_* 24 +
shell.inventory.unpack_not_owner x11 verbatim Android
@6566fcfa (6219->6244, pre-existing unchanged, 275
values; %1$s/%1$d -> {reason}/{count}/{category}/
{changed}/{unchanged}/{name} slots). Typed
L10n.Shell.Outfits.appearanceXml* +
L10n.Shell.Inventory.unpackNotOwner + allKeys.

AppearanceXmlLabels (SsaShapeSaveBakePolicy.swift)
keeps typed import-error kinds distinct, counts /
apply / category / disclosure / unpack labels,
per-field English degradation, blank category/name
refusal, %-verbatim substitution, negative clamp,
locale-grouped numbers. iOS parameters: single-window
sheet, document picker, 44pt, safe areas, VoiceOver
disclosure labels. Seam only, no caller claimed; no
iOS appearance-XML import surface exists yet. 8 XCTest.

CI at 8ade26c9 and 84ee77f7: Lint, Swift Lint,
Appetize all completed/failure (standing). Android
3521e217..d3061f1a (+1, Filament-only backend badge
i18n) queued for the next session.
UNVERIFIED-ON-APPLE (no Xcode here).
