// ExtEnvironmentAndParcelAdminTests.swift — Pure-Swift unit tests for
// `ExtEnvironmentLlsdCodec`, `LiveExtEnvironmentGateway`, `CapsGonePolicy`
// 404/410 fallback, `EepEditorSessionState` grid-apply authority gating,
// and `TeleportStore` async parcel mutation routing (no `linkpoint_base`).

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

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
                try? await Task.sleep(nanoseconds: 20_000_000)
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
}
