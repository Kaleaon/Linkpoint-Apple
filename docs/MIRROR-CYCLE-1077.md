# Mirror cycle 1077 (iOS): tab-border host wiring

Android fb3441a0..2f62de3a is a 449-commit merge
train; 22fd3ddf (keep nil role-id tags for the
Everyone role) is already iOS behaviour (c1076:
role ids raw, never omitted; s1971: parcel ids
routed, ability ids static slugs). No single
bounded Android contract was folded; the queued
tab-border host wiring was advanced instead.

Landed: TabInteractiveBorderPolicy.hostShouldStroke
(surface/layout/isPressed/isHovered) in Theme.swift
plus TabInteractiveBorderHostModifier in
DesignPackShells.swift, applied to the M3
Expressive and Default shell rail + dock tab items
(4 sites). Press is sampled with a zero-distance
drag for touch, hover covers iPad pointer; the
stroke is a 1 pt inset overlay (no layout shift,
no hit interception) shown only where the
s1969/s1970 gate allows a border, so fill-only
packs served by the Default shell (metro /
rule_rail / press / win95 / winamp) stay
borderless. Focus ring remains separate.

Owed: other design-pack shells' tab items and
segmented/chip hosts consulting the gate,
on-device proof. UNVERIFIED-ON-APPLE (no Xcode;
balance/replica proof only).
