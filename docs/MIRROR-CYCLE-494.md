# Mirror cycle 494 (iOS): PR #149 link-aware outfit actions

Cycle-493 catch-up: iOS was blocked in 493 by an
execution-risk flag on the local Apple checkout. This
landing uses the established API-built route (fixed
heads.py, as cycles 490-492 / s1132-s1134), no local
checkout; head fresh-asserted 24e57896 before PATCH.

Android: PR #149 merge bc68a81b, shipped v2.0.0.346.
Typed OutfitActionResult (7 kinds) replaces
requireConnected throws; link-aware wearable/
attachable incl. mesh 49; encodeAttachmentPoint
Add = point | 0x80; folders Wear (Replace)/Add; BoM
removable vs mandatory SHAPE/SKIN/HAIR/EYES badges.

iOS credit: InventorySnapshot linkTargetId/
effectiveAssetType (invType fallbacks),
OutfitsPresentationLogic mandatory codes +
wornAttachments, WornWearableInfo.canTakeOff.

Landed: OutfitActionPolicy.swift + 10 XCTest +
pbxproj C494 + this doc. Pure Foundation (SwiftPM
LinkpointCore auto-discovery).

Defects not copied: premature Success, double
notices, hardcoded English, &0x7F truncation,
nondeterministic findWorn, folder shoehorn.

Catch-up: base typed wear/attach/rez verbs (U-67),
live sheet wiring, attachment point list, BoM
take-off wiring, Appetize/Xcode proof. PR #264
bounded slice not in this chunk (queued).

UNVERIFIED-ON-APPLE; swift_balance clean; disk 65 GB.
