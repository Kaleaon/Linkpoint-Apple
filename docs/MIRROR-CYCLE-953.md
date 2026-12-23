# Mirror cycle 953 (iOS) - shape-XML preview resolver

Apple 313d9a04..f6d8fdc4 is s1811 keepalive
reconnect-backoff schedule (iOS-origin, verified-
already, not duplicated). Android f0a568e3..3bcfa0c7
is one LinkpointIcons migration (allowlist 211->209),
no iOS contract. This cycle lands the c952-owed
preview-sheet resolver wiring.

ShapeXmlImportPreviewSheet (c949) passed identity
resolution (9 call sites: counts, no-modify banner,
sex-change banners, no-changes, preview title,
category header, disclosure label, apply button), so
the s1729 x11 catalog translations for
appearance_xml_import_* never reached the sheet even
after c952 wired the parent sheet. The preview sheet
now resolves via LocalizedStrings.resolve bound to
its environment locale, exactly like the parent;
blank/raw-key/placeholder catalog values still
degrade to English floors in AppearanceXmlLabels.
No new keys, no invented translations, identifiers
and 44 pt targets unchanged, single-window sheet
with medium/large detents unchanged.

Tests: 2 XCTest (catalog slot templates for counts/
apply/category/disclosure incl. distinct expand vs
collapse keys; raw-key floors with clamped counts).
swift_balance + replica.
UNVERIFIED-ON-APPLE (no Xcode).
Catch-up: catalog-vs-wire index audit, menu a11y
Shape XML (no Android key), hover signed-metres,
wizard rootView, scene adapter/hooks, on-device.
Mirror out: macOS preview resolver at its gate, in
mac parameters (not this sheet).
