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

final class ExperienceCapabilityTests: XCTestCase {
    private let sampleExperienceId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let secondExperienceId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
    private let sampleOwnerId = UUID(uuidString: "99999999-8888-7777-6666-555555555555")!
    private let sampleGroupId = UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!

    // MARK: - LLSD XML Codec

    func testEncodeAndParseExperiencesLlsdPayloads() {
        let mutationData = ExperienceLlsdCodec.encodeAgentExperienceMutation(
            experienceId: sampleExperienceId,
            action: .allow
        )
        let parsedMutation = LlsdXmlCodec.parseTopLevelMap(mutationData)
        XCTAssertEqual(parsedMutation?["experience_id"], sampleExperienceId.uuidString.lowercased())
        XCTAssertEqual(parsedMutation?["action"], "allow")

        let regionUpdate = ExperienceLlsdCodec.encodeRegionExperiencesUpdate(
            parcelLocalId: 42,
            allowed: [sampleExperienceId, sampleExperienceId],
            blocked: [secondExperienceId]
        )
        let parsedRegion = ExperienceLlsdCodec.parseRegionExperiences(regionUpdate)
        XCTAssertEqual(parsedRegion.parcelAllowed, [sampleExperienceId])
        XCTAssertEqual(parsedRegion.parcelBlocked, [secondExperienceId])

        let getExperiencesXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>experience_keys</key>
            <array>
                <map>
                    <key>public_id</key><uuid>\(sampleExperienceId.uuidString.lowercased())</uuid>
                    <key>name</key><string>Portal Realm</string>
                    <key>description</key><string>Interactive teleport game</string>
                    <key>agent_id</key><uuid>\(sampleOwnerId.uuidString.lowercased())</uuid>
                    <key>group_id</key><uuid>\(sampleGroupId.uuidString.lowercased())</uuid>
                    <key>properties</key><integer>4</integer>
                    <key>maturity</key><string>M</string>
                    <key>slurl</key><string>secondlife://Ahern/128/128/30</string>
                </map>
            </array>
        </map></llsd>
        """
        let profiles = ExperienceLlsdCodec.parseExperiencesResponse(Data(getExperiencesXml.utf8))
        XCTAssertEqual(profiles.count, 1)
        let profile = profiles[0]
        XCTAssertEqual(profile.id, sampleExperienceId)
        XCTAssertEqual(profile.name, "Portal Realm")
        XCTAssertEqual(profile.description, "Interactive teleport game")
        XCTAssertEqual(profile.ownerId, sampleOwnerId)
        XCTAssertEqual(profile.groupId, sampleGroupId)
        XCTAssertTrue(profile.isGridWide)
        XCTAssertEqual(profile.maturity, .moderate)
        XCTAssertEqual(profile.slurl, "secondlife://Ahern/128/128/30")
    }

    func testParseAgentAndRegionExperiencesDeduplicatesAndDropsNilUuid() {
        let nilUuid = LlsdXmlCodec.nilUuid.uuidString.lowercased()
        let agentXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>experiences</key>
            <array>
                <uuid>\(sampleExperienceId.uuidString.lowercased())</uuid>
                <uuid>\(sampleExperienceId.uuidString.lowercased())</uuid>
                <uuid>\(nilUuid)</uuid>
            </array>
            <key>blocked</key>
            <array>
                <uuid>\(secondExperienceId.uuidString.lowercased())</uuid>
            </array>
        </map></llsd>
        """
        let snapshot = ExperienceLlsdCodec.parseAgentExperiences(Data(agentXml.utf8))
        XCTAssertEqual(snapshot.allowed, [sampleExperienceId])
        XCTAssertEqual(snapshot.blocked, [secondExperienceId])
        XCTAssertEqual(snapshot.permissionState(for: sampleExperienceId), .allowed)
        XCTAssertEqual(snapshot.permissionState(for: secondExperienceId), .blocked)

        let regionXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>allowed</key><array><uuid>\(sampleExperienceId.uuidString.lowercased())</uuid></array>
            <key>blocked</key><array><uuid>\(secondExperienceId.uuidString.lowercased())</uuid></array>
            <key>key_experiences</key><array><uuid>\(sampleExperienceId.uuidString.lowercased())</uuid></array>
            <key>estate_allowed</key><array><uuid>\(secondExperienceId.uuidString.lowercased())</uuid></array>
        </map></llsd>
        """
        let regionSnapshot = ExperienceLlsdCodec.parseRegionExperiences(Data(regionXml.utf8))
        XCTAssertEqual(regionSnapshot.parcelAllowed, [sampleExperienceId])
        XCTAssertEqual(regionSnapshot.parcelBlocked, [secondExperienceId])
        XCTAssertEqual(regionSnapshot.estateKey, [sampleExperienceId])
        XCTAssertEqual(regionSnapshot.estateAllowed, [secondExperienceId])
    }

    // MARK: - Capability URL Security Policy

    func testCapabilityUrlValidationFiltersUntrustedAndCleartextUrls() {
        let caps: [String: String] = [
            ExperienceCapabilityKey.agentExperiences: "https://sim1.agni.lindenlab.com:12043/cap/agent-exp",
            ExperienceCapabilityKey.getExperiences: "http://sim1.agni.lindenlab.com:12043/cap/insecure",
            ExperienceCapabilityKey.regionExperiences: "http://127.0.0.1:9000/cap/region-exp",
            ExperienceCapabilityKey.findExperienceByName: "https://169.254.169.254/latest/meta-data",
        ]

        let publicFiltered = ExperienceLlsdCodec.filteredExperienceCapabilities(
            from: caps,
            policy: .publicOnly
        )
        XCTAssertEqual(
            publicFiltered[ExperienceCapabilityKey.agentExperiences],
            "https://sim1.agni.lindenlab.com:12043/cap/agent-exp"
        )
        XCTAssertNil(publicFiltered[ExperienceCapabilityKey.getExperiences])
        XCTAssertNil(publicFiltered[ExperienceCapabilityKey.regionExperiences])
        XCTAssertNil(publicFiltered[ExperienceCapabilityKey.findExperienceByName])

        let localFiltered = ExperienceLlsdCodec.filteredExperienceCapabilities(
            from: caps,
            policy: .allowLocal
        )
        XCTAssertEqual(
            localFiltered[ExperienceCapabilityKey.regionExperiences],
            "http://127.0.0.1:9000/cap/region-exp"
        )
    }

    // s1830: an opted-in cleartext custom grid's
    // Experience cap survives validation (the opt-in
    // was not threaded into requireHttpsOrLoopback);
    // a strict grid still rejects the same URL.
    func testOptedInCleartextExperienceCapValidates() {
        let caps = [
            ExperienceCapabilityKey.getExperiences:
                "http://sim.example.com:9000/cap/get-exp",
        ]
        let opted = EndpointSecurityPolicy.policyForGrid(
            key: "custom", localKey: "local", isCustom: true,
            loginUrl: "https://sim.example.com/",
            allowCleartextCaps: true, allowInsecureTls: false
        )
        XCTAssertEqual(
            ExperienceLlsdCodec.validatedCapabilityURL(
                for: ExperienceCapabilityKey.getExperiences,
                from: caps, policy: opted
            ),
            "http://sim.example.com:9000/cap/get-exp"
        )
        XCTAssertNil(
            ExperienceLlsdCodec.validatedCapabilityURL(
                for: ExperienceCapabilityKey.getExperiences,
                from: caps, policy: .publicOnly
            )
        )
    }

    // MARK: - Cache Lookup Deduplication & LRU Eviction

    func testExperienceCacheStoreDeduplicatesConcurrentLookupsAndEvictsLru() async {
        final class Counter: @unchecked Sendable {
            var count = 0
        }
        let counter = Counter()
        let expId = sampleExperienceId
        let responseXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>experience_keys</key>
            <array>
                <map>
                    <key>public_id</key><uuid>\(expId.uuidString.lowercased())</uuid>
                    <key>name</key><string>Deduplicated Quest</string>
                </map>
            </array>
        </map></llsd>
        """
        let caps = [
            ExperienceCapabilityKey.getExperiences: "https://sim1.agni.lindenlab.com:12043/cap/get-exp",
        ]
        let gateway = LiveExperienceCapabilityGateway(
            capabilitiesProvider: { caps },
            endpointPolicyProvider: { .publicOnly },
            dataLoader: { _ in
                counter.count += 1
                try await Task.sleep(nanoseconds: 30_000_000)
                return (Data(responseXml.utf8), 200)
            }
        )

        let store = await MainActor.run { () -> ExperienceCacheStore in
            let s = ExperienceCacheStore(maxEntries: 2, gateway: gateway)
            s.applyCapabilities(caps, policy: .publicOnly, hasSession: true)
            return s
        }

        async let first: ExperienceProfile? = await MainActor.run { store }.fetchProfile(id: expId)
        async let second: ExperienceProfile? = await MainActor.run { store }.fetchProfile(id: expId)
        let (p1, p2) = await (first, second)

        XCTAssertEqual(counter.count, 1)
        XCTAssertEqual(p1?.name, "Deduplicated Quest")
        XCTAssertEqual(p2?.name, "Deduplicated Quest")

        await MainActor.run {
            let thirdId = UUID()
            store.store([
                ExperienceProfile(id: secondExperienceId, name: "Second"),
                ExperienceProfile(id: thirdId, name: "Third"),
            ])
            XCTAssertNil(store.profile(for: expId))
            XCTAssertEqual(store.profile(for: secondExperienceId)?.name, "Second")
            XCTAssertEqual(store.profile(for: thirdId)?.name, "Third")
        }
    }

