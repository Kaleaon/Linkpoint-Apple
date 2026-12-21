// ExtEnvironmentAndParcelAdminTests.swift — Pure-Swift unit tests for
// `ExtEnvironmentLlsdCodec`, `LiveExtEnvironmentGateway`, `CapsGonePolicy`
// 404/410 fallback, `EepEditorSessionState` grid-apply authority gating,
// and `TeleportStore` async parcel mutation routing (no `linkpoint_base`).

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
final class ExtEnvironmentAndParcelAdminTests: XCTestCase {
    // MARK: - ExtEnvironmentLlsdCodec

    func testExtEnvironmentCodecValidatesTrustedHttpsAndRejectsUntrustedHosts() {
        let caps = [
            "ExtEnvironment": "https://sim1042.agni.lindenlab.com:12043/cap/11111111-2222-3333-4444-555555555555",
        ]
        XCTAssertEqual(
            ExtEnvironmentLlsdCodec.validatedCapabilityURL(from: caps, policy: .publicOnly),
            "https://sim1042.agni.lindenlab.com:12043/cap/11111111-2222-3333-4444-555555555555"
        )

        let privateHostCaps = [
            "ExtEnvironment": "https://127.0.0.1:9000/cap/local-env",
        ]
        XCTAssertNil(
            ExtEnvironmentLlsdCodec.validatedCapabilityURL(from: privateHostCaps, policy: .publicOnly)
        )

        let insecureCaps = [
            "ExtEnvironment": "http://sim1042.agni.lindenlab.com:12043/cap/insecure",
        ]
        XCTAssertNil(
            ExtEnvironmentLlsdCodec.validatedCapabilityURL(from: insecureCaps, policy: .publicOnly)
        )
    }

    func testExtEnvironmentCodecBuildsParcelAndRegionURLs() {
        let base = "https://sim1042.agni.lindenlab.com:12043/cap/abcd-1234"
        let regionURL = ExtEnvironmentLlsdCodec.buildRequestURL(
            capabilityUrl: base,
            scope: .region,
            parcelLocalId: 42
        )
        XCTAssertEqual(regionURL?.absoluteString, base)

        let parcelURL = ExtEnvironmentLlsdCodec.buildRequestURL(
            capabilityUrl: base,
            scope: .parcel,
            parcelLocalId: 42
        )
        XCTAssertEqual(parcelURL?.absoluteString, "\(base)?parcelid=42")

        let missingParcelURL = ExtEnvironmentLlsdCodec.buildRequestURL(
            capabilityUrl: base,
            scope: .parcel,
            parcelLocalId: nil
        )
        XCTAssertNil(missingParcelURL)
    }

    func testExtEnvironmentCodecEncodesSkyWaterAndDayCycleLlsdXml() throws {
        var draft = EepDraftState.fromEnvironment(
            EepEnvironmentSnapshot(
                sky: EepSkyParameters(
                    sunAzimuth: 210,
                    sunElevation: 35,
                    sunlightR: 1.1,
                    sunlightG: 0.9,
                    sunlightB: 0.7,
                    ambientLevel: 0.4,
                    hazeDensity: 1.2,
                    gamma: 1.25
                ),
                water: EepWaterParameters(
                    fogR: 0.1,
                    fogG: 0.2,
                    fogB: 0.3,
                    waterFogDensity: 5.5,
                    waveSpeed: -0.75
                ),
                dayLengthSeconds: 21_600.0
            ),
            assetName: "Sunset & <Glow>"
        )
        draft.useFourPhaseCycle = true
        draft.timeOfDayFraction = 0.5

        let payload = ExtEnvironmentLlsdCodec.encodeApplyPayload(
            draft: draft,
            scope: .parcel,
            parcelLocalId: 17
        )
        let xml = try XCTUnwrap(String(data: payload, encoding: .utf8))
        XCTAssertTrue(xml.contains("<llsd><map>"))
        XCTAssertTrue(xml.contains("<key>scope</key><string>parcel</string>"))
        XCTAssertTrue(xml.contains("<key>parcel_id</key><integer>17</integer>"))
        XCTAssertTrue(xml.contains("<key>day_name</key><string>Sunset &amp; &lt;Glow&gt;</string>"))
        XCTAssertTrue(xml.contains("<key>day_length</key><integer>21600</integer>"))
        XCTAssertTrue(xml.contains("<key>day_offset</key><integer>10800</integer>"))
        XCTAssertTrue(xml.contains("<key>use_four_phase_cycle</key><boolean>true</boolean>"))
        XCTAssertTrue(xml.contains("<key>sun_azimuth</key><real>210</real>"))
        XCTAssertTrue(xml.contains("<key>sun_elevation</key><real>35</real>"))
        XCTAssertTrue(xml.contains("<key>water_fog_density</key><real>5.5</real>"))
        XCTAssertTrue(xml.contains("<key>wave1_direction</key><array><real>-0.75</real><real>0.0</real></array>"))
    }

