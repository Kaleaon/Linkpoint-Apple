# Session 2042 - Soft-card pill gate is corner profile

Android 1b5159e4..d99a63bb (ahead 86, merge-heavy):
24849b84 gates soft-card pill buttons on Mac Aqua chrome
or a PILLED corner profile, replacing the old
cornerSmall >= 10.dp test (polished, cornerSmall 10 /
ROUNDED, was pill-shaped; now rounded 10). iOS had no
CornerProfile and no semantic buttonShapeFor - only the
navChrome settings table, whose shipped-pack values happen
to agree.

Landed: CornerProfile (sharp/rounded/pilled) with the
canonical 21-pack table resolved by pack key (unknown
keys take the Android ROUNDED default), plus
SemanticButtonShapePolicy mirroring LookResolver
.buttonShapeFor for every card arm (flat/cap/tonal/
chamfer cut floor 4/box-crt-rule-quiet zero-rectangle/
sharp-bevel rectangle else floor 8/gloss pill except
Frutiger Aero/frosted floor 10/soft Mac-Aqua-or-PILLED
pill else floor 8), garbage corners sanitised. Host
adoption replacing the navChrome table queued.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