    // MARK: - HTTP 404/410 Capability Expiry Without Disconnecting Session

    func testHttp404And410ForgetExpiredCapabilityWithoutDisconnecting() async {
        let capUrl = "https://sim1.agni.lindenlab.com:12043/cap/agent-exp"
        let suiteName = "ExperienceCapabilityTests.Gone.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        let lifecycle = await MainActor.run { () -> SessionLifecycleStore in
            let defaults = UserDefaults(suiteName: suiteName) ?? .standard
            let s = SessionLifecycleStore(defaults: defaults)
            s.applyCapabilities([
                ExperienceCapabilityKey.agentExperiences: capUrl,
                ExperienceCapabilityKey.getExperiences: "https://sim1.agni.lindenlab.com:12043/cap/get-exp",
            ])
            return s
        }

        let gateway = LiveExperienceCapabilityGateway(
            capabilitiesProvider: { lifecycle.sessionCapabilities },
            endpointPolicyProvider: { lifecycle.endpointSecurityPolicy },
            onCapabilityGone: { key, goneUrl in
                lifecycle.forgetGoneCapability(key, matching: goneUrl)
            },
            dataLoader: { _ in (Data(), 410) }
        )

        let outcome = await gateway.fetchAgentExperiences(hasSession: true)
        if case .capabilityGone(let err) = outcome {
            XCTAssertEqual(err.status, 410)
        } else {
            XCTFail("Expected .capabilityGone(410), got \(outcome)")
        }

