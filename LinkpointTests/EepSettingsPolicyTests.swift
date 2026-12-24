// Mirror cycle 564 — XCTest mirror of Android PR #538
// (merge 8e18e321): unified EEP Settings fetcher, inventory
// actions, My Environments picker, translated to the iOS
// policy. Not executed here: no Xcode on this VM —
// UNVERIFIED-ON-APPLE, Appetize owed (G-564-2).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class EepSettingsPolicyTests: XCTestCase {
    private func item(
        _ name: String,
        asset: UUID? = UUID(),
        type: Int = 56,
        flags: Int32 = 0,
        trash: Bool = false,
        description: String = "",
        resolvedName: String? = nil,
        cachedKind: EepSettingsKind? = nil
    ) -> EepSettingsItemInput {
        EepSettingsItemInput(
            itemID: UUID(), assetID: asset, name: name,
            description: description, resolvedName: resolvedName,
            resolvedDescription: nil, effectiveAssetType: type,
            flags: flags, inTrash: trash, cachedKind: cachedKind
        )
    }

    func testCollectFiltersTypeTrashAndSortsDeterministically() {
        let rows = EepSettingsPolicy.collectRows(items: [
            item("beta Sky"), item("Alpha water", flags: 1),
            item("Not settings", type: 6),
            item("Trashed sky", trash: true),
        ])
        XCTAssertEqual(rows.map(\.item.name), ["Alpha water", "beta Sky"])
        XCTAssertEqual(rows.map(\.kind), [.water, .sky])
    }

    func testCollectSearchMatchesResolvedNameAndDescription() {
        let rows = EepSettingsPolicy.collectRows(items: [
            item("Link", resolvedName: "Alpine Sunset"),
            item("Other", description: "deep lagoon"),
            item("Nope"),
        ], query: "  ALPINE ")
        XCTAssertEqual(rows.map(\.item.name), ["Link"])
        let byDescription = EepSettingsPolicy.collectRows(items: [
            item("Other", description: "deep lagoon"),
        ], query: "lagoon")
        XCTAssertEqual(byDescription.count, 1)
    }

    func testUnknownSubtypeIsUnknownNotSky() {
        // Origin defect: subtype 7 fell through to SKY.
        let rows = EepSettingsPolicy.collectRows(items: [
            item("Mystery", flags: 7), item("Cycle", flags: 2),
        ])
        XCTAssertNil(rows.first { $0.item.name == "Mystery" }?.kind)
        XCTAssertEqual(
            EepSettingsPolicy.visibleRows(rows, filter: .sky).count, 0
        )
        XCTAssertEqual(
            EepSettingsPolicy.visibleRows(rows, filter: .all).count, 2
        )
        XCTAssertEqual(
            EepSettingsPolicy.visibleRows(rows, filter: .dayCycle)
                .map(\.item.name), ["Cycle"]
        )
    }

    func testCachedKindWinsOverFlagsAndActiveMarking() {
        let asset = UUID()
        let rows = EepSettingsPolicy.collectRows(items: [
            item("Cached", asset: asset, flags: 0, cachedKind: .water),
            item("Zero asset",
                 asset: UUID(uuidString:
                     "00000000-0000-0000-0000-000000000000")),
        ], activeAssetID: asset)
        XCTAssertEqual(rows[0].kind, .water)
        XCTAssertTrue(rows[0].isActive)
        XCTAssertFalse(rows[1].hasUsableAssetID)
        XCTAssertFalse(rows[1].isActive)
    }

    func testFetchPlanBuildsViewerAssetURL() {
        let asset = UUID()
        let result = EepSettingsPolicy.fetchPlan(
            capability: "https://sim.example/ViewerAsset?x=1&settings_id=old",
            assetID: asset
        )
        guard case .plan(let plan) = result else {
            return XCTFail("expected plan, got \(result)")
        }
        XCTAssertTrue(plan.url.absoluteString.contains("x=1"))
        XCTAssertTrue(plan.url.absoluteString.contains(
            "settings_id=" + asset.uuidString.lowercased()
        ))
        XCTAssertFalse(plan.url.absoluteString.contains("settings_id=old"))
        XCTAssertEqual(plan.acceptHeader, "application/llsd+xml")
        XCTAssertEqual(plan.timeoutSeconds, 30)
        XCTAssertEqual(plan.cacheKey,
                       "settings/" + asset.uuidString.lowercased())
    }

    func testFetchPlanRejectsBadCapabilityAndAsset() {
        XCTAssertEqual(EepSettingsPolicy.fetchPlan(
            capability: "  ", assetID: UUID()
        ), .missingCapability)
        XCTAssertEqual(EepSettingsPolicy.fetchPlan(
            capability: "http://sim.example/ViewerAsset",
            assetID: UUID()
        ), .invalidCapability)
        XCTAssertEqual(EepSettingsPolicy.fetchPlan(
            capability: "https://user:pw@sim.example/ViewerAsset",
            assetID: UUID()
        ), .invalidCapability)
        XCTAssertEqual(EepSettingsPolicy.fetchPlan(
            capability: "https://sim.example/ViewerAsset",
            assetID: nil
        ), .missingAssetID)
        // Loopback http stays legal for local OpenSim.
        if case .invalidCapability = EepSettingsPolicy.fetchPlan(
            capability: "http://127.0.0.1:9000/ViewerAsset",
            assetID: UUID()
        ) {
            XCTFail("loopback http must be allowed")
        }
    }

    func testFetcherConfigClampsAndEstimatesCountTracks() {
        let config = EepFetcherConfig(maxConcurrent: 0, maxCachedBytes: 1)
        XCTAssertEqual(config.maxConcurrent, 1)
        XCTAssertEqual(config.maxCachedBytes, 64 * 1024)
        XCTAssertEqual(EepFetcherConfig().maxConcurrent, 4)
        XCTAssertEqual(EepFetcherConfig().maxCachedBytes, 2 * 1024 * 1024)
        XCTAssertEqual(EepSettingsPolicy.estimatedCachedBytes(
            kind: .dayCycle, frameCount: 4, trackEntryCount: 8
        ),
        1_024 + 4 * 2_048 + 8 * 512)
    }

    private func payload(
        keys: Set<String>, type: String? = nil, name: String? = nil,
        dayLength: Double? = nil, dayOffset: Double? = nil,
        frames: Int = 0, tracks: Int = 0, envelope: Bool = false,
        bytes: Int = 128
    ) -> EepPayloadDescriptor {
        EepPayloadDescriptor(
            byteCount: bytes, rootKeys: keys, typeValue: type,
            name: name, dayLength: dayLength, dayOffset: dayOffset,
            frameCount: frames, trackEntryCount: tracks,
            hasEnvelopeDayCycle: envelope
        )
    }

    func testClassifyTypedAndInferredPayloads() {
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: ["type", "name", "sunlight_color"], type: " Sky ",
            name: "  Alpine  "
        )),
        .valid(kind: .sky, name: "Alpine",
               dayLength: 14_400, dayOffset: 57_600))
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: ["water_fog_color"]
        )),
        .valid(kind: .water, name: "Linkpoint Water",
               dayLength: 14_400, dayOffset: 57_600))
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: ["tracks", "frames"],
            dayLength: 21_600, dayOffset: 25_200, frames: 4
        )),
        .valid(kind: .dayCycle, name: "Linkpoint Day Cycle",
               dayLength: 21_600, dayOffset: 3_600))
    }

    func testClassifyRejectsFabricatedAndCorruptPayloads() {
        // Origin defect: type+name only passed as a sky.
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: ["type", "name"], type: "sky", name: "Empty"
        )),
        .invalid(reason: "noParameters"))
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: ["type"], type: "daycycle"
        )),
        .invalid(reason: "noFramesOrTracks"))
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: ["frames"], type: "day_cycle",
            dayLength: -5, frames: 2
        )),
        .invalid(reason: "invalidDayLength"))
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: ["frames"], type: "day_cycle",
            dayOffset: .nan, frames: 2
        )),
        .invalid(reason: "invalidDayOffset"))
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: [], bytes: 0
        )), .invalid(reason: "emptyPayload"))
        XCTAssertEqual(EepSettingsPolicy.classify(payload(
            keys: ["type", "x"], type: "clouds"
        )),
        .invalid(reason: "unsupportedType"))
    }

    func testApplyPreservesOtherHalfAndDayCycleIsLocal() {
        XCTAssertEqual(EepSettingsPolicy.applyDecision(
            kind: .sky, target: .local,
            rlvaCanSetEnvironmentBeforeFetch: true,
            rlvaCanSetEnvironmentAfterFetch: true,
            connected: false, confirmed: false
        ),
        .apply(preserve: .water, selectionIsLocal: true))
        XCTAssertEqual(EepSettingsPolicy.applyDecision(
            kind: .water, target: .local,
            rlvaCanSetEnvironmentBeforeFetch: true,
            rlvaCanSetEnvironmentAfterFetch: true,
            connected: false, confirmed: false
        ),
        .apply(preserve: .sky, selectionIsLocal: true))
        XCTAssertEqual(EepSettingsPolicy.applyDecision(
            kind: .dayCycle, target: .local,
            rlvaCanSetEnvironmentBeforeFetch: true,
            rlvaCanSetEnvironmentAfterFetch: true,
            connected: false, confirmed: false
        ),
        .apply(preserve: nil, selectionIsLocal: true))
    }

    func testApplyGridNeedsRlvaConnectionParcelAndConfirm() {
        // Origin defect: grid apply had no RLVa check at all.
        XCTAssertEqual(EepSettingsPolicy.applyDecision(
            kind: .sky, target: .parcel(localID: 42),
            rlvaCanSetEnvironmentBeforeFetch: true,
            rlvaCanSetEnvironmentAfterFetch: false,
            connected: true, confirmed: true
        ), .blockedByRlva)
        XCTAssertEqual(EepSettingsPolicy.applyDecision(
            kind: .sky, target: .parcel(localID: 0),
            rlvaCanSetEnvironmentBeforeFetch: true,
            rlvaCanSetEnvironmentAfterFetch: true,
            connected: true, confirmed: true
        ), .invalidParcel)
        XCTAssertEqual(EepSettingsPolicy.applyDecision(
            kind: .sky, target: .region,
            rlvaCanSetEnvironmentBeforeFetch: true,
            rlvaCanSetEnvironmentAfterFetch: true,
            connected: false, confirmed: true
        ), .blockedDisconnected)
        XCTAssertEqual(EepSettingsPolicy.applyDecision(
            kind: .sky, target: .parcel(localID: 42),
            rlvaCanSetEnvironmentBeforeFetch: true,
            rlvaCanSetEnvironmentAfterFetch: true,
            connected: true, confirmed: false
        ), .needsConfirmation)
        XCTAssertEqual(EepSettingsPolicy.applyDecision(
            kind: .sky, target: .parcel(localID: 42),
            rlvaCanSetEnvironmentBeforeFetch: true,
            rlvaCanSetEnvironmentAfterFetch: true,
            connected: true, confirmed: true
        ),
        .apply(preserve: .water, selectionIsLocal: false))
    }

    func testInventoryActionsDisableParcelUnderRlva() {
        let locked = EepSettingsPolicy.inventoryActions(
            rlvaLocked: true, hasCurrentParcel: true
        )
        XCTAssertEqual(locked.map(\.id), [
            "inventory_sheet_settings_apply_local",
            "inventory_sheet_settings_apply_parcel",
            "inventory_sheet_settings_open_eep",
            "inventory_sheet_settings_use_shared",
        ])
        XCTAssertTrue(locked.allSatisfy { !$0.isEnabled })
        let open = EepSettingsPolicy.inventoryActions(
            rlvaLocked: false, hasCurrentParcel: false
        )
        XCTAssertEqual(open.count, 3)
        XCTAssertTrue(open.allSatisfy(\.isEnabled))
    }

    func testPickerLoadIsSingleFlightWithGeneration() {
        var state = EepPickerLoadState()
        let first = UUID()
        let token = state.begin(itemID: first)
        XCTAssertNotNil(token)
        XCTAssertNil(state.begin(itemID: UUID()))
        XCTAssertFalse(state.finish(generation: (token ?? 0) + 99))
        XCTAssertEqual(state.loadingItemID, first)
        XCTAssertTrue(state.finish(generation: token ?? -1))
        XCTAssertNil(state.loadingItemID)
        XCTAssertNotNil(state.begin(itemID: UUID()))
    }

    func testIosSheetParameters() {
        XCTAssertEqual(EepSettingsPolicy.minTouchTargetPoints, 44)
        XCTAssertEqual(EepSettingsPolicy.sheetDetents, ["medium", "large"])
        XCTAssertTrue(EepSettingsPolicy.searchStaysVisibleAboveKeyboard)
        XCTAssertEqual(EepSettingsPolicy.assetTypeSettings, 56)
    }

    func testViewerAssetAndExtEnvironmentHostIntegration() {
        let assetID = UUID()
        let planResult = ViewerAssetSettingsURL.plan(
            capabilityUrl: "https://sim.example.com/cap/viewer-asset",
            assetId: assetID
        )
        if case .plan(let plan) = planResult {
            XCTAssertTrue(plan.url.absoluteString.contains("settings_id="))
            XCTAssertEqual(plan.acceptHeader, ExtEnvironmentLlsdCodec.acceptHeader)
            XCTAssertEqual(plan.timeoutSeconds, EepSettingsPolicy.fetchTimeoutSeconds)
        } else {
            XCTFail("Expected plan from ViewerAssetSettingsURL")
        }

        let blocked = ExtEnvironmentLlsdCodec.evaluateApplyDecision(
            kind: .sky,
            target: .local,
            rlvaCanSetBeforeFetch: false,
            rlvaCanSetAfterFetch: true,
            connected: true,
            confirmed: true
        )
        XCTAssertEqual(blocked, .blockedByRlva)

        let allowed = ExtEnvironmentLlsdCodec.evaluateApplyDecision(
            kind: .sky,
            target: .parcel(localID: 12),
            rlvaCanSetBeforeFetch: true,
            rlvaCanSetAfterFetch: true,
            connected: true,
            confirmed: true
        )
        XCTAssertEqual(allowed, .apply(preserve: .water, selectionIsLocal: false))

        let parseDecision = ExtEnvironmentLlsdCodec.classifySettingsPayload(
            EepPayloadDescriptor(
                byteCount: 256,
                rootKeys: ["type", "name", "sun_rotation"],
                typeValue: "sky",
                name: "Midday",
                dayLength: nil,
                dayOffset: nil,
                frameCount: 0,
                trackEntryCount: 0,
                hasEnvelopeDayCycle: false
            )
        )
        if case .valid(let kind, let name, _, _) = parseDecision {
            XCTAssertEqual(kind, .sky)
            XCTAssertEqual(name, "Midday")
        } else {
            XCTFail("Expected valid sky parse decision from ExtEnvironmentLlsdCodec")
        }
    }
}

