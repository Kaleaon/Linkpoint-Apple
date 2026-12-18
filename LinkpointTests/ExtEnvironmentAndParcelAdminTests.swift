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

    // MARK: - ParcelSnapshot Extended Mapping

    func testParcelSnapshotMapsLandingAutoReturnAndPassFields() {
        let ownerId = UUID()
        let location = ParcelDraftVec(x: 128.5, y: 64.25, z: 32.0)
        let lookAt = ParcelDraftVec(x: 0.0, y: 1.0, z: 0.0)

        let strings: [String: String] = [
            "name": "Venue Lobby",
            "desc": "Welcome hall",
            "musicUrl": "https://stream.example.org/lobby",
        ]
        let ints: [String: Int] = [
            "flags": (1 << 0) | (1 << 12),
            "landingTypeCode": ParcelLandingType.landingPoint.rawValue,
            "otherCleanTime": 15,
            "passPrice": 50,
            "revision": 9,
        ]
        let doubles: [String: Double] = [
            "passHours": 2.5,
        ]
        let uuids: [String: UUID] = [
            "ownerId": ownerId,
        ]
        let vecs: [String: ParcelDraftVec] = [
            "userLocation": location,
            "userLookAt": lookAt,
        ]

        let snapshot = ParcelSnapshot.fromRawFields(
            localId: 77,
            stringForKeys: { keys in keys.compactMap { strings[$0] }.first },
            intForKeys: { keys in keys.compactMap { ints[$0] }.first },
            doubleForKeys: { keys in keys.compactMap { doubles[$0] }.first },
            boolForKeys: { _ in false },
            uuidForKeys: { keys in keys.compactMap { uuids[$0] }.first },
            vecForKeys: { keys in keys.compactMap { vecs[$0] }.first }
        )

        XCTAssertEqual(snapshot.localId, 77)
        XCTAssertEqual(snapshot.name, "Venue Lobby")
        XCTAssertEqual(snapshot.landingTypeCode, ParcelLandingType.landingPoint.rawValue)
        XCTAssertEqual(snapshot.userLocation, location)
        XCTAssertEqual(snapshot.userLookAt, lookAt)
        XCTAssertEqual(snapshot.otherCleanTime, 15)
        XCTAssertEqual(snapshot.passPrice, 50)
        XCTAssertEqual(snapshot.passHours, 2.5, accuracy: 1e-6)

        // Draft policy initialized from the mapped snapshot reflects live values rather than zeros.
        let draftSnapshot = ParcelDraftSnapshot(
            localId: snapshot.localId,
            name: snapshot.name,
            description: snapshot.descriptionText,
            musicUrl: snapshot.musicUrl ?? "",
            mediaUrl: snapshot.mediaUrl ?? "",
            parcelFlags: Int64(snapshot.flags ?? 0),
            landingTypeCode: snapshot.landingTypeCode,
            userLocation: snapshot.userLocation,
            userLookAt: snapshot.userLookAt,
            otherCleanTime: snapshot.otherCleanTime,
            passPrice: snapshot.passPrice,
            passHours: snapshot.passHours
        )
        let policy = ParcelEditDraftPolicy(parcel: draftSnapshot)
        XCTAssertEqual(policy.landingTypeCode, ParcelLandingType.landingPoint.rawValue)
        XCTAssertEqual(policy.landingLocation, location)
        XCTAssertEqual(policy.landingLookAt, lookAt)
        XCTAssertEqual(policy.autoReturnText, "15")
        XCTAssertEqual(policy.passPriceText, "50")
        XCTAssertEqual(policy.passHoursText, "2.5")
        XCTAssertFalse(policy.hasDirtyFields)
    }

    // MARK: - ParcelPropertyUpdateDraft Permission Gating for Extended Options

    func testTeleportStoreGatesLandingAutoReturnAndPassesByGroupPower() async {
        let store = TeleportStore()
        let officerId = UUID()
        let groupId = UUID()
        let baselineLocation = ParcelDraftVec(x: 10, y: 20, z: 30)
        let parcel = ParcelSnapshot(
            localId: 55,
            name: "Club Deck",
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true,
            flags: 0,
            landingTypeCode: ParcelLandingType.anywhere.rawValue,
            userLocation: baselineLocation,
            otherCleanTime: 0,
            passPrice: 0,
            passHours: 1
        )
        store.bindSession(gridKey: "sl", name: "Officer")
        store.applyParcelCapabilities(.allLive)
        store.applyParcelInfo(parcel)
        store.parcelSaveWaitPollIntervalNs = 10_000_000
        store.parcelSaveWaitTimeoutSeconds = 0.25

        var capturedRequests: [ParcelPropertiesUpdateRequest] = []
        store.saveParcelPropertiesHandler = { request, authority in
            guard authority.canPerform(request.requiredAction) else { return .notAuthorized }
            capturedRequests.append(request)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 15_000_000)
                store.applyParcelInfo(
                    ParcelSnapshot(
                        localId: 55,
                        name: request.name,
                        ownerId: groupId,
                        groupId: groupId,
                        isGroupOwned: true,
                        flags: request.flags,
                        landingTypeCode: request.landingTypeCode ?? parcel.landingTypeCode,
                        userLocation: request.userLocation ?? parcel.userLocation,
                        otherCleanTime: request.otherCleanTime ?? parcel.otherCleanTime,
                        passPrice: request.passPrice ?? parcel.passPrice,
                        passHours: request.passHours ?? parcel.passHours
                    )
                )
            }
            return .sent
        }

        // Officer with only landSetLandingPoint can update landing point, but NOT auto-return or passes.
        let landingOnlyGroup = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landSetLandingPoint.rawValue)]
        let newLocation = ParcelDraftVec(x: 120, y: 130, z: 25)
        let landingDraft = ParcelPropertyUpdateDraft(
            name: parcel.name,
            descriptionText: parcel.descriptionText,
            musicUrl: "",
            mediaUrl: "",
            flags: 0,
            landingTypeCode: ParcelLandingType.landingPoint.rawValue,
            userLocation: newLocation
        )
        let landingOutcome = await store.updateParcelProperties(
            draft: landingDraft,
            selfId: officerId,
            groups: landingOnlyGroup
        )
        XCTAssertEqual(landingOutcome, .confirmed)
        XCTAssertEqual(capturedRequests.last?.requiredAction, .setLandingPoint)
        XCTAssertEqual(capturedRequests.last?.landingTypeCode, ParcelLandingType.landingPoint.rawValue)
        XCTAssertEqual(capturedRequests.last?.userLocation, newLocation)

        let autoReturnDraft = ParcelPropertyUpdateDraft(
            name: parcel.name,
            descriptionText: parcel.descriptionText,
            musicUrl: "",
            mediaUrl: "",
            flags: 0,
            otherCleanTime: 15
        )
        let deniedAutoReturn = await store.updateParcelProperties(
            draft: autoReturnDraft,
            selfId: officerId,
            groups: landingOnlyGroup
        )
        XCTAssertEqual(deniedAutoReturn, .notAuthorized)

        // Officer with landOptions can update auto-return.
        let optionsGroup = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landOptions.rawValue)]
        let allowedAutoReturn = await store.updateParcelProperties(
            draft: autoReturnDraft,
            selfId: officerId,
            groups: optionsGroup
        )
        XCTAssertEqual(allowedAutoReturn, .confirmed)
        XCTAssertEqual(capturedRequests.last?.requiredAction, .changeOptions)
        XCTAssertEqual(capturedRequests.last?.otherCleanTime, 15)

        // Officer with landOptions cannot change pass price/hours; officer with landManagePasses can.
        let passDraft = ParcelPropertyUpdateDraft(
            name: parcel.name,
            descriptionText: parcel.descriptionText,
            musicUrl: "",
            mediaUrl: "",
            flags: 1 << 12,
            passPrice: 100,
            passHours: 4
        )
        let deniedPass = await store.updateParcelProperties(
            draft: passDraft,
            selfId: officerId,
            groups: optionsGroup
        )
        XCTAssertEqual(deniedPass, .notAuthorized)

        let passesGroup = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landManagePasses.rawValue)]
        let allowedPass = await store.updateParcelProperties(
            draft: passDraft,
            selfId: officerId,
            groups: passesGroup
        )
        XCTAssertEqual(allowedPass, .confirmed)
        XCTAssertEqual(capturedRequests.last?.requiredAction, .managePasses)
        XCTAssertEqual(capturedRequests.last?.passPrice, 100)
        XCTAssertEqual(capturedRequests.last?.passHours, 4)
    }

    // MARK: - Resident Picker Model

    func testParcelResidentPickerModelCoversNearbyFriendsPeopleAndDeduplication() {
        let nearbyId = UUID()
        let friendId = UUID()
        let personId = UUID()
        let existingId = UUID()

        let nearby = [
            NearbyResidentRow(id: nearbyId, name: "Aria Linden", distanceMetres: 12.4, isFriend: false),
            NearbyResidentRow(id: nearbyId, name: "Aria Linden", distanceMetres: 12.4, isFriend: false),
            NearbyResidentRow(id: existingId, name: "Banned Visitor", distanceMetres: 5.0, isFriend: false),
        ]
        let friends = [
            FriendRow(id: friendId, name: "Bram Builder", online: true),
            FriendRow(id: existingId, name: "Banned Visitor", online: false),
        ]
        let people = [
            GridSearchPersonResult(id: personId.uuidString, displayName: "Cora Host", username: "cora.host", isOnline: true),
            GridSearchPersonResult(id: "not-a-uuid", displayName: "Invalid Entry"),
        ]

        let nearbyCandidates = ParcelResidentPickerModel.candidates(
            source: .nearby,
            query: "",
            friends: friends,
            nearbyResidents: nearby,
            peopleResults: people,
            existingEntryIds: [existingId]
        )
        XCTAssertEqual(nearbyCandidates.count, 2)
        XCTAssertEqual(nearbyCandidates[0].id, nearbyId)
        XCTAssertEqual(nearbyCandidates[0].subtitle, "12 m away")
        XCTAssertFalse(nearbyCandidates[0].alreadyInList)
        XCTAssertTrue(nearbyCandidates[1].alreadyInList)

        let filteredFriends = ParcelResidentPickerModel.candidates(
            source: .friends,
            query: "bram",
            friends: friends,
            nearbyResidents: nearby,
            peopleResults: people,
            existingEntryIds: [existingId]
        )
        XCTAssertEqual(filteredFriends.count, 1)
        XCTAssertEqual(filteredFriends[0].id, friendId)
        XCTAssertEqual(filteredFriends[0].subtitle, "Online")

        let peopleCandidates = ParcelResidentPickerModel.candidates(
            source: .people,
            query: "cora",
            friends: friends,
            nearbyResidents: nearby,
            peopleResults: people,
            existingEntryIds: []
        )
        XCTAssertEqual(peopleCandidates.count, 1)
        XCTAssertEqual(peopleCandidates[0].id, personId)
        XCTAssertEqual(peopleCandidates[0].subtitle, "cora.host")
    }

    // MARK: - Radar Moderation Dispatch & Unsupported Fallback

    func testRadarModerationDispatchGatingConfirmationAndUnsupportedFallback() {
        let store = TeleportStore()
        let ownerId = UUID()
        let visitorId = UUID()
        let grieferId = UUID()
        let groupId = UUID()
        let parcel = ParcelSnapshot(
            localId: 88,
            name: "Main Stage",
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true
        )
        store.bindSession(gridKey: "sl", name: "Officer")
        store.applyParcelInfo(parcel)

        // ConfirmDestructiveUndoPolicy prompts for Eject, Ban, Return, and skips Freeze.
        XCTAssertNil(ConfirmDestructiveUndoPolicy.radarModerationSpec(
            for: .freeze, residentName: "Griefer", parcelName: "Main Stage"
        ))
        let ejectSpec = ConfirmDestructiveUndoPolicy.radarModerationSpec(
            for: .eject, residentName: "Griefer", parcelName: "Main Stage"
        )
        XCTAssertEqual(ejectSpec?.confirmAccessibilityId, "radar_moderation_eject_confirm")
        let banSpec = ConfirmDestructiveUndoPolicy.radarModerationSpec(
            for: .ban, residentName: "Griefer", parcelName: "Main Stage"
        )
        XCTAssertEqual(banSpec?.confirmAccessibilityId, "radar_moderation_ban_confirm")
        let returnSpec = ConfirmDestructiveUndoPolicy.radarModerationSpec(
            for: .returnObjects, residentName: "Griefer", parcelName: "Main Stage"
        )
        XCTAssertEqual(returnSpec?.confirmAccessibilityId, "radar_moderation_return_confirm")

        // Unauthorized visitor is rejected before gateway invocation.
        XCTAssertEqual(
            store.freezeParcelResident(targetId: grieferId, freeze: true, selfId: visitorId, groups: []),
            .notAuthorized
        )
        XCTAssertEqual(
            store.ejectParcelResident(targetId: grieferId, ban: false, selfId: visitorId, groups: []),
            .notAuthorized
        )

        // Authorized group officer with landAdmin gets honest .unsupported when handlers are absent.
        let landAdminGroup = [ParcelAdminGroup(id: groupId, powers: ParcelGroupPowers.landAdmin.rawValue)]
        let pendingGateway = PendingBaseParcelAdminGateway()
        store.freezeUserHandler = { request, authority in
            pendingGateway.freezeUser(request, authority: authority, hasSession: true)
        }
        store.ejectUserHandler = { request, authority in
            pendingGateway.ejectUser(request, authority: authority, hasSession: true)
        }
        if case .unsupported(let message) = store.freezeParcelResident(
            targetId: grieferId, freeze: true, selfId: ownerId, groups: landAdminGroup
        ) {
            XCTAssertTrue(message.contains("linkpoint-base"))
        } else {
            XCTFail("Expected .unsupported for freezeUser on pending base")
        }
        if case .unsupported(let message) = store.ejectParcelResident(
            targetId: grieferId, ban: false, selfId: ownerId, groups: landAdminGroup
        ) {
            XCTAssertTrue(message.contains("linkpoint-base"))
        } else {
            XCTFail("Expected .unsupported for ejectUser on pending base")
        }

        // Live handlers dispatch freeze and eject cleanly.
        var frozenRequest: ParcelUserModerationRequest?
        var ejectedRequest: ParcelUserModerationRequest?
        store.freezeUserHandler = { request, authority in
            guard authority.canPerform(.landAdmin) else { return .notAuthorized }
            frozenRequest = request
            return .sent
        }
        store.ejectUserHandler = { request, authority in
            guard authority.canPerform(.landAdmin) else { return .notAuthorized }
            ejectedRequest = request
            return .sent
        }
        XCTAssertEqual(
            store.freezeParcelResident(targetId: grieferId, freeze: true, selfId: ownerId, groups: landAdminGroup),
            .sent
        )
        XCTAssertEqual(frozenRequest, ParcelUserModerationRequest(parcelLocalId: 88, targetId: grieferId, flag: true))

        XCTAssertEqual(
            store.ejectParcelResident(targetId: grieferId, ban: false, selfId: ownerId, groups: landAdminGroup),
            .sent
        )
        XCTAssertEqual(ejectedRequest, ParcelUserModerationRequest(parcelLocalId: 88, targetId: grieferId, flag: false))

        // Capability probe detects extended options and freeze/eject selectors cleanly.
        let probed = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { selector in
                selector == "freezeUserLocalId:targetId:freeze:"
                    || selector == "ejectUserTargetId:ban:"
                    || selector == "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:landingType:userLocationX:userLocationY:userLocationZ:userLookAtX:userLookAtY:userLookAtZ:otherCleanTime:passPrice:passHours:"
            },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertTrue(probed.updateParcelProperties)
        XCTAssertTrue(probed.updateParcelExtendedOptions)
        XCTAssertTrue(probed.freezeUser)
        XCTAssertTrue(probed.ejectUser)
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