    func testExtEnvironmentCodecAndDraftXmlEmitCanonicalFiveTrackDayCyclePassingPolicyClassify() throws {
        var draft = EepDraftState.fromEnvironment(
            EepEnvironmentSnapshot(
                sky: EepSkyParameters(sunAzimuth: 120, sunElevation: 22),
                water: EepWaterParameters(fogB: 0.62, waterFogDensity: 4.5),
                dayLengthSeconds: 14_400.0
            ),
            assetName: "Alpine Five Track",
            saveTarget: .dayCycle
        )
        draft.useFourPhaseCycle = true
        draft.timeOfDayFraction = 0.5
        _ = draft.dayCycle.addKeyframe(
            to: .sky1,
            at: 0.5,
            sky: EepSkyParameters(sunAzimuth: 185, sunElevation: 68),
            presetName: "Midday",
            id: "frame_sky1_noon"
        )
        _ = draft.dayCycle.addKeyframe(
            to: .sky2,
            at: 0.25,
            sky: EepSkyParameters(sunAzimuth: 95, sunElevation: 15),
            presetName: "Skybox Dawn",
            id: "frame_sky2_dawn"
        )

        // 1. ExtEnvironment PUT payload emits canonical tracks + frames and passes EepSettingsPolicy.classify.
        let putData = ExtEnvironmentLlsdCodec.encodeApplyPayload(
            draft: draft,
            scope: .parcel,
            parcelLocalId: 23
        )
        let putXml = try XCTUnwrap(String(data: putData, encoding: .utf8))
        XCTAssertTrue(putXml.contains("<key>tracks</key><array>"))
        XCTAssertTrue(putXml.contains("<key>frames</key><map>"))
        XCTAssertTrue(putXml.contains("<key>key_keyframe</key>"))
        XCTAssertTrue(putXml.contains("<key>key_name</key><string>frame_sky2_dawn</string>"))

        let putDescriptor = try XCTUnwrap(ExtEnvironmentLlsdCodec.extractPayloadDescriptor(from: putData))
        XCTAssertTrue(putDescriptor.hasEnvelopeDayCycle)
        XCTAssertEqual(putDescriptor.frameCount, 4)
        XCTAssertEqual(putDescriptor.trackEntryCount, 4)
        let putDecision = ExtEnvironmentLlsdCodec.classifySettingsPayload(putDescriptor)
        XCTAssertEqual(
            putDecision,
            .valid(kind: .dayCycle, name: "Alpine Five Track", dayLength: 14_400.0, dayOffset: 7_200.0)
        )

        // 2. Inventory settings asset XML from EepDraftState.toExtEnvironmentLlsdXml also passes classify.
        let assetXml = draft.toExtEnvironmentLlsdXml(scope: .parcel)
        let assetData = Data(assetXml.utf8)
        let assetDescriptor = try XCTUnwrap(ExtEnvironmentLlsdCodec.extractPayloadDescriptor(from: assetData))
        XCTAssertFalse(assetDescriptor.hasEnvelopeDayCycle)
        XCTAssertTrue(assetDescriptor.rootKeys.contains("tracks"))
        XCTAssertTrue(assetDescriptor.rootKeys.contains("frames"))
        XCTAssertEqual(assetDescriptor.frameCount, 4)
        XCTAssertEqual(assetDescriptor.trackEntryCount, 4)
        let assetDecision = EepSettingsPolicy.classify(assetDescriptor)
        XCTAssertEqual(
            assetDecision,
            .valid(kind: .dayCycle, name: "Alpine Five Track", dayLength: 14_400.0, dayOffset: 7_200.0)
        )

        // 3. Fixed mode keeps flat sky/water serialization without tracks/frames.
        draft.useFourPhaseCycle = false
        let fixedData = ExtEnvironmentLlsdCodec.encodeApplyPayload(
            draft: draft,
            scope: .region,
            parcelLocalId: nil
        )
        let fixedXml = try XCTUnwrap(String(data: fixedData, encoding: .utf8))
        XCTAssertTrue(fixedXml.contains("<key>use_four_phase_cycle</key><boolean>false</boolean>"))
        XCTAssertTrue(fixedXml.contains("<key>sky</key><map>"))
        XCTAssertTrue(fixedXml.contains("<key>water</key><map>"))
        XCTAssertFalse(fixedXml.contains("<key>tracks</key>"))
    }

    // MARK: - LiveExtEnvironmentGateway & CapsGonePolicy

    func testExtEnvironmentGatewayPublishesOnHttp200AndUpdatesBaseline() async {
        let ownerId = UUID()
        let parcel = ParcelAdminParcel(localId: 12, ownerId: ownerId)
        let capUrl = "https://sim1042.agni.lindenlab.com:12043/cap/env-live"
        var capturedRequest: URLRequest?

        let gateway = LiveExtEnvironmentGateway(
            capabilitiesProvider: { ["ExtEnvironment": capUrl] },
            endpointPolicyProvider: { .publicOnly },
            dataLoader: { request in
                capturedRequest = request
                let response = Data("<llsd><map><key>success</key><boolean>true</boolean></map></llsd>".utf8)
                return (response, 200)
            }
        )

        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(regionName: "Caldera", parcelLocalId: 12, parcelName: "Pier"),
            isConnected: true
        )
        session.updateGridApplySupport(
            hasExtEnvironmentCapability: true,
            parcel: parcel,
            selfId: ownerId,
            groups: []
        )
        XCTAssertTrue(session.supportsParcelGridApply)
        XCTAssertFalse(session.supportsRegionGridApply)

        _ = session.updateDraftAndPreview { $0.sunElevation = 18 }
        let authority = ParcelAdminAuthorityContext(parcel: parcel, selfId: ownerId, groups: [])