/// Session 1871 (Android 4bf5604c): sentinel texture
/// ids fail closed for settings + capability assets.
/// Session 1905 (Android 01ca0ca5): default-avatar
/// added to the shared anim/settings sentinel list,
/// mirroring CapabilityAssetCacheTest; iOS inherits
/// the refusal via isSentinelMaterialId (s1904).
final class Session1871SettingsSentinelTests: XCTestCase {
    private var sentinels: [UUID] {
        [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgTransparent,
            AvatarTextureSlots.imgDefaultAvatar,
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.bomAux3,
        ]
    }

    func test1871SettingsRefusesSentinelIds() {
        for id in sentinels {
            XCTAssertFalse(EepSettingsPolicy.isUsableAssetID(id))
            let result = EepSettingsPolicy.fetchPlan(
                capability: "https://asset-cdn.secondlife.com/cap",
                assetID: id
            )
            if case .missingAssetID = result {
                // Expected.
            } else {
                XCTFail("sentinel \(id) must plan no settings fetch")
            }
        }
        XCTAssertFalse(EepSettingsPolicy.isUsableAssetID(nil))
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-0000000004bf")!
        XCTAssertTrue(EepSettingsPolicy.isUsableAssetID(ordinary))
    }

    func test1871CapabilitySentinelPolicyGates() {
        for id in sentinels {
            XCTAssertTrue(CapabilityAssetSentinelPolicy.isSentinelId(id))
            XCTAssertFalse(CapabilityAssetSentinelPolicy.mayRequest(id: id))
            XCTAssertFalse(CapabilityAssetSentinelPolicy.mayRequest(
                id: id, forceRetry: true))
            XCTAssertFalse(CapabilityAssetSentinelPolicy.mayFetch(id: id))
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy.mayServePeek(id: id))
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy.mayServeFailure(id: id))
        }
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-0000000004bf")!
        XCTAssertTrue(CapabilityAssetSentinelPolicy.mayRequest(id: ordinary))
        XCTAssertTrue(CapabilityAssetSentinelPolicy.mayFetch(id: ordinary))
    }
}

