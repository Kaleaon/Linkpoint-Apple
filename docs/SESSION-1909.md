# Session 1909 -- tier-scaled upload ingestion caps

CI 324ddab0 Lint + Swift Lint completed/failure
(standing), Appetize in progress; 6c046805 all
failure standing. Android fb83cd95..38e3a8b4 ahead
45 (merges/localization/companion-alert/Press/chamfer
trains owed as own slices). Took the owed bounded
contract from 3fd3e5a3: tier-scaled single-asset
upload ingestion caps.

Android: DeviceTierDefaults gained uploadMax*Bytes
(constrained mesh 16 / image 8 / animation 4 / sound
8 / material 1 / text 1 MiB; default 50/20/10/20/2/2,
standard == high-end), AssetUploadLogic
maxIngestionBytes(kind, tier) + maxAnyIngestionBytes,
bulk ingestion and mesh parse enforce the tier cap.
The same commit's single-asset memory-trim eviction
and PBR evictUnconfirmedMapBytes remain owed.

iOS audit at 324ddab0: DeviceTier + store caps exist
(s1493-1496), UploadAssetKind has the same six kinds,
but no uploadMax*/maxIngestionBytes seam (search 0/0).

Landed: DeviceTierUploadCaps (constrained/standard,
forTier, maxBytes(for:), maxAnyBytes) in
DeviceTierPolicy.swift; AssetUploadLogic
maxIngestionBytes(kind:tier:) defaulting to standard
and maxAnyIngestionBytes(tier:) delegating to it;
XCTest pinning Android's exact caps, constrained <
standard == high-end per kind, default overload ==
standard, maxAny 16/50 MiB. Ingestion call-site
enforcement (document/photo picker byte gate) and
single-asset trim eviction owed next slices.

Mac upload-caps seam owed at the staged gate
(staged-only). UNVERIFIED-ON-APPLE (no Xcode here).
