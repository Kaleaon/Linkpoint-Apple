import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests verifying Wave 1–3 policy wiring and honest capability gating
/// across the `@MainActor @Observable` domain stores.
@MainActor
final class WaveStoreWiringTests: XCTestCase {
    // MARK: - Wave 1: CommerceInventoryStore

    func testCommerceInventoryStoreCapabilityGatesDefaultFalse() {
        let store = CommerceInventoryStore()
        XCTAssertFalse(store.supportsGiveInventoryItem)
        XCTAssertFalse(store.supportsBatchFetchInventoryDescendents)
        XCTAssertFalse(store.supportsBodyShapeSave)
    }

    func testCommerceInventoryStoreShapePreflightHonestCapabilityGate() {
        let store = CommerceInventoryStore()

        let inPlace = store.evaluateShapeInPlacePreflight(
            rlvaBlocked: false,
            hasWornShape: true,
            canModify: true
        )
        if case .error(let reason) = inPlace {
            XCTAssertFalse(reason.isEmpty)
        } else {
            XCTFail("Expected honest capability error when supportsBodyShapeSave is false")
        }

        let saveAs = store.evaluateShapeSaveAsPreflight(
            rlvaBlocked: false,
            hasBodyPartsFolder: true
        )
        if case .error(let reason) = saveAs {
            XCTAssertFalse(reason.isEmpty)
        } else {
            XCTFail("Expected honest capability error when supportsBodyShapeSave is false")
        }
    }

    func testCommerceInventoryStoreBatchFetchAndOutfitHelpers() {
        let store = CommerceInventoryStore()
        let folderA = UUID()
        let folderB = UUID()

        let chunks = store.batchFolderChunks(for: [folderA, folderB])
        XCTAssertEqual(chunks.count, 1)
        XCTAssertEqual(chunks[0].count, 2)

        let wearPlan = store.planWearOutfitFolder(folderId: folderA)
        XCTAssertEqual(wearPlan, .outfitOnly(folderA.uuidString))

        let bomChip = store.bomChipKind(forSlotCode: nil)
        XCTAssertEqual(bomChip, .statusOnly)
    }

    // MARK: - Wave 2: SocialChatStore & VoiceStore

    func testSocialChatStoreCapabilityGatesAndNotificationLifecycle() {
        let store = SocialChatStore()
        XCTAssertFalse(store.supportsLiveNotificationProtocols)
        XCTAssertFalse(store.supportsDirectoryParcelTeleport)

        store.applyMuteCapabilities(LinkpointBaseCapabilities(directoryParcelTeleport: true))
        XCTAssertTrue(store.supportsDirectoryParcelTeleport)

        store.applyMuteCapabilities(.none)
        XCTAssertFalse(store.supportsDirectoryParcelTeleport)

        let record = NotificationRecord(
            id: "wave2-test-1",
            category: .links,
            kind: .webLink,
            title: "External Link",
            subtitle: "example.com",
            body: "Check https://example.com",
            timestampMs: 1_700_000_000_000,
            status: .unread,
            requiresCaution: true,
            url: "https://example.com",
            host: "example.com",
            sessionBound: true
        )
        store.recordNotification(record)
        XCTAssertEqual(store.unreadNotificationCount, 1)
        XCTAssertEqual(store.notificationBadgeLabel, "1")
        XCTAssertEqual(store.filteredNotifications(tab: .links).count, 1)

        store.markNotificationRead(id: "wave2-test-1")
        XCTAssertEqual(store.unreadNotificationCount, 0)
        XCTAssertNil(store.notificationBadgeLabel)

        store.clearReadNotifications()
        XCTAssertTrue(store.notifications.isEmpty)
    }

    func testSocialChatStoreInlineLinkParsingAndWebCaution() {
        let store = SocialChatStore()
        let spans = store.parseInlineChatLinks(
            in: "Visit https://example.com or secondlife://Ahern/128/128/25"
        )
        XCTAssertEqual(spans.count, 2)

        if let webSpan = spans.first(where: { $0.kind == .web }) {
            let route = store.tapRouteForInlineLink(webSpan)
            if case .webCaution(_, let host) = route {
                XCTAssertEqual(host, "example.com")
            } else {
                XCTFail("Expected webCaution route for https link")
            }
            let caution = store.openWebLinkCaution(
                span: webSpan,
                senderName: "Alice",
                body: "Visit https://example.com"
            )
            XCTAssertNotNil(caution)
            XCTAssertEqual(store.unreadNotificationCount, 1)
        } else {
            XCTFail("Expected web span")
        }
    }