/// Session 1873 (Android 1200901f): raw .oxp export
/// sentinel refusal, blank/invisible textures kept.
final class Session1873RawExportTests: XCTestCase {
    func test1873RawTextureExportRefusesNullAndBomOnly() {
        XCTAssertFalse(
            CapabilityAssetSentinelPolicy
                .mayFetchRawTextureForExport(
                    id: AvatarTextureSlots.nullId))
        for id in [AvatarTextureSlots.bomHead,
                   AvatarTextureSlots.bomAux3] {
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy
                    .mayFetchRawTextureForExport(id: id),
                "\(id)")
        }
        // Real textures a face can carry stay fetchable.
        for id in [AvatarTextureSlots.blankId,
                   AvatarTextureSlots.imgInvisible,
                   AvatarTextureSlots.imgTransparent] {
            XCTAssertTrue(
                CapabilityAssetSentinelPolicy
                    .mayFetchRawTextureForExport(id: id),
                "\(id)")
        }
    }

    func test1873RawAssetExportByType() {
        let sentinels = [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgTransparent,
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.bomAux3,
        ]
        // Non-texture types refuse the full set.
        for id in sentinels {
            for assetType in [1, 7, 10, 20, 57] {
                XCTAssertFalse(
                    CapabilityAssetSentinelPolicy
                        .mayFetchRawAssetForExport(
                            id: id, assetType: assetType),
                    "\(id) type \(assetType)")
            }
        }
        // Texture-typed slots keep blank/invisible,
        // refuse BoM and null.
        for assetType in [0, 12, 15, 18, 19] {
            XCTAssertTrue(
                CapabilityAssetSentinelPolicy
                    .mayFetchRawAssetForExport(
                        id: AvatarTextureSlots.blankId,
                        assetType: assetType))
            XCTAssertTrue(
                CapabilityAssetSentinelPolicy
                    .mayFetchRawAssetForExport(
                        id: AvatarTextureSlots.imgInvisible,
                        assetType: assetType))
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy
                    .mayFetchRawAssetForExport(
                        id: AvatarTextureSlots.bomHead,
                        assetType: assetType))
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy
                    .mayFetchRawAssetForExport(
                        id: AvatarTextureSlots.nullId,
                        assetType: assetType))
        }
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000000187")!
        for assetType in [0, 1, 7, 10, 20, 57] {
            XCTAssertTrue(
                CapabilityAssetSentinelPolicy
                    .mayFetchRawAssetForExport(
                        id: ordinary, assetType: assetType))
        }
    }
}

