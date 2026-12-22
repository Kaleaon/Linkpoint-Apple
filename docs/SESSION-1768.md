# Session 1768 - SurfaceTreatment + PreviewCardChrome

CI 0eca2891 and b876ef66: Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
f4982252..bad41f07 ahead 2 (verbatim extraction +
compile fix), no iOS contract.

Landed the c920-staged PreviewCardChrome table plus
the owed SurfaceTreatment table, appended to
SemanticLookPrimitivesPolicy.swift (no new file, no
pbxproj change). Android resolves both from
layout.navChrome (LookResolver.surfaceTreatmentFor /
previewCardChromeFor, read live at bad41f07); iOS is
key-keyed over the 21 canonical pack keys via the
GeneratedCanonicalLayoutPacks navChrome mapping.
orbital: frosted + liquidGlass (Android 0b0edddd).
Unknown/nil key -> nil (Android always has a pack;
iOS callers must not render a guessed material).
4 XCTest. Caller wiring (Appearance Studio / preview
cards consuming the tables, Reduce Transparency
fallback) still owed.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
