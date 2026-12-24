# Mirror cycle 997 (iOS): luminance bump sentinel diffuse ids

Android d1a8b84d..efc36121 is one genuine commit:
efc36121 refuses null / BoM / invisible diffuse ids for
legacy luminance bumps in both Filament and GLES bump
caches. (Live Android head f5a70d75 is a further 24
Stitch merge / CI-fix commits, no bounded contract
taken.) The briefed SharedTextureCacheCoordinator
null-UUID guard (11c4d3c7) was audited again: iOS has
no coordinator type; its streamer seam landed in
session 1865 (d21fa031) and the pool seam in cycle 996
(47e1e97e), so nothing was duplicated there. Apple
head 70ca9cdb (session 1867 hop labels) is iOS-origin,
already landed.

iOS gap: neither luminance entry point had any
disallowed check. LegacyBumpCacheCore.getOrCreate and
FilamentLegacyBumpCache.resolveNormalTexture would
derive and cache a luminance normal map keyed by the
null UUID, a Bakes on Mesh sentinel, or IMG_INVISIBLE
whenever a diffuse source was supplied. Landed
LegacySurfaceMaterial.isDisallowedLuminanceBumpDiffuseId
(null id, any bomUUIDToSlot sentinel, imgInvisible —
the existing AvatarTextureSlots constants) plus the
guard at both entry points; procedural presets 3..17
never consult the diffuse id and are unaffected. One
XCTest covers the predicate (null / BoM head / BoM aux3
/ invisible refused, near-null allowed), getOrCreate
refusal for brightness and darkness with zero diffuse
lookups, ordinary-id resolution, and procedural
resolution with a null diffuse id.

Pre-existing, not fixed here: FilamentLegacyBumpCache
and MetalParityFeaturesTests call a LegacyBumpCacheCore
API (proceduralTexture / luminanceTexture / destroyAll)
that LegacySurfaceMaterial.swift does not define; both
landed in 676fecff. That reconciliation is owed as its
own chunk.

UNVERIFIED-ON-APPLE (no Xcode); disk 51 GB below the
55 GB floor, source-only, no downloads. Still owed:
world/Places mount HopHudHostView + HopPanelHostView,
hop deep-link/QR, deselect base-first, scene hooks,
bump-core API reconciliation, on-device.