        await MainActor.run {
            XCTAssertNil(lifecycle.sessionCapabilities[ExperienceCapabilityKey.agentExperiences])
            XCTAssertNotNil(lifecycle.sessionCapabilities[ExperienceCapabilityKey.getExperiences])
        }
    }

    // MARK: - Parcel Mutation Gating

    func testParcelExperienceMutationRequiresParcelAdminAuthority() async {
        let caps = [
            ExperienceCapabilityKey.regionExperiences: "https://sim1.agni.lindenlab.com:12043/cap/region-exp",
        ]
        final class RequestFlag: @unchecked Sendable {
            var sent = false
        }
        let flag = RequestFlag()
        let gateway = LiveExperienceCapabilityGateway(
            capabilitiesProvider: { caps },
            endpointPolicyProvider: { .publicOnly },
            dataLoader: { _ in
                flag.sent = true
                return (Data(), 200)
            }
        )

        let parcel = ParcelAdminParcel(localId: 7, ownerId: sampleOwnerId, groupId: nil, isGroupOwned: false)
        let unauthorized = ParcelAdminAuthorityContext(
            parcel: parcel,
            selfId: UUID(),
            groups: [],
            estateOwnerId: nil,
            isGodlike: false
        )
        let deniedOutcome = await gateway.updateParcelExperiences(
            parcelLocalId: 7,
            allowed: [sampleExperienceId],
            blocked: [],
            authority: unauthorized,
            hasSession: true
        )
        XCTAssertEqual(deniedOutcome, .notAuthorized)
        XCTAssertFalse(flag.sent)

        let authorized = ParcelAdminAuthorityContext(
            parcel: parcel,
            selfId: sampleOwnerId,
            groups: [],
            estateOwnerId: nil,
            isGodlike: false
        )
        let allowedOutcome = await gateway.updateParcelExperiences(
            parcelLocalId: 7,
            allowed: [sampleExperienceId],
            blocked: [],
            authority: authorized,
            hasSession: true
        )
        XCTAssertTrue(flag.sent)
        if case .live(let snapshot) = allowedOutcome {
            XCTAssertEqual(snapshot.parcelAllowed, [sampleExperienceId])
        } else {
            XCTFail("Expected .live outcome for parcel owner, got \(allowedOutcome)")
        }
    }

    // MARK: - ViewerUri Experience Parsing & Routing

    func testViewerUriParsesAndRoutesExperienceProfileLinks() {
        let url = "secondlife:///app/experience/\(sampleExperienceId.uuidString.lowercased())/profile"
        let parsed = SlurlParser.parseViewerUri(url)
        XCTAssertEqual(parsed, .experience(id: sampleExperienceId, action: .profile))

        let bareUrl = "sl:///app/experience/\(sampleExperienceId.uuidString.lowercased())"
        XCTAssertEqual(
            SlurlParser.parseViewerUri(bareUrl),
            .experience(id: sampleExperienceId, action: .profile)
        )

        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/experience/not-a-uuid/profile"))
        XCTAssertNil(SlurlParser.parseViewerUri("secondlife:///app/experience/\(sampleExperienceId.uuidString)/unknown"))

        let route = ViewerUriRouter.resolveRoute(
            for: .experience(id: sampleExperienceId, action: .profile)
        )
        XCTAssertEqual(route, .experienceProfile(id: sampleExperienceId, action: .profile))
    }

    // MARK: - ScriptPermissionPrompt Experience Flag

    func testScriptPermissionPromptCarriesExperienceIdAndDetectsExperienceBit() {
        let prompt = ScriptPermissionPrompt(
            taskId: "task-1",
            itemId: "item-1",
            objectName: "Portal Gate",
            objectOwner: "Builder Resident",
            questions: 0x2000,
            receivedAtMs: 1_700_000_000_000,
            experienceId: sampleExperienceId
        )
        XCTAssertTrue(prompt.isExperienceRequest)
        XCTAssertEqual(prompt.experienceId, sampleExperienceId)
        XCTAssertEqual(prompt.permissionLabels, ["Experience"])
    }
}

