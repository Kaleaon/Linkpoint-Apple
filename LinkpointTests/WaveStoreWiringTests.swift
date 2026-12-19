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
        // Live .anim poser publishing is enabled (PoserAnimEncoder +
        // upload client + SessionBridge.startAnimation).
        XCTAssertTrue(store.supportsLiveAvatarPoser)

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

    // MARK: - Live LoadURL, IM_GOTO_URL & ScriptQuestion Bridge

    func testSocialChatStoreSupportsLiveNotificationProtocolsTracksCapabilities() {
        let store = SocialChatStore()
        XCTAssertFalse(store.supportsLiveNotificationProtocols)

        store.applyMuteCapabilities(LinkpointBaseCapabilities(liveLoadUrl: true, liveScriptQuestion: false))
        XCTAssertFalse(store.supportsLiveNotificationProtocols)

        store.applyMuteCapabilities(LinkpointBaseCapabilities(liveLoadUrl: true, liveScriptQuestion: true))
        XCTAssertTrue(store.supportsLiveNotificationProtocols)

        store.applyMuteCapabilities(.none)
        XCTAssertFalse(store.supportsLiveNotificationProtocols)
    }

    func testSocialChatStoreLoadUrlAndGotoUrlRoutingValidation() {
        let store = SocialChatStore()
        var forwardedWebLinkIds: [String] = []
        store.onLiveWebLinkNotification = { record in
            forwardedWebLinkIds.append(record.id)
        }
        let objectId = UUID().uuidString

        // Valid https LoadURL forwards to the unified LoadURL caution modal with parsed host.
        let validRecord = store.recordWebLink(
            objectName: "Event Sign",
            objectId: objectId,
            message: "View the event schedule",
            url: "https://secondlife.com/events"
        )
        XCTAssertEqual(validRecord.host, "secondlife.com")
        XCTAssertEqual(forwardedWebLinkIds.last, validRecord.id)

        // IM_GOTO_URL with NUL-terminated binaryBucket extracts URL and prompt.
        let bucketBytes = Array("https://example.org/vendor\0".utf8)
        let gotoRecord = store.recordGotoUrlInstantMessage(
            objectName: "Vendor Terminal",
            objectId: objectId,
            message: "Open catalog",
            binaryBucket: bucketBytes
        )
        XCTAssertEqual(gotoRecord.host, "example.org")
        XCTAssertEqual(gotoRecord.url, "https://example.org/vendor")
        XCTAssertEqual(gotoRecord.body, "Open catalog")
        XCTAssertEqual(forwardedWebLinkIds.last, gotoRecord.id)

        // Unsafe schemes (javascript:, file:) record with nil host so LoadUrlCautionModalView blocks Open Link.
        let jsRecord = store.recordWebLink(
            objectName: "Untrusted Prim",
            objectId: objectId,
            message: "Click here",
            url: "javascript:alert(1)"
        )
        XCTAssertNil(jsRecord.host)
        XCTAssertEqual(forwardedWebLinkIds.last, jsRecord.id)
        if case .rejected = store.validateNotificationUrl(jsRecord.url) {
            // Expected rejection
        } else {
            XCTFail("Expected javascript: URL to be rejected by validateLoadURL")
        }

        let fileRecord = store.recordWebLink(
            objectName: "Untrusted Prim",
            objectId: objectId,
            message: "Local file",
            url: "file:///etc/passwd"
        )
        XCTAssertNil(fileRecord.host)
        if case .rejected = store.validateNotificationUrl(fileRecord.url) {
            // Expected rejection
        } else {
            XCTFail("Expected file: URL to be rejected by validateLoadURL")
        }
    }

    func testSocialChatStoreScriptQuestionSceneInactiveHoldingAndDndBypass() {
        let store = SocialChatStore()
        let taskId = UUID().uuidString
        let itemId = UUID().uuidString

        // Standard animation + controls permission (0x0010 | 0x0004 = 0x0014).
        store.recordScriptPermission(
            taskId: taskId,
            itemId: itemId,
            objectName: "Dance Ball",
            objectOwner: "DJ Alex",
            questions: 0x0014
        )
        XCTAssertEqual(store.pendingScriptPermissions.count, 1)
        // Held while scene is inactive (never auto-granted).
        XCTAssertNil(store.activeStandardPermissionPrompt(sceneActive: false))
        // Presented when scene is active and DND is off.
        XCTAssertEqual(store.activeStandardPermissionPrompt(sceneActive: true)?.objectName, "Dance Ball")

        // DND suppresses standard non-caution prompt modal.
        store.setNotificationDoNotDisturb(true)
        XCTAssertNil(store.activeStandardPermissionPrompt(sceneActive: true))

        // Debit permission (0x0002) bypasses DND when scene is active, but still holds when inactive.
        store.recordScriptPermission(
            taskId: UUID().uuidString,
            itemId: UUID().uuidString,
            objectName: "Tip Jar",
            objectOwner: "Merchant",
            questions: NotificationCenterPolicy.permDebit
        )
        XCTAssertNil(store.activeCautionPermissionPrompt(sceneActive: false))
        XCTAssertEqual(store.activeCautionPermissionPrompt(sceneActive: true)?.objectName, "Tip Jar")
    }

    func testSocialChatStoreScriptAnswerYesBitmaskAuditAndSendFailureHandling() {
        let store = SocialChatStore()
        let taskId = UUID().uuidString
        let itemId = UUID().uuidString
        let animAndControls = 0x0014

        store.recordScriptPermission(
            taskId: taskId,
            itemId: itemId,
            objectName: "Vehicle HUD",
            objectOwner: "Builder",
            questions: animAndControls
        )
        guard let prompt = store.pendingScriptPermissions.first else {
            return XCTFail("Expected pending script permission prompt")
        }

        // 1. Unwired bridge (older linkpoint_base build) must fail honestly without silent local grant.
        let unwiredOutcome = store.answerScriptPermission(prompt, grant: true, sceneActive: true)
        if case .failed = unwiredOutcome {
            XCTAssertNotNil(store.scriptPermissionErrorMessage)
            XCTAssertEqual(store.pendingScriptPermissions.count, 1)
            XCTAssertTrue(store.notifications.first?.isActive == true)
        } else {
            XCTFail("Expected failure when onAnswerScriptPermission is not wired")
        }

        // 2. Simulator send failure retains prompt, leaves notification active, and surfaces error.
        store.onAnswerScriptPermission = { _, _, _ in
            .failed("Simulator transport failed")
        }
        let failedOutcome = store.answerScriptPermission(prompt, grant: true, sceneActive: true)
        XCTAssertEqual(failedOutcome, .failed("Simulator transport failed"))
        XCTAssertEqual(store.scriptPermissionErrorMessage, "Simulator transport failed")
        XCTAssertEqual(store.pendingScriptPermissions.count, 1)
        XCTAssertTrue(store.notifications.first?.isActive == true)

        // 3. Inactive scene refuses to send and holds prompt.
        let inactiveOutcome = store.answerScriptPermission(prompt, grant: true, sceneActive: false)
        if case .failed = inactiveOutcome {
            XCTAssertEqual(store.pendingScriptPermissions.count, 1)
        } else {
            XCTFail("Expected inactive scene to hold ScriptAnswerYes reply")
        }

        // 4. Successful grant sends Low 132 (0xFFFF0084) with requested bitmask, resolves record, and logs audit.
        var capturedBits: Int?
        var capturedWireId: UInt32?
        store.onAnswerScriptPermission = { _, bits, wireId in
            capturedBits = bits
            capturedWireId = wireId
            return .sent(wireId: wireId, answerBits: bits)
        }
        let grantOutcome = store.answerScriptPermission(prompt, grant: true, sceneActive: true)
        XCTAssertEqual(grantOutcome, .sent(wireId: ScriptWireIdPolicy.scriptAnswerYes.wireId, answerBits: animAndControls))
        XCTAssertEqual(capturedWireId, 0xFFFF_0084)
        XCTAssertEqual(capturedBits, animAndControls)
        XCTAssertNil(store.scriptPermissionErrorMessage)
        XCTAssertTrue(store.pendingScriptPermissions.isEmpty)
        XCTAssertEqual(store.notifications.first?.status, .resolved)
        XCTAssertEqual(store.notifications.first?.resolutionSummary, "Granted")
        XCTAssertEqual(store.scriptPermissionAuditLog.count, 1)

        // 5. Denying/dismissing a debit prompt sends 0 bits and writes [Script Security Audit] entry.
        store.recordScriptPermission(
            taskId: UUID().uuidString,
            itemId: UUID().uuidString,
            objectName: "Suspicious Vendor",
            objectOwner: "Unknown",
            questions: NotificationCenterPolicy.permDebit
        )
        guard let debitPrompt = store.firstCautionPermissionPrompt else {
            return XCTFail("Expected debit caution prompt")
        }
        let denyOutcome = store.answerScriptPermission(debitPrompt, grant: false, sceneActive: true)
        XCTAssertEqual(denyOutcome, .sent(wireId: 0xFFFF_0084, answerBits: 0))
        XCTAssertEqual(capturedBits, 0)
        XCTAssertTrue(store.scriptPermissionAuditLog.last?.hasPrefix("[Script Security Audit]") == true)
    }
}