/// Session 1874 (Android 1a6b296c): .oxp export audit
/// ignores sentinel material and BoM texture ids but
/// keeps blank/invisible/transparent textures.
final class Session1874OxpAuditTests: XCTestCase {
    func test1874MaterialAuditRefusesFullSentinelSet() {
        for id in [AvatarTextureSlots.nullId,
                   AvatarTextureSlots.blankId,
                   AvatarTextureSlots.imgInvisible,
                   AvatarTextureSlots.imgTransparent,
                   AvatarTextureSlots.bomHead,
                   AvatarTextureSlots.bomAux3] {
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy
                    .mayAuditMaterialId(id),
                "\(id)")
        }
        let ordinary = UUID(uuidString:
            "00000000-0000-0000-0000-000000000174")!
        XCTAssertTrue(
            CapabilityAssetSentinelPolicy
                .mayAuditMaterialId(ordinary))
        // Collection: sentinels dropped, duplicates
        // collapsed, first-seen order kept.
        let other = UUID(uuidString:
            "00000000-0000-0000-0000-000000000175")!
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .auditableMaterialIds([
                    AvatarTextureSlots.bomHead,
                    ordinary,
                    AvatarTextureSlots.blankId,
                    other,
                    ordinary,
                    AvatarTextureSlots.nullId,
                ]),
            [ordinary, other])
    }

    func test1874TextureAuditKeepsRealTextures() {
        for id in [AvatarTextureSlots.nullId,
                   AvatarTextureSlots.bomHead,
                   AvatarTextureSlots.bomAux3] {
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy
                    .mayAuditTextureId(id),
                "\(id)")
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy
                    .mayIndexInventoryAssetIdForExport(id),
                "\(id)")
        }
        for id in [AvatarTextureSlots.blankId,
                   AvatarTextureSlots.imgInvisible,
                   AvatarTextureSlots.imgTransparent] {
            XCTAssertTrue(
                CapabilityAssetSentinelPolicy
                    .mayAuditTextureId(id),
                "\(id)")
            // Session 1875 (Android 27ad84c5): no
            // sentinel inventory record indexes as an
            // eligibility match any more.
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy
                    .mayIndexInventoryAssetIdForExport(id),
                "\(id)")
        }
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .auditableTextureIds([
                    AvatarTextureSlots.blankId,
                    AvatarTextureSlots.bomHead,
                    AvatarTextureSlots.imgInvisible,
                    AvatarTextureSlots.blankId,
                    AvatarTextureSlots.nullId,
                ]),
            [AvatarTextureSlots.blankId,
             AvatarTextureSlots.imgInvisible])
    }
}