// Session 1884 (Android 53ca28ba): BoM sentinel
// experience logo masks like null; invisible stays.
final class Session1884ExperienceLogoTests: XCTestCase {
    private let expId = UUID(
        uuidString: "33333333-4444-5555-6666-777777778888")!
    private let bomUpper = UUID(
        uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317")!
    private let invisible = UUID(
        uuidString: "38b86f85-2575-52a9-a531-23108d8da837")!

    func testBomLogoMaskedAtInitAndEncode() {
        let profile = ExperienceProfile(
            id: expId, name: "Logo Experience",
            logoId: bomUpper)
        XCTAssertNil(profile.logoId)
        let xml = String(
            decoding: ExperienceLlsdCodec
                .encodeUpdateExperience(profile: profile),
            as: UTF8.self)
        XCTAssertFalse(xml.contains("<key>logo</key>"))
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .experienceLogoId(bomUpper))
        XCTAssertNil(
            CapabilityAssetSentinelPolicy
                .experienceLogoId(nil))
    }

    func testInvisibleLogoKeptAtInitParseAndEncode() {
        let profile = ExperienceProfile(
            id: expId, name: "Logo Experience",
            logoId: invisible)
        XCTAssertEqual(profile.logoId, invisible)
        let xml = String(
            decoding: ExperienceLlsdCodec
                .encodeUpdateExperience(profile: profile),
            as: UTF8.self)
        XCTAssertTrue(xml.contains(
            "<key>logo</key><uuid>"
                + invisible.uuidString.lowercased()
                + "</uuid>"))
        let response = """
            <?xml version="1.0" encoding="UTF-8"?>
            <llsd><map><key>experience_keys</key><array><map>
            <key>public_id</key><uuid>\(expId.uuidString.lowercased())</uuid>
            <key>name</key><string>Logo Experience</string>
            <key>logo</key><uuid>\(bomUpper.uuidString.lowercased())</uuid>
            </map></array></map></llsd>
            """
        let parsed = ExperienceLlsdCodec
            .parseExperiencesResponse(Data(response.utf8))
        XCTAssertEqual(parsed.count, 1)
        XCTAssertNil(parsed.first?.logoId)
    }
}

