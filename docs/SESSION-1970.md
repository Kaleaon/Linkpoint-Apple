# Session 1970 (iOS)

CI: 8439ae9e (c1075 compressed-rail host)
queued/pending x3; 66cb7079 Lint failure
standing, Appetize cancelled, Swift queued;
183f155f Lint+Swift failure standing,
Appetize in progress. Android 9f9f7d38..
5d51b8b2 ahead 113 (RLVa unsit, build-studio
permission matrix, LCARS contrast clamps,
Wear module, merge trains) -- no single
bounded iOS contract taken; this session
advances the queued s1969 follow-up instead.

Audit at 8439ae9e: TabInteractiveBorderPolicy
(s1969) has no host -- no app-code onHover,
no segmented-control host, ThemedChip exists
only as the policy comment. Hosts hold a
LayoutPack, so landed the derivation once as
TabInteractiveBorderPolicy.shouldDraw(surface:
layout:) in Theme.swift: seg style from
semanticLook, retro bevel from the structural
win95Classic/winampClassic nav chromes
(Android usesRetroBevelChrome), skeuomorph
tactile bevel from the key-keyed
SurfaceChromePolicy helper (pack unshipped on
iOS, arm inert until it lands). XCTest sweeps
all 17 shipped packs: chips never stroke,
tab == segmentedItem, filled/no-bevel packs
stroke, metro/rule_rail/press (pivot/text)
and win95/winamp (retro bevel) fill-only.

Flagged: extension packs (polished, orbital,
compact, stargate, psp_xmb, mac_aqua, winamp)
take semanticLook's fill fallback -- their
Android seg styles were not re-verified per
pack this session; and no view consults the
resolver yet, because no iOS tab/segmented/
chip host strokes a hover/press overlay
today. That wiring lands with the first such
host. UNVERIFIED-ON-APPLE (no Xcode here).