/// Session 1875 (Android 27ad84c5): sentinel
/// task-asset ids are masked, sentinel task/item
/// ids refused, sentinel inventory records never
/// index for export eligibility.
final class Session1875TaskAssetTests: XCTestCase {
    private let sentinels = [
        AvatarTextureSlots.nullId,
        AvatarTextureSlots.blankId,
        AvatarTextureSlots.imgInvisible,
        AvatarTextureSlots.imgTransparent,
        AvatarTextureSlots.bomHead,
        AvatarTextureSlots.bomAux3,
    ]
    private let ordinary = UUID(uuidString:
        "00000000-0000-0000-0000-000000000175")!
    private let agent = UUID(uuidString:
        "00000000-0000-0000-0000-000000000176")!

    func test1875TaskTransferRefusalAndMasking() {
        for id in sentinels {
            XCTAssertEqual(
                CapabilityAssetSentinelPolicy
                    .taskTransferRefusal(
                        taskId: id, itemId: ordinary),
                "This task item has no readable task ID.",
                "\(id)")
            XCTAssertEqual(
                CapabilityAssetSentinelPolicy
                    .taskTransferRefusal(
                        taskId: ordinary, itemId: id),
                "This task item has no readable item ID.",
                "\(id)")
            XCTAssertNil(
                CapabilityAssetSentinelPolicy
                    .readableAssetId(id), "\(id)")
            XCTAssertEqual(
                CapabilityAssetSentinelPolicy
                    .effectiveTaskOwnerId(
                        ownerId: id, agentId: agent),
                agent, "\(id)")
            XCTAssertEqual(
                CapabilityAssetSentinelPolicy
                    .effectiveTaskAssetId(assetId: id),
                AvatarTextureSlots.nullId, "\(id)")
            XCTAssertEqual(
                CapabilityAssetSentinelPolicy
                    .bundledContentAssetId(
                        assetId: id, itemId: ordinary),
                ordinary, "\(id)")
            XCTAssertFalse(
                CapabilityAssetSentinelPolicy
                    .mayIndexInventoryAssetIdForExport(id),
                "\(id)")
        }
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .taskTransferRefusal(
                    taskId: ordinary, itemId: agent))
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .readableAssetId(ordinary), ordinary)
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .readableAssetId(nil))
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .effectiveTaskOwnerId(
                    ownerId: nil, agentId: agent), agent)
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .effectiveTaskAssetId(assetId: ordinary),
            ordinary)
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .bundledContentAssetId(
                    assetId: ordinary, itemId: agent),
            ordinary)
        XCTAssertTrue(
            CapabilityAssetSentinelPolicy
                .mayIndexInventoryAssetIdForExport(ordinary))
    }

    func test1875TaskContentFetchRoute() {
        typealias Policy = CapabilityAssetSentinelPolicy
        // Masked asset (sentinel or missing) with a
        // readable task: task transfer, any type.
        for id in sentinels {
            XCTAssertEqual(
                Policy.taskContentFetchRoute(
                    taskId: ordinary, itemId: agent,
                    assetId: id, isScript: false,
                    isNotecard: false),
                .taskTransfer, "\(id)")
        }
        XCTAssertEqual(
            Policy.taskContentFetchRoute(
                taskId: ordinary, itemId: agent,
                assetId: nil, isScript: false,
                isNotecard: false),
            .taskTransfer)
        // Script/notecard with readable asset still
        // task-transfers; other types raw-fetch.
        XCTAssertEqual(
            Policy.taskContentFetchRoute(
                taskId: ordinary, itemId: agent,
                assetId: agent, isScript: true,
                isNotecard: false),
            .taskTransfer)
        XCTAssertEqual(
            Policy.taskContentFetchRoute(
                taskId: ordinary, itemId: agent,
                assetId: agent, isScript: false,
                isNotecard: true),
            .taskTransfer)
        XCTAssertEqual(
            Policy.taskContentFetchRoute(
                taskId: ordinary, itemId: agent,
                assetId: agent, isScript: false,
                isNotecard: false),
            .rawAsset(agent))
        // Sentinel task/item: never transferred; a
        // readable asset may still be raw-fetched, a
        // masked one has no route.
        XCTAssertEqual(
            Policy.taskContentFetchRoute(
                taskId: AvatarTextureSlots.bomHead,
                itemId: agent, assetId: agent,
                isScript: true, isNotecard: false),
            .rawAsset(agent))
        XCTAssertEqual(
            Policy.taskContentFetchRoute(
                taskId: ordinary,
                itemId: AvatarTextureSlots.blankId,
                assetId: AvatarTextureSlots.imgInvisible,
                isScript: false, isNotecard: false),
            .none)
        XCTAssertEqual(
            Policy.taskContentFetchRoute(
                taskId: nil, itemId: agent,
                assetId: nil, isScript: false,
                isNotecard: false),
            .none)
    }
}