// MARK: - Mirror cycle 1135: experience-permission error copy

final class MirrorCycle1135ExperiencePermissionErrorTests: XCTestCase {
    func testFailureAlwaysPresentsGenericKey() {
        // Android d040b0e0: raw exception text, blank text, and
        // the disconnected message all degrade to the localized
        // core_error_generic fallback; nothing raw is presented.
        for raw in [
            "AgentExperiences request failed: NSURLErrorDomain -1009",
            "experience permission denied by server (HTTP 403)",
            "Not connected",
            "",
            "   ",
        ] {
            XCTAssertEqual(
                ExperiencePermissionErrorPolicy.messageKey(
                    rawMessage: raw
                ),
                "core_error_generic"
            )
        }
        XCTAssertEqual(
            ExperiencePermissionErrorPolicy.messageKey(
                rawMessage: nil
            ),
            UserFacingErrorClassifier.genericKey
        )
        XCTAssertEqual(
            ExperiencePermissionErrorPolicy.failureMessageKey,
            "core_error_generic"
        )
    }
}

// MARK: - Session 2052: store-wide raw-error rule

final class Session2052ExperienceFailureErrorTests: XCTestCase {
    func testFetchRefreshSearchFailuresPresentGenericKey() {
        // Every raw gateway arm (profile fetch, agent/admin/
        // creator refresh, name search) routes through the
        // same policy as the permission update: raw server
        // or exception text is never presented.
        for raw in [
            "GetExperiences request failed: HTTP 500",
            "AgentExperiences capability error: <llsd>raw</llsd>",
            "FindExperienceByName timed out (NSURLError -1001)",
            "Not connected",
            "",
        ] {
            XCTAssertEqual(
                ExperienceFailureErrorPolicy.messageKey(
                    rawMessage: raw
                ),
                "core_error_generic"
            )
        }
    }

    func testFailurePolicyAliasMatchesPermissionPolicy() {
        XCTAssertEqual(
            ExperienceFailureErrorPolicy.failureMessageKey,
            ExperiencePermissionErrorPolicy.failureMessageKey
        )
        XCTAssertEqual(
            ExperienceFailureErrorPolicy.messageKey(
                rawMessage: nil
            ),
            UserFacingErrorClassifier.genericKey
        )
    }
}
