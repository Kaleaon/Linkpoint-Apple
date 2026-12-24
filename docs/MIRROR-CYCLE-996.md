# Mirror cycle 996 (iOS): SharedRenderResourcePool null-UUID

Android head d1a8b84d fails closed on the null UUID in
SharedRenderResourcePool; the 25baa5f4..e06d53e8 delta
(ahead 210, Stitch train) also carried the
SharedTextureCacheCoordinator null guard (11c4d3c7),
whose iOS streamer seam landed in session 1865
(d21fa031, TextureFetcher null-UUID). Apple
a0c963b3..d21fa031 was that iOS-origin landing, audited
here, not duplicated. Session 1866 (eaafd6ce) landed
the hop panel host on top.

iOS gap: SharedRenderResourcePool had no null guard at
all, so a no-texture face or no-asset mesh could pool
the sentinel and serve it to later faces. Landed
SharedRenderPoolNullIdPolicy (delegating to
CapabilityAssetNullIdPolicy) plus guards: getTexture,
peekTexture, requestTextureAsync, and streamState
return nil; prefetchTextureMipAsync and
enqueueReadyForGpuIfPooled return false;
attachMetalTopDownLevel0 is a no-op; putTexture and
putGeometry return an unstored candidate; mesh, sculpt,
and riggedMesh keys with a null asset id fail closed
while prim keys are unaffected. getOrPutFaces and
attachMetalPacked inherit the put guard. Removal paths
stay unguarded so a legacy poisoned entry can still be
cleaned up. One XCTest covers texture, geometry,
prim, and near-null behaviour.

UNVERIFIED-ON-APPLE (no Xcode); disk 52 GB below the
55 GB floor, source-only, no downloads. Still owed:
actual world/Places mount of HopHudHostView +
HopPanelHostView, per-locale HopPanelLabels, hop
deep-link/QR, deselect base-first, scene hooks,
on-device.