/// Mirror cycle 1004 (Android 4e1a8ef9): sentinel
/// script asset ids are masked in the editor load
/// mode and refused by the LSL include resolver.
/// Append to LinkpointTests/EepSettingsPolicyTests.swift
/// beside Session1875TaskAssetTests at landing.
final class Mirror1004ScriptAssetSentinelTests: XCTestCase {
    private let sentinels: [UUID?] = [
        nil,
        UUID(uuidString:
            "00000000-0000-0000-0000-000000000000")!,
        // Blank, invisible, transparent, BoM head:
        // Android 4e1a8ef9 test list verbatim, plus
        // default-avatar (session 1908, Android
        // d4599db8 editor/include test lists).
        UUID(uuidString:
            "5748decc-f629-461c-9a36-a35a221fe21f")!,
        UUID(uuidString:
            "38b86f85-2575-52a9-a531-23108d8da837")!,
        UUID(uuidString:
            "8dcd4a48-2d37-4909-9f78-f7a9eb4ef903")!,
        UUID(uuidString:
            "5a9f4a74-30f2-821c-b88d-70499d3e7183")!,
        UUID(uuidString:
            "c228d1cf-4b5d-4ba8-84f4-899a0796aa97")!,
    ]
    private let concrete = UUID(uuidString:
        "11111111-2222-3333-4444-555555555555")!

    func testSentinelScriptAssetIdsAreMasked() {
        for sentinel in sentinels {
            XCTAssertTrue(
                CapabilityAssetSentinelPolicy
                    .isMaskedOrMissingScriptAssetId(sentinel))
            XCTAssertEqual(
                CapabilityAssetSentinelPolicy
                    .scriptEditorLoadMode(
                        isTaskScript: true,
                        assetId: sentinel),
                .taskTransfer)
            XCTAssertEqual(
                CapabilityAssetSentinelPolicy
                    .scriptEditorLoadMode(
                        isTaskScript: false,
                        assetId: sentinel),
                .missingAssetError)
            XCTAssertEqual(
                CapabilityAssetSentinelPolicy
                    .lslIncludeRefusal(
                        itemName: "masked.lsl",
                        assetId: sentinel),
                "Inventory script \"masked.lsl\""
                    + " has no readable asset ID")
        }
        XCTAssertFalse(
            CapabilityAssetSentinelPolicy
                .isMaskedOrMissingScriptAssetId(concrete))
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .lslIncludeRefusal(
                    itemName: "door_config.lsl",
                    assetId: concrete))
    }

    func testLoadModePrecedence() {
        typealias Policy = CapabilityAssetSentinelPolicy
        XCTAssertEqual(
            Policy.scriptEditorLoadMode(
                isTaskScript: false,
                assetId: concrete),
            .viewerAsset(concrete))
        XCTAssertEqual(
            Policy.scriptEditorLoadMode(
                isTaskScript: true,
                assetId: concrete),
            .viewerAsset(concrete))
        // New-script template beats a masked id, but
        // not read-only; read-only task restriction
        // beats a readable id (Android precedence).
        XCTAssertEqual(
            Policy.scriptEditorLoadMode(
                isTaskScript: false,
                assetId: nil,
                isNewScript: true),
            .newScriptTemplate)
        XCTAssertEqual(
            Policy.scriptEditorLoadMode(
                isTaskScript: true,
                assetId: concrete,
                isNewScript: true,
                readOnly: true),
            .taskRestrictedReadOnly)
        XCTAssertEqual(
            Policy.scriptEditorLoadMode(
                isTaskScript: false,
                assetId: nil,
                isNewScript: true,
                readOnly: true),
            .missingAssetError)
    }
}

/// Session 1877 (Android 60efefd2): sentinel
/// `new_asset` ids from script/notecard saves
/// are masked exactly like the null UUID.
final class Session1877NewTextAssetIdTests: XCTestCase {
    private let sentinels = [
        AvatarTextureSlots.nullId,
        AvatarTextureSlots.blankId,
        AvatarTextureSlots.imgInvisible,
        AvatarTextureSlots.imgTransparent,
        AvatarTextureSlots.bomHead,
        AvatarTextureSlots.bomAux3,
    ]
    private let ordinary = UUID(uuidString:
        "00000000-0000-0000-0000-000000000187")!

    func test1877SentinelNewAssetMasked() {
        for id in sentinels {
            XCTAssertNil(
                CapabilityAssetSentinelPolicy
                    .newTextAssetIdAfterSave(id),
                "\(id)")
        }
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .newTextAssetIdAfterSave(nil))
    }

    func test1877OrdinaryNewAssetKept() {
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .newTextAssetIdAfterSave(ordinary),
            ordinary)
    }
}

