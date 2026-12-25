# Session 1923 - tab-row indicator suppression

CI 915a23ca Lint failure standing / Swift Lint in
progress / Appetize queued; a73a0576 all failure
standing. Android c06b40a2..0a5adade ahead26 merge
train; taken b50feb83 (suppress Material tab
indicator on retro bevel themes). Queued AO
reconcile 53f3391c / audio-cache c1b33db6 / Try-on
822a9aaf / hypergrid COF 1fb1cd49 remain owed;
fcf8348f unloaded-move folder invalidation and
ef97aa45 pipboy rail stacking also owed as slices.

Android resolveThemedTabRowStyle: showIndicator =
!usesRetroBevelChrome() && surface != AQUA_PORCELAIN
&& surface != GLOSS, all seg styles, fixed and
scrollable rows. usesRetroBevelChrome = BEVEL
surface + WINAMP_CLASSIC/WIN95_CLASSIC nav;
skeuomorph tactile bevel keeps its indicator.
iOS had no showIndicator/retroBevel seam (search
0/0). Landed key-keyed SurfaceChromePolicy.
usesRetroBevelChrome / showTabIndicator in
SemanticLookPrimitivesPolicy.swift over the s1768
surface table (win95/winamp/mac_aqua/frutiger_aero
hide; skeuomorph and all other known packs show;
unknown/nil -> nil, no guessed chrome), XCTest
TabIndicatorSuppression1923Tests x3. Host tab-row
consumption owed. UNVERIFIED-ON-APPLE.