    func testVoiceStoreIncomingCallSignalingGate() {
        let store = VoiceStore()
        XCTAssertFalse(store.supportsIncomingVoiceCallSignaling)

        let call = IncomingVoiceCall482(
            callId: "call-1",
            sessionId: UUID(),
            callerId: UUID(),
            callerName: "Bob",
            channelUri: "sip:test@example.com",
            receivedAtMonotonic: 100.0
        )
        _ = store.receiveIncomingVoiceCall(call)
        XCTAssertEqual(store.ringingIncomingCall?.callId, "call-1")

        let acceptEvents = store.acceptIncomingVoiceCall(callId: "call-1")
        XCTAssertTrue(
            acceptEvents.isEmpty,
            "Accept must not fake live call join when supportsIncomingVoiceCallSignaling is false"
        )

        _ = store.rejectIncomingVoiceCall(callId: "call-1")
        XCTAssertNil(store.ringingIncomingCall)
    }

    // MARK: - Wave 3: RenderingSettingsStore, CameraDirectorStore & SessionLifecycleStore

    func testRenderingSettingsStoreWave3WiringAndXrGate() {
        let store = RenderingSettingsStore()
        XCTAssertFalse(store.supportsLiveXrRuntime)

        let snapshot = store.recordFrameBudget(
            seconds: 1.0 / 60.0,
            targetFps: 60.0,
            batterySaverEnabled: false
        )
        XCTAssertNotNil(store.adaptiveBudgetSnapshot)
        XCTAssertEqual(store.adaptiveBudgetSnapshot, snapshot)

        let effects = store.tapRenderStatsChip()
        XCTAssertFalse(effects.isEmpty)

        let swap = store.planWaterMaterialSwap(
            wantUnderwater: true,
            applied: false,
            hasRenderableInstance: true
        )
        XCTAssertTrue(swap.setMaterialInstance)
        XCTAssertTrue(swap.appliedAfter)

        let xrState = store.probeXrRuntime()
        XCTAssertEqual(xrState, .noRuntime)
        XCTAssertFalse(store.beginXrSessionIfSupported())
    }

    func testCameraDirectorStoreWave3WiringAndPoserGate() {
        let store = CameraDirectorStore()
        XCTAssertFalse(store.supportsLiveAvatarPoser)

        var look = CinematicLookState()
        look.exposure = 0.5
        look.depthOfFieldEnabled = true
        store.updateCinematicLook(look)
        XCTAssertEqual(store.cinematicLookState.exposure, 0.5)
        XCTAssertTrue(store.resolvedCinematicLook.depthOfFieldEnabled)

        let keys = [
            AnimRotKey(time: 0.0, rotation: CameraQuat(x: 0, y: 0, z: 0, w: 1)),
            AnimRotKey(time: 1.0, rotation: CameraQuat(x: 0, y: 0, z: 0, w: 1)),
        ]
        XCTAssertNotNil(store.sampleAnimationRotation(keys: keys, at: 0.5))
    }

    func testSessionLifecycleStoreWave3SecurityMfaAndHandover() {
        let store = SessionLifecycleStore()
        XCTAssertFalse(store.isEndpointAddressAllowed([127, 0, 0, 1]))
        XCTAssertTrue(store.isEndpointAddressAllowed([8, 8, 8, 8]))
        XCTAssertTrue(store.isExplicitLocalLoginUrl("http://127.0.0.1:9000/"))

        XCTAssertEqual(store.sanitizeMfaCode(" 123 456 "), "123456")
        let redacted = store.redactDiagnosticPair(key: "password", renderedValue: "secret123")
        XCTAssertFalse(redacted.contains("secret123"))

        let action1 = store.applyNetworkPathSnapshot(
            NetworkHandoverRecoveryPolicy.PathSnapshot(interfaceID: "wifi0", online: true)
        )
        XCTAssertEqual(action1, .online)
        let action2 = store.applyNetworkPathSnapshot(
            NetworkHandoverRecoveryPolicy.PathSnapshot(interfaceID: "cell0", online: true)
        )
        XCTAssertEqual(action2, .handover)
    }
}