/// Mirror cycle 1005 (Android 5d5a7f98): sentinel
/// ids in an asset-upload completion reply are
/// masked like the null UUID; the surviving real
/// id fills both roles, and a both-sentinel reply
/// fails like one returning neither. Blank and
/// invisible stay real on texture uploads.
final class Mirror1005UploadCompletionTests: XCTestCase {
    private let realAsset = UUID(uuidString:
        "00000000-0000-0000-0000-000000001005")!
    private let realItem = UUID(uuidString:
        "00000000-0000-0000-0000-000000002005")!

    private func completionXml(
        asset: UUID?, item: UUID?
    ) -> Data {
        var xml = "<llsd><map>"
            + "<key>state</key><string>complete</string>"
        if let asset {
            xml += "<key>new_asset</key><uuid>"
                + asset.uuidString.lowercased()
                + "</uuid>"
        }
        if let item {
            xml += "<key>new_inventory_item</key><uuid>"
                + item.uuidString.lowercased()
                + "</uuid>"
        }
        return Data((xml + "</map></llsd>").utf8)
    }

    func test1005ResolvedCompletionMatrix() {
        let policy = CapabilityAssetSentinelPolicy.self
        // Mesh: blank new_asset falls back to item.
        var resolved = policy.resolvedUploadCompletion(
            assetId: AvatarTextureSlots.blankId,
            itemId: realItem, assetType: "mesh")
        XCTAssertEqual(resolved?.assetId, realItem)
        XCTAssertEqual(resolved?.inventoryItemId, realItem)
        // BoM item falls back to the real asset.
        resolved = policy.resolvedUploadCompletion(
            assetId: realAsset,
            itemId: AvatarTextureSlots.bomHead,
            assetType: "mesh")
        XCTAssertEqual(resolved?.assetId, realAsset)
        XCTAssertEqual(
            resolved?.inventoryItemId, realAsset)
        // Both sentinel: no minted asset or item.
        XCTAssertNil(policy.resolvedUploadCompletion(
            assetId: AvatarTextureSlots.bomHead,
            itemId: AvatarTextureSlots.blankId,
            assetType: "mesh"))
        XCTAssertNil(policy.resolvedUploadCompletion(
            assetId: AvatarTextureSlots.nullId,
            itemId: nil, assetType: "texture"))
        // Texture: blank/invisible stay real, BoM
        // is masked on any upload.
        resolved = policy.resolvedUploadCompletion(
            assetId: AvatarTextureSlots.blankId,
            itemId: realItem, assetType: "texture")
        XCTAssertEqual(
            resolved?.assetId, AvatarTextureSlots.blankId)
        XCTAssertEqual(resolved?.inventoryItemId, realItem)
        resolved = policy.resolvedUploadCompletion(
            assetId: AvatarTextureSlots.imgInvisible,
            itemId: realItem, assetType: "texture")
        XCTAssertEqual(
            resolved?.assetId,
            AvatarTextureSlots.imgInvisible)
        resolved = policy.resolvedUploadCompletion(
            assetId: AvatarTextureSlots.bomHead,
            itemId: realItem, assetType: "texture")
        XCTAssertEqual(resolved?.assetId, realItem)
        // Ordinary pair is untouched.
        resolved = policy.resolvedUploadCompletion(
            assetId: realAsset, itemId: realItem,
            assetType: "mesh")
        XCTAssertEqual(resolved?.assetId, realAsset)
        XCTAssertEqual(resolved?.inventoryItemId, realItem)
    }

    func test1005ParserNewFileAndUpdate() {
        let codec = InventoryUploadLlsdCodec.self
        // New-file mesh: blank asset, real item.
        var result = codec.parseStep2CompletionResponse(
            completionXml(
                asset: AvatarTextureSlots.blankId,
                item: realItem),
            kind: .newFile(assetType: "mesh"))
        XCTAssertEqual(
            try? result.get().assetId, realItem)
        XCTAssertEqual(
            try? result.get().inventoryItemId, realItem)
        // Both sentinel fails like neither returned.
        result = codec.parseStep2CompletionResponse(
            completionXml(
                asset: AvatarTextureSlots.bomHead,
                item: AvatarTextureSlots.blankId),
            kind: .newFile(assetType: "mesh"))
        if case .failure(.malformedResponse) = result {
            // Expected.
        } else {
            XCTFail("both-sentinel must fail")
        }
        // Texture blank asset is kept.
        result = codec.parseStep2CompletionResponse(
            completionXml(
                asset: AvatarTextureSlots.blankId,
                item: realItem),
            kind: .newFile(assetType: "texture"))
        XCTAssertEqual(
            try? result.get().assetId,
            AvatarTextureSlots.blankId)
        // Update: sentinel asset is the null marker
        // (caller refreshes), never the item id, and
        // a sentinel item is masked to nil.
        result = codec.parseStep2CompletionResponse(
            completionXml(
                asset: AvatarTextureSlots.bomHead,
                item: AvatarTextureSlots.blankId),
            kind: .update(assetType: "notecard"))
        XCTAssertEqual(
            try? result.get().assetId,
            AvatarTextureSlots.nullId)
        XCTAssertNil(try? result.get().inventoryItemId)
    }

    func test1005SnapshotCodecItemOnlyReply() {
        // A reply whose new_asset is missing but
        // whose item survived still parses; the
        // caller resolves the fallback.
        let result = SnapshotLlsdCodec
            .parseConfirmResponse(completionXml(
                asset: nil, item: realItem))
        XCTAssertEqual(
            try? result.get().inventoryItemID,
            realItem.uuidString.lowercased())
        let neither = SnapshotLlsdCodec
            .parseConfirmResponse(completionXml(
                asset: nil, item: nil))
        if case .failure(.malformedResponse) = neither {
            // Expected.
        } else {
            XCTFail("neither id must fail")
        }
    }
}

