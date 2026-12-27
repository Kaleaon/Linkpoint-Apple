# Session 2036 - hover signed-metres readouts use the active UI locale

Android 9de17795 (merged in the 148-commit delta since
ae32bf16): AppearanceEditorTab hover-height readouts and the
PBR scanner slider readouts formatted with the device default
locale instead of the in-app language; call sites now pass
the active locale. Texture-name collation likewise.

iOS gap: AccessibleControlsDefaults.formatSignedMeters was
hardcoded en_US with no locale parameter, QuickPrefsMath
.hoverLabel was en_US_POSIX, the world hover chip/popover
formatted with no locale at all. When the in-app language
differs from the device locale, decimal separators followed
the wrong locale - the same defect class s2035 fixed for
quick-prefs slider formatters.

This session: formatSignedMeters and hoverLabel take an
explicit Locale (default .current, non-finite -> 0);
Quick-Prefs and world hover slider formatValue closures,
the hover chip, and the hover popover pass the Environment
locale; BodyShapeEditorPolicy diff hover values accept a
locale. Editable hover numeric fields stay en_US_POSIX so
typed values remain parseable. XCTest en_US/de_DE vectors.

Not ported: PBR scanner readouts and inventory-texture
collation - iOS has no PbrScanner host and no appearance
texture-projection sort seam yet; owed with those hosts.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
