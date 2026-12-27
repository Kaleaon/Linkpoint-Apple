# Session 2043 - Frutiger Aero control gloss gate

Android e56655cb gates Frutiger Aero switch/checkbox/
radio gloss on GLOSS treatment, high contrast off, and
glass enabled, with unchecked alphas 0.78/0.72/0.75 and
border/thumb/check colours calibrated against the
opaque base plus peak-glossed surface (unchecked
borders also the host surface). iOS had the aero gloss
contrast helpers but no native-control policy.

Landed FrutigerAeroControlPolicy in Theme.swift:
useGloss gate, chrome/text floors (4.5/3.0, 7.0/4.5),
switch/checkbox/radio colour resolvers mirroring the
Android arms (thumb bottom equals top without gloss,
check/dot via bestOnGlossedColor at text floor even in
HC, as Android calls it unconditionally). Host wiring
(switch/checkbox/radio rendering, 44pt targets) queued.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