        let outcome = await gateway.applyEnvironment(
            draft: session.draft,
            scope: .parcel,
            parcelLocalId: 12,
            parcelName: "Pier",
            regionName: "Caldera",
            authority: authority,
            isEstateManager: false,
            hasSession: true
        )

        XCTAssertEqual(capturedRequest?.httpMethod, "PUT")
        XCTAssertEqual(capturedRequest?.url?.absoluteString, "\(capUrl)?parcelid=12")
        XCTAssertEqual(
            capturedRequest?.value(forHTTPHeaderField: "Content-Type"),
            ExtEnvironmentLlsdCodec.contentType
        )
        if case .applied(let updated) = outcome {
            session.completeGridApply(scope: .parcel, updatedRegionEnvironment: updated)
            XCTAssertFalse(session.isWorking)
            XCTAssertFalse(session.hasLocalOverride)
            XCTAssertEqual(session.draft.sunElevation, 18, accuracy: 1e-4)
            XCTAssertEqual(session.statusMessage, "Applied EEP to parcel")
        } else {
            XCTFail("Expected .applied outcome, got \(outcome)")
        }
    }

    func testExtEnvironmentGatewayHandlesHttp404And410ViaCapsGonePolicyWithoutDisconnecting() async {
        for goneStatus in [404, 410] {
            let ownerId = UUID()
            let parcel = ParcelAdminParcel(localId: 9, ownerId: ownerId)
            let capUrl = "https://sim1042.agni.lindenlab.com:12043/cap/env-\(goneStatus)"
            let lifecycle = SessionLifecycleStore()
            lifecycle.applyCapabilities(["ExtEnvironment": capUrl])
            XCTAssertEqual(lifecycle.sessionCapabilities["ExtEnvironment"], capUrl)

            let gateway = LiveExtEnvironmentGateway(
                capabilitiesProvider: { lifecycle.sessionCapabilities },
                endpointPolicyProvider: { lifecycle.endpointSecurityPolicy },
                onCapabilityGone: { goneUrl in
                    lifecycle.forgetGoneCapability(ExtEnvironmentLlsdCodec.capabilityKey, matching: goneUrl)
                },
                dataLoader: { _ in (Data(), goneStatus) }
            )

            var session = EepEditorSessionState(
                environment: EepEnvironmentSnapshot(regionName: "Caldera", parcelLocalId: 9, parcelName: "Deck"),
                isConnected: true
            )
            session.updateGridApplySupport(
                hasExtEnvironmentCapability: true,
                parcel: parcel,
                selfId: ownerId,
                groups: []
            )
            _ = session.updateDraftAndPreview { $0.sunlightR = 1.35 }

            let authority = ParcelAdminAuthorityContext(parcel: parcel, selfId: ownerId, groups: [])
            let outcome = await gateway.applyEnvironment(
                draft: session.draft,
                scope: .parcel,
                parcelLocalId: 9,
                parcelName: "Deck",
                regionName: "Caldera",
                authority: authority,
                isEstateManager: false,
                hasSession: true
            )

            if case .capabilityGone(let error) = outcome {
                XCTAssertEqual(error.status, goneStatus)
                XCTAssertEqual(error.what, "ExtEnvironment")
            } else {
                XCTFail("Expected .capabilityGone for HTTP \(goneStatus), got \(outcome)")
            }

            // Capability is forgotten for this session; grid apply disables while draft edits stay intact.
            XCTAssertNil(lifecycle.sessionCapabilities["ExtEnvironment"])
            let stillHasCap = ExtEnvironmentLlsdCodec.validatedCapabilityURL(
                from: lifecycle.sessionCapabilities,
                policy: lifecycle.endpointSecurityPolicy
            ) != nil
            session.updateGridApplySupport(
                hasExtEnvironmentCapability: stillHasCap,
                parcel: parcel,
                selfId: ownerId,
                groups: []
            )
            session.failGridApply(scope: .parcel, message: "Capability gone")
            XCTAssertFalse(session.supportsParcelGridApply)
            XCTAssertFalse(session.supportsRegionGridApply)
            XCTAssertEqual(session.draft.sunlightR, 1.35, accuracy: 1e-4)
            XCTAssertTrue(session.hasLocalOverride)
        }
    }

    func testExtEnvironmentGatewayBlocksUnauthorizedVisitorAndUntrustedHostWithoutNetworkCall() async {
        let ownerId = UUID()
        let visitorId = UUID()
        let parcel = ParcelAdminParcel(localId: 5, ownerId: ownerId)
        var networkCalls = 0

        let visitorGateway = LiveExtEnvironmentGateway(
            capabilitiesProvider: {
                ["ExtEnvironment": "https://sim1042.agni.lindenlab.com:12043/cap/env-auth"]
            },
            endpointPolicyProvider: { .publicOnly },
            dataLoader: { _ in
                networkCalls += 1
                return (Data(), 200)
            }
        )

        let visitorOutcome = await visitorGateway.applyEnvironment(
            draft: EepDraftState.fromEnvironment(.fallback),
            scope: .parcel,
            parcelLocalId: 5,
            parcelName: "Plaza",
            regionName: "Caldera",
            authority: ParcelAdminAuthorityContext(parcel: parcel, selfId: visitorId, groups: []),
            isEstateManager: false,
            hasSession: true
        )
        XCTAssertEqual(visitorOutcome, .notAuthorized)
        XCTAssertEqual(networkCalls, 0)

        let untrustedGateway = LiveExtEnvironmentGateway(
            capabilitiesProvider: { ["ExtEnvironment": "http://192.168.1.50:9000/cap/evil"] },
            endpointPolicyProvider: { .publicOnly },
            dataLoader: { _ in
                networkCalls += 1
                return (Data(), 200)
            }
        )
        let untrustedOutcome = await untrustedGateway.applyEnvironment(
            draft: EepDraftState.fromEnvironment(.fallback),
            scope: .parcel,
            parcelLocalId: 5,
            parcelName: "Plaza",
            regionName: "Caldera",
            authority: ParcelAdminAuthorityContext(parcel: parcel, selfId: ownerId, groups: []),
            isEstateManager: false,
            hasSession: true
        )
        if case .unavailable = untrustedOutcome {
            XCTAssertEqual(networkCalls, 0)
        } else {
            XCTFail("Expected .unavailable for untrusted host, got \(untrustedOutcome)")
        }
    }

    // MARK: - EepEditorSessionState Grid Apply Authority Matrix

    func testEepEditorSessionStateComputesParcelAndRegionGridApplySupport() {
        let ownerId = UUID()
        let visitorId = UUID()
        let estateOwnerId = UUID()
        let groupId = UUID()
        let parcel = ParcelAdminParcel(localId: 10, ownerId: groupId, groupId: groupId, isGroupOwned: true)

        // Missing ExtEnvironment capability disables both even for godlike users.
        let noCap = EepEditorSessionState.computeGridApplySupport(
            hasExtEnvironmentCapability: false,
            parcel: parcel,
            selfId: estateOwnerId,
            groups: [],
            estateOwnerId: estateOwnerId,
            isEstateManager: true,
            isGodlike: true
        )
        XCTAssertFalse(noCap.parcel)
        XCTAssertFalse(noCap.region)

        // Visitor has neither.
        let visitor = EepEditorSessionState.computeGridApplySupport(
            hasExtEnvironmentCapability: true,
            parcel: parcel,
            selfId: visitorId,
            groups: []
        )
        XCTAssertFalse(visitor.parcel)
        XCTAssertFalse(visitor.region)

        // Group officer with landOptions can apply to parcel only, not region.
        let officer = EepEditorSessionState.computeGridApplySupport(
            hasExtEnvironmentCapability: true,
            parcel: parcel,
            selfId: ownerId,
            groups: [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landOptions.rawValue)]
        )
        XCTAssertTrue(officer.parcel)
        XCTAssertFalse(officer.region)

        // Group officer with only landChangeIdentity (no landOptions / landAdmin) cannot apply EEP.
        let identityOnlyOfficer = EepEditorSessionState.computeGridApplySupport(
            hasExtEnvironmentCapability: true,
            parcel: parcel,
            selfId: ownerId,
            groups: [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landChangeIdentity.rawValue)]
        )
        XCTAssertFalse(identityOnlyOfficer.parcel)
        XCTAssertFalse(identityOnlyOfficer.region)

        // Estate manager can apply to both parcel and region.
        let manager = EepEditorSessionState.computeGridApplySupport(
            hasExtEnvironmentCapability: true,
            parcel: parcel,
            selfId: visitorId,
            groups: [],
            estateOwnerId: estateOwnerId,
            isEstateManager: true
        )
        XCTAssertTrue(manager.parcel)
        XCTAssertTrue(manager.region)
    }

    // MARK: - TeleportStore Async Parcel Mutation Routing

    func testTeleportStoreAsyncParcelMutationsRouteThroughGatewayAndHonorSyncWait() async {
        let store = TeleportStore()
        let ownerId = UUID()
        let visitorId = UUID()
        let parcel = ParcelSnapshot(localId: 33, name: "Home", descriptionText: "Old", ownerId: ownerId)
        store.bindSession(gridKey: "sl", name: "Owner")
        store.applyParcelCapabilities(.allLive)
        store.applyParcelInfo(parcel)
        store.parcelSaveWaitPollIntervalNs = 10_000_000
        store.parcelSaveWaitTimeoutSeconds = 0.25

        var receivedProperties: ParcelPropertiesUpdateRequest?
        var receivedAccess: ParcelAccessListUpdateRequest?
        var receivedReturn: ParcelReturnObjectsRequest?

        // Wire only the ParcelAdminGateway-style handlers (leaving onUpdateParcel* nil)
        // to verify unified fallback routing.
        store.saveParcelPropertiesHandler = { request, authority in
            guard authority.canPerform(request.requiredAction) else { return .notAuthorized }
            receivedProperties = request
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(20))
                store.applyParcelInfo(
                    ParcelSnapshot(localId: 33, name: request.name, descriptionText: request.descriptionText, ownerId: ownerId)
                )
            }
            return .sent
        }
        store.updateParcelAccessListHandler = { request, authority in
            guard authority.canPerform(request.requiredAction) else { return .notAuthorized }
            receivedAccess = request
            return .sent
        }
        store.returnParcelObjectsHandler = { request, authority in
            guard authority.canPerform(request.mode.requiredAction) else { return .notAuthorized }
            receivedReturn = request
            return .sent
        }

        let draft = ParcelPropertyUpdateDraft(
            name: "Renamed Home",
            descriptionText: "Updated",
            musicUrl: "https://radio.example.org/stream",
            mediaUrl: "",
            flags: 0
        )

        // Visitor is blocked before reaching the gateway.
        let visitorOutcome = await store.updateParcelProperties(draft: draft, selfId: visitorId, groups: [])
        XCTAssertEqual(visitorOutcome, .notAuthorized)
        XCTAssertNil(receivedProperties)

        // Owner dispatches and receives simulator revision confirmation.
        let ownerOutcome = await store.updateParcelProperties(draft: draft, selfId: ownerId, groups: [])
        XCTAssertEqual(ownerOutcome, .confirmed)
        XCTAssertEqual(receivedProperties?.name, "Renamed Home")

        // Access list update routes through gateway and updates cached list.
        let banEntry = ParcelAccessEntry(id: visitorId, name: "Visitor")
        let visitorBanOk = await store.updateParcelAccessList(
            isBanList: true,
            entries: [banEntry],
            selfId: visitorId,
            groups: []
        )
        XCTAssertFalse(visitorBanOk)
        let ownerBanOk = await store.updateParcelAccessList(
            isBanList: true,
            entries: [banEntry],
            selfId: ownerId,
            groups: []
        )
        XCTAssertTrue(ownerBanOk)
        XCTAssertEqual(receivedAccess?.isBanList, true)
        XCTAssertEqual(store.parcelBanList, [banEntry])

        // Object return routes through gateway and respects authority.
        let visitorReturnOk = await store.returnParcelObjects(kind: .others, selfId: visitorId, groups: [])
        XCTAssertFalse(visitorReturnOk)
        XCTAssertNil(receivedReturn)

        let ownerReturnOk = await store.returnParcelObjects(kind: .others, selfId: ownerId, groups: [])
        XCTAssertTrue(ownerReturnOk)
        XCTAssertEqual(receivedReturn?.mode, .nonGroup)
    }

    // MARK: - EepGridApplyCoordinator

    func testEepGridApplyCoordinatorSyncSessionStateUpdatesFieldsAndSupport() {
        let ownerId = UUID()
        let estateOwnerId = UUID()
        let parcel = ParcelSnapshot(localId: 14, name: "Harbor", descriptionText: "", ownerId: ownerId)
        let capUrl = "https://sim1042.agni.lindenlab.com:12043/cap/env-sync"
        var session = EepEditorSessionState(environment: .fallback)

        EepGridApplyCoordinator.syncSessionState(
            &session,
            isConnected: true,
            regionName: "Caldera",
            parcel: parcel,
            rlvaEnabled: true,
            rlvaCanSetEnvironment: false,
            supportsInventoryAssetUpload: true,
            supportsBaseEepGridApply: false,
            sessionCapabilities: ["ExtEnvironment": capUrl],
            endpointSecurityPolicy: .publicOnly,
            selfId: ownerId,
            groups: [],
            estateOwnerId: estateOwnerId,
            isEstateManager: false,
            isGodlike: false
        )

        XCTAssertTrue(session.isConnected)
        XCTAssertEqual(session.regionName, "Caldera")
        XCTAssertEqual(session.parcelLocalId, 14)
        XCTAssertEqual(session.parcelName, "Harbor")
        XCTAssertTrue(session.rlvaEnabled)
        XCTAssertFalse(session.rlvaCanSetEnvironment)
        XCTAssertTrue(session.supportsInventoryAssetUpload)
        XCTAssertTrue(session.supportsParcelGridApply)
        XCTAssertFalse(session.supportsRegionGridApply)

        // Base capability fallback enables both parcel and region for estate managers even without direct HTTP cap.
        EepGridApplyCoordinator.syncSessionState(
            &session,
            isConnected: true,
            regionName: "Caldera",
            parcel: parcel,
            rlvaEnabled: false,
            rlvaCanSetEnvironment: true,
            supportsInventoryAssetUpload: false,
            supportsBaseEepGridApply: true,
            sessionCapabilities: [:],
            endpointSecurityPolicy: .publicOnly,
            selfId: UUID(),
            groups: [],
            estateOwnerId: estateOwnerId,
            isEstateManager: true,
            isGodlike: false
        )
        XCTAssertTrue(session.supportsParcelGridApply)
        XCTAssertTrue(session.supportsRegionGridApply)

        // Disconnected session disables grid apply even when capabilities and godlike flag are set.
        EepGridApplyCoordinator.syncSessionState(
            &session,
            isConnected: false,
            regionName: nil,
            parcel: parcel,
            rlvaEnabled: false,
            rlvaCanSetEnvironment: true,
            supportsInventoryAssetUpload: false,
            supportsBaseEepGridApply: true,
            sessionCapabilities: ["ExtEnvironment": capUrl],
            endpointSecurityPolicy: .publicOnly,
            selfId: ownerId,
            groups: [],
            estateOwnerId: estateOwnerId,
            isEstateManager: true,
            isGodlike: true
        )
        XCTAssertFalse(session.isConnected)
        XCTAssertFalse(session.supportsParcelGridApply)
        XCTAssertFalse(session.supportsRegionGridApply)
    }

    func testEepGridApplyCoordinatorDirectGatewayApplyAndIsWorkingGuard() async {
        let ownerId = UUID()
        let groupId = UUID()
        let estateOwnerId = UUID()
        let parcel = ParcelSnapshot(localId: 21, name: "Pier", descriptionText: "", ownerId: ownerId)
        let groups = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landOptions.rawValue)]
        let capUrl = "https://sim1042.agni.lindenlab.com:12043/cap/env-direct"

        let lifecycle = SessionLifecycleStore()
        lifecycle.applyCapabilities(["ExtEnvironment": capUrl])
        let rendering = RenderingSettingsStore()
        rendering.bindSession(gridKey: "sl", name: "Owner")

        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(regionName: "Caldera", parcelLocalId: 21, parcelName: "Pier"),
            isConnected: true,
            supportsParcelGridApply: true
        )
        let preview = session.updateDraftAndPreview { $0.sunElevation = 24 }
        rendering.applyEepLocalPreview(preview)
        XCTAssertNotNil(rendering.eepLocalPreview)

        let updatedSnapshot = EepEnvironmentSnapshot(
            sky: session.draft.buildSky(),
            water: session.draft.buildWater(),
            dayLengthSeconds: session.draft.dayLengthSeconds,
            regionName: "Caldera",
            parcelLocalId: 21,
            parcelName: "Pier"
        )
        let stubGateway = StubExtEnvironmentGateway(outcome: .applied(updatedSnapshot))

        // While already working, applyToGrid exits early without invoking the gateway.
        session.isWorking = true
        await EepGridApplyCoordinator.applyToGrid(
            scope: .parcel,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "FallbackRegion",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isEstateManager: false,
            isGodlike: false,
            onCapabilityGoneResync: {},
            gateway: stubGateway
        )
        XCTAssertTrue(stubGateway.calls.isEmpty)

        // When idle, applyToGrid assembles ParcelAdminAuthorityContext, invokes gateway, and clears preview.
        session.isWorking = false
        await EepGridApplyCoordinator.applyToGrid(
            scope: .parcel,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "FallbackRegion",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: groups,
            estateOwnerId: estateOwnerId,
            isEstateManager: true,
            isGodlike: false,
            onCapabilityGoneResync: {},
            gateway: stubGateway
        )

        XCTAssertEqual(stubGateway.calls.count, 1)
        let call = stubGateway.calls[0]
        XCTAssertEqual(call.scope, .parcel)
        XCTAssertEqual(call.parcelLocalId, 21)
        XCTAssertEqual(call.parcelName, "Pier")
        XCTAssertEqual(call.regionName, "Caldera")
        XCTAssertEqual(
            call.authority,
            ParcelAdminAuthorityContext(
                parcel: parcel.adminParcel,
                selfId: ownerId,
                groups: groups,
                estateOwnerId: estateOwnerId,
                isGodlike: false
            )
        )
        XCTAssertTrue(call.isEstateManager)
        XCTAssertTrue(call.hasSession)
        XCTAssertNil(rendering.eepLocalPreview)
        XCTAssertFalse(session.isWorking)
        XCTAssertFalse(session.hasLocalOverride)
        XCTAssertEqual(session.statusMessage, "Applied EEP to parcel")
        XCTAssertEqual(session.draft.sunElevation, 24, accuracy: 1e-4)
    }

    func testEepGridApplyCoordinatorFallsBackToBaseCapabilitiesEepGridApply() async {
        let ownerId = UUID()
        let parcel = ParcelSnapshot(localId: 31, name: "Terrace", descriptionText: "", ownerId: ownerId)
        let lifecycle = SessionLifecycleStore()
        let rendering = RenderingSettingsStore()
        rendering.bindSession(gridKey: "sl", name: "Owner")
        rendering.applyBaseCapabilities(.allLive)

        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(regionName: "Solstice", parcelLocalId: 31, parcelName: "Terrace"),
            isConnected: true,
            supportsParcelGridApply: true
        )
        let preview = session.updateDraftAndPreview { $0.sunAzimuth = 140 }
        rendering.applyEepLocalPreview(preview)

        var fallbackScope: EepGridApplyScope?
        var fallbackParcelId: Int?
        let expectedUpdated = EepEnvironmentSnapshot(
            sky: session.draft.buildSky(),
            water: session.draft.buildWater(),
            dayLengthSeconds: session.draft.dayLengthSeconds,
            regionName: "Solstice",
            parcelLocalId: 31,
            parcelName: "Terrace"
        )
        rendering.onApplyEepToGrid = { scope, parcelLocalId, _ in
            fallbackScope = scope
            fallbackParcelId = parcelLocalId
            return .success(expectedUpdated)
        }
        let unusedGateway = StubExtEnvironmentGateway(outcome: .failed("Should not be called"))

        await EepGridApplyCoordinator.applyToGrid(
            scope: .parcel,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "Solstice",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: [],
            estateOwnerId: nil,
            isEstateManager: false,
            isGodlike: false,
            onCapabilityGoneResync: {},
            gateway: unusedGateway
        )

        XCTAssertTrue(unusedGateway.calls.isEmpty)
        XCTAssertEqual(fallbackScope, .parcel)
        XCTAssertEqual(fallbackParcelId, 31)
        XCTAssertNil(rendering.eepLocalPreview)
        XCTAssertFalse(session.isWorking)
        XCTAssertFalse(session.hasLocalOverride)
        XCTAssertEqual(session.statusMessage, "Applied EEP to parcel")

        // Fallback failure maps error message and keeps draft edits intact.
        _ = session.updateDraftAndPreview { $0.sunAzimuth = 200 }
        rendering.onApplyEepToGrid = { _, _, _ in
            .failure(EepGridWriteError.missingParcel)
        }
        await EepGridApplyCoordinator.applyToGrid(
            scope: .parcel,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "Solstice",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: [],
            estateOwnerId: nil,
            isEstateManager: false,
            isGodlike: false,
            onCapabilityGoneResync: {},
            gateway: unusedGateway
        )

        XCTAssertFalse(session.isWorking)
        XCTAssertTrue(session.hasLocalOverride)
        XCTAssertEqual(session.errorMessage, EepGridWriteError.missingParcel.localizedDescription)
    }

    func testEepGridApplyCoordinatorCapabilityGoneResyncsAndReportsHttpStatus() async {
        let ownerId = UUID()
        let parcel = ParcelSnapshot(localId: 8, name: "Overlook", descriptionText: "", ownerId: ownerId)
        let capUrl = "https://sim1042.agni.lindenlab.com:12043/cap/env-gone"
        let lifecycle = SessionLifecycleStore()
        lifecycle.applyCapabilities(["ExtEnvironment": capUrl])
        let rendering = RenderingSettingsStore()

        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(regionName: "Caldera", parcelLocalId: 8, parcelName: "Overlook"),
            isConnected: true,
            supportsParcelGridApply: true
        )
        _ = session.updateDraftAndPreview { $0.gamma = 1.4 }

        let liveGoneGateway = LiveExtEnvironmentGateway(
            capabilitiesProvider: { lifecycle.sessionCapabilities },
            endpointPolicyProvider: { lifecycle.endpointSecurityPolicy },
            onCapabilityGone: { goneUrl in
                lifecycle.forgetGoneCapability(
                    ExtEnvironmentLlsdCodec.capabilityKey,
                    matching: goneUrl
                )
            },
            dataLoader: { _ in (Data(), 410) }
        )
        var resyncCount = 0

        await EepGridApplyCoordinator.applyToGrid(
            scope: .parcel,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "Caldera",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: [],
            estateOwnerId: nil,
            isEstateManager: false,
            isGodlike: false,
            onCapabilityGoneResync: {
                resyncCount += 1
                EepGridApplyCoordinator.syncSessionState(
                    &session,
                    isConnected: true,
                    regionName: "Caldera",
                    parcel: parcel,
                    rlvaEnabled: false,
                    rlvaCanSetEnvironment: true,
                    supportsInventoryAssetUpload: false,
                    supportsBaseEepGridApply: false,
                    sessionCapabilities: lifecycle.sessionCapabilities,
                    endpointSecurityPolicy: lifecycle.endpointSecurityPolicy,
                    selfId: ownerId,
                    groups: [],
                    estateOwnerId: nil,
                    isEstateManager: false,
                    isGodlike: false
                )
            },
            gateway: liveGoneGateway
        )

        XCTAssertEqual(resyncCount, 1)
        XCTAssertNil(lifecycle.sessionCapabilities["ExtEnvironment"])
        XCTAssertFalse(session.supportsParcelGridApply)
        XCTAssertFalse(session.isWorking)
        XCTAssertTrue(session.hasLocalOverride)
        XCTAssertEqual(
            session.errorMessage,
            "ExtEnvironment capability is unavailable on this region (HTTP 410). Local preview and saved presets remain active."
        )
    }

    func testEepGridApplyCoordinatorMapsNotAuthorizedUnavailableAndFailedOutcomes() async {
        let ownerId = UUID()
        let parcel = ParcelSnapshot(localId: 44, name: "Atrium", descriptionText: "", ownerId: ownerId)
        let lifecycle = SessionLifecycleStore()
        lifecycle.applyCapabilities([
            "ExtEnvironment": "https://sim1042.agni.lindenlab.com:12043/cap/env-outcomes",
        ])
        let rendering = RenderingSettingsStore()

        var session = EepEditorSessionState(
            environment: EepEnvironmentSnapshot(regionName: "Caldera", parcelLocalId: 44, parcelName: "Atrium"),
            isConnected: true
        )

        // .notAuthorized (parcel)
        let notAuthorizedGateway = StubExtEnvironmentGateway(outcome: .notAuthorized)
        await EepGridApplyCoordinator.applyToGrid(
            scope: .parcel,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "Caldera",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: [],
            estateOwnerId: nil,
            isEstateManager: false,
            isGodlike: false,
            onCapabilityGoneResync: {},
            gateway: notAuthorizedGateway
        )
        XCTAssertFalse(session.isWorking)
        XCTAssertEqual(session.errorMessage, "Parcel EEP update denied")

        // .notAuthorized (region)
        await EepGridApplyCoordinator.applyToGrid(
            scope: .region,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "Caldera",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: [],
            estateOwnerId: nil,
            isEstateManager: false,
            isGodlike: false,
            onCapabilityGoneResync: {},
            gateway: notAuthorizedGateway
        )
        XCTAssertEqual(session.errorMessage, "Region EEP update requires estate manager")

        // .unavailable
        let unavailableGateway = StubExtEnvironmentGateway(
            outcome: .unavailable("ExtEnvironment capability is unavailable on this region.")
        )
        await EepGridApplyCoordinator.applyToGrid(
            scope: .parcel,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "Caldera",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: [],
            estateOwnerId: nil,
            isEstateManager: false,
            isGodlike: false,
            onCapabilityGoneResync: {},
            gateway: unavailableGateway
        )
        XCTAssertEqual(session.errorMessage, "ExtEnvironment capability is unavailable on this region.")

        // .failed
        let failedGateway = StubExtEnvironmentGateway(
            outcome: .failed("Simulator rejected the ExtEnvironment update.")
        )
        await EepGridApplyCoordinator.applyToGrid(
            scope: .parcel,
            draft: session.draft,
            readSession: { session },
            updateSession: { mutate in mutate(&session) },
            hasSession: true,
            fallbackRegionName: "Caldera",
            parcel: parcel,
            lifecycleStore: lifecycle,
            renderingSettingsStore: rendering,
            selfId: ownerId,
            groups: [],
            estateOwnerId: nil,
            isEstateManager: false,
            isGodlike: false,
            onCapabilityGoneResync: {},
            gateway: failedGateway
        )
        XCTAssertEqual(session.errorMessage, "Simulator rejected the ExtEnvironment update.")
    }

    // MARK: - Parcel Access Lists AsyncLoadState

    private enum StubParcelAccessError: Error {
        case timedOut
    }

    func testRefreshParcelAccessListsTransitionsThroughLoadingLoadedEmptyErrorAndCancellation() async {
        let store = TeleportStore()
        let ownerId = UUID()
        let parcel = ParcelSnapshot(localId: 42, name: "Sandbox", descriptionText: "", ownerId: ownerId)
        store.bindSession(gridKey: "sl", name: "Owner")
        store.applyParcelInfo(parcel)

        XCTAssertEqual(store.parcelAccessListsLoadState, .idle)

        let allowedEntry = ParcelAccessEntry(id: UUID(), name: "Alice", flags: 0)
        let bannedEntry = ParcelAccessEntry(id: UUID(), name: "Mallory", flags: 1)

        // 1. Loading -> Loaded
        var observedLoading = false
        store.onRequestParcelAccessLists = { [weak store] _ in
            if store?.parcelAccessListsLoadState.kind == .loading {
                observedLoading = true
            }
            return .success(ParcelAccessListsPayload(allowed: [allowedEntry], banned: [bannedEntry]))
        }
        await store.refreshParcelAccessLists()
        XCTAssertTrue(observedLoading)
        XCTAssertEqual(
            store.parcelAccessListsLoadState,
            .loaded(ParcelAccessListsPayload(allowed: [allowedEntry], banned: [bannedEntry]))
        )
        XCTAssertEqual(store.parcelAccessList, [allowedEntry])
        XCTAssertEqual(store.parcelBanList, [bannedEntry])

        // 2. Empty when both lists are empty
        store.onRequestParcelAccessLists = { _ in
            .success(ParcelAccessListsPayload(allowed: [], banned: []))
        }
        await store.refreshParcelAccessLists()
        XCTAssertEqual(store.parcelAccessListsLoadState, .empty(message: nil))

        // 3. Error on non-cancellation failure
        store.onRequestParcelAccessLists = { _ in
            .failure(StubParcelAccessError.timedOut)
        }
        await store.refreshParcelAccessLists()
        XCTAssertEqual(store.parcelAccessListsLoadState.kind, .error)
        XCTAssertTrue(store.parcelAccessListsLoadState.isRetryable)

        // 4. Cancellation restores prior non-loading state without error
        store.applyParcelAccessLists(allowed: [allowedEntry], banned: [])
        XCTAssertEqual(store.parcelAccessListsLoadState.kind, .loaded)
        store.onRequestParcelAccessLists = { _ in
            .failure(CancellationError())
        }
        await store.refreshParcelAccessLists()
        XCTAssertEqual(store.parcelAccessListsLoadState.kind, .loaded)
    }
}

private final class StubExtEnvironmentGateway: ExtEnvironmentGateway {
    struct RecordedCall: Equatable {
        let scope: EepGridApplyScope
        let parcelLocalId: Int?
        let parcelName: String?
        let regionName: String?
        let authority: ParcelAdminAuthorityContext
        let isEstateManager: Bool
        let hasSession: Bool
    }

    var outcome: ExtEnvironmentApplyOutcome
    private(set) var calls: [RecordedCall] = []

    init(outcome: ExtEnvironmentApplyOutcome) {
        self.outcome = outcome
    }

    func applyEnvironment(
        draft: EepDraftState,
        scope: EepGridApplyScope,
        parcelLocalId: Int?,
        parcelName: String?,
        regionName: String?,
        authority: ParcelAdminAuthorityContext,
        isEstateManager: Bool,
        hasSession: Bool
    ) async -> ExtEnvironmentApplyOutcome {
        calls.append(
            RecordedCall(
                scope: scope,
                parcelLocalId: parcelLocalId,
                parcelName: parcelName,
                regionName: regionName,
                authority: authority,
                isEstateManager: isEstateManager,
                hasSession: hasSession
            )
        )
        return outcome
    }
}
