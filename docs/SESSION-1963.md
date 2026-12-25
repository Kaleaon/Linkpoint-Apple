# Session 1963 (iOS) - Persona Studio layout

Android 0b933686 made PersonaStudioSheet read the
resolved adaptive-sheet spec: at creative-studio
two-column widths persona cards render two-across
(chunked rows, odd tail keeps its half-width slot)
and the editor form caps at 75% of the sheet max
width; single-column presentations unchanged, and
the invariant-18 allowlist entry retired.

iOS resolved the spec in c1056/s1943
(AdaptiveSheetArchetypePolicy.Spec carries
maxWidthPt + twoColumn) but had no Persona Studio
consumer - no roleplay-persona host exists yet.
Landed PersonaStudioLayoutPolicy in
SheetPaneTitlePolicy.swift: columnCount(twoColumn:),
editorMaxWidthPt(spec:) (75% cap only when
two-column with a usable max width; garbage/nil
invents no cap), and cardRows(itemCount:twoColumn:)
(chunked indices, trailing-spacer flag only on a
short final row, non-positive counts empty).

Still owed: the Persona Studio host itself (rows
keyed by first persona id, equal-weight cards),
contacts/mute/experience id identifiers, chat-row
stroke host + clamp math, strip/metadata/
effective-scale hosts, HUD/panel/phototools/mixer/
entity hosts, on-device proof. Mac persona-studio
seam owed at the gate, staged-only.

UNVERIFIED-ON-APPLE (no Xcode here).
