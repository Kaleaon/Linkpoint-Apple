# Mirror cycle 954 (iOS)

Shape XML menu accessibility label catalogued. The ellipsis menu in ShapeStudioSheet carried a hardcoded English `.accessibilityLabel("Shape XML")` (owed since c953; no Android key exists for it). Added `shell.shape_studio.shape_xml_menu_a11y` (en "Shape XML menu") with all 11 locales, typed key `L10n.Shell.ShapeStudio.shapeXmlMenuA11y` in allKeys, sheet consumes `.key`, XCTest pins en/fr/ja + allKeys membership. Parent de284b3c (s1813 catalog-vs-wire audit, verified iOS-origin, not duplicated). UNVERIFIED-ON-APPLE; CI pending.
