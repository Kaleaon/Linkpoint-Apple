# Session 1865 - TextureFetcher null-UUID fail-closed (iOS seam)

CI at probe: a0c963b3 (c995 hop panel) pending x3;
03e2733c Lint/Swift Lint pending, Appetize cancelled.
Android 3ca3c75c..0d6522f0 ahead 85 Stitch train, no
bounded iOS contract taken from it.

Took the c995-owed Android TextureFetcher null-UUID
fail-closed (933d4696..3ca3c75c, TextureData.kt +
TextureFetcherEvictTest): request/requestForDistance/
requestAvatarProgressive/requestMip/observeFullAsync/
observeMipAsync false; awaitTexture/peek/peekMip/
peekBest/failure/requestedTargetDimension nil; hasAny
false; zero HTTP fetches, zero cache entries.

iOS audit: no TextureFetcher type; the seam is
TextureFetchSource + SharedTextureStreamer (no null
guard existed -- a null id would create a track, queue
entry, and dispatch into the fetch source). Landed
TextureFetcherNullIdPolicy (delegating to
CapabilityAssetNullIdPolicy, c993) appended to
SharedTextureStreamer.swift (no pbxproj) and guards at
requestStreamAsync (nil), prefetchMipAsync (false),
streamState (nil), all before any pool/fetcher/track/
queue touch; pool wrappers inherit the refusal. The
policy gates (mayRequest/mayServePeek/mayReportState)
are what a TextureFetchSource conformer applies at
peek/peekMip/hasAny/observe* when the J2K source lands.
1 XCTest in AdaptiveOptimizationPipelineTests (poisoned
fetcher entries for the null id never served/queued,
near-null id unaffected).

UNVERIFIED-ON-APPLE (no Xcode); disk 52 GB below the
55 GB floor, source-only, no downloads. Still owed:
Places/world host mount HopPanelSheetView +
HopHudHostView with controller ownership, hop
deep-link/QR, deselect base-first, scene hooks,
on-device.