final class Session1878LegacyBakedTests: XCTestCase {
    private let policy = CapabilityAssetSentinelPolicy.self
    private let realBake = UUID(uuidString:
        "11111111-2222-3333-4444-555555555555")!
    private let fallbackBake = UUID(uuidString:
        "66666666-7777-8888-9999-aaaaaaaaaaaa")!

    func test1878BomNewAssetFallsBackToAssetId() {
        // Android d89a4e53: BoM-upper new_asset with a
        // real asset_id commits the fallback id, never
        // the sentinel, with no UDP fallback needed.
        XCTAssertEqual(
            policy.legacyBakedTextureUploadId(
                newAsset: AvatarTextureSlots.bomUpper,
                assetId: fallbackBake),
            fallbackBake)
        // Every BoM sentinel is masked, not just upper.
        for bom in [AvatarTextureSlots.bomHead,
                    AvatarTextureSlots.bomLower,
                    AvatarTextureSlots.bomEyes,
                    AvatarTextureSlots.bomHair,
                    AvatarTextureSlots.bomAux1] {
            XCTAssertEqual(
                policy.legacyBakedTextureUploadId(
                    newAsset: bom, assetId: fallbackBake),
                fallbackBake)
        }
        // Null/missing new_asset falls back the same.
        XCTAssertEqual(
            policy.legacyBakedTextureUploadId(
                newAsset: AvatarTextureSlots.nullId,
                assetId: fallbackBake),
            fallbackBake)
        XCTAssertEqual(
            policy.legacyBakedTextureUploadId(
                newAsset: nil, assetId: fallbackBake),
            fallbackBake)
        // A real new_asset wins over asset_id.
        XCTAssertEqual(
            policy.legacyBakedTextureUploadId(
                newAsset: realBake,
                assetId: fallbackBake),
            realBake)
    }

    func test1878BothMaskedFallsThroughToUdp() {
        // Both ids BoM/null/missing: nil, so the caller
        // runs the UDP upload instead of committing a
        // sentinel baked layer or caching its hash.
        XCTAssertNil(policy.legacyBakedTextureUploadId(
            newAsset: AvatarTextureSlots.bomUpper,
            assetId: AvatarTextureSlots.bomUpper))
        XCTAssertNil(policy.legacyBakedTextureUploadId(
            newAsset: AvatarTextureSlots.bomUpper,
            assetId: AvatarTextureSlots.nullId))
        XCTAssertNil(policy.legacyBakedTextureUploadId(
            newAsset: nil, assetId: nil))
        // The UDP fallback's returned id gets the same
        // guard: BoM/null/missing commit nothing.
        XCTAssertNil(policy.legacyBakedTextureUdpUploadId(
            AvatarTextureSlots.bomUpper))
        XCTAssertNil(policy.legacyBakedTextureUdpUploadId(
            AvatarTextureSlots.nullId))
        XCTAssertNil(
            policy.legacyBakedTextureUdpUploadId(nil))
        XCTAssertEqual(
            policy.legacyBakedTextureUdpUploadId(realBake),
            realBake)
    }

    func test1878BlankInvisibleTransparentStayReal() {
        // Texture rule, not the full sentinel set:
        // blank/invisible/transparent are real texture
        // assets and stay committable baked ids.
        for id in [AvatarTextureSlots.blankId,
                   AvatarTextureSlots.imgInvisible,
                   AvatarTextureSlots.imgTransparent] {
            XCTAssertEqual(
                policy.legacyBakedTextureUploadId(
                    newAsset: id, assetId: fallbackBake),
                id)
            XCTAssertEqual(
                policy.legacyBakedTextureUdpUploadId(id),
                id)
        }
    }
}

// Session 1886 (Android 79f7e0c9): EEP sky/water
// texture BoM sentinel masking, Android EnvTest
// vectors verbatim (fallback ids take the viewer
// default, sun takes nil, invisible kept).
final class Session1886EnvironmentTextureTests: XCTestCase {
    private let bomUpper = UUID(
        uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317")!
    private let invisible = UUID(
        uuidString: "38b86f85-2575-52a9-a531-23108d8da837")!
    private let fallback = UUID(
        uuidString: "40000000-0000-0000-0000-000000000001")!
    private let nullId = CapabilityAssetNullIdPolicy.nullId

    func testBomEnvironmentTextureFallsBackLikeNil() {
        // cloud/bloom/moon/rainbow/halo and water
        // normal/transparent share this guard.
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .environmentTextureId(
                    bomUpper, fallback: fallback),
            fallback)
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .environmentTextureId(
                    nullId, fallback: fallback),
            fallback)
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .environmentTextureId(
                    nil, fallback: fallback),
            fallback)
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .environmentTextureId(
                    invisible, fallback: fallback),
            invisible)
    }

    func testBomSunTextureMaskedToNil() {
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .environmentSunTextureId(bomUpper))
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .environmentSunTextureId(nullId))
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .environmentSunTextureId(nil))
        XCTAssertEqual(
            CapabilityAssetSentinelPolicy
                .environmentSunTextureId(invisible),
            invisible)
    }
}
