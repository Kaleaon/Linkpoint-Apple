# Session 1737 (iOS) - Texture Refresh policy

Apple head 68b7e124 (c895 visibility store); CI there
queued/pending x3, 49f4f792 Lint+Appetize failure,
Swift Lint queued. Android 3d86f924..9971412c ahead87
Stitch merges/theme/CI, no new iOS contract taken.
Landed s1736 stage: TextureRefreshPolicy appended to
SceneStore.swift (Android fd64e022; gap re-verified
live, code search 0 hits), 4 XCTest appended to
RenderingAndSceneTests.swift. Catalog x11, eviction/
refetch caller, selection-menu + avatar-health call
sites owed. UNVERIFIED-ON-APPLE (no Xcode).
