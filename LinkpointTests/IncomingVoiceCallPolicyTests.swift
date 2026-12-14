import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class IncomingVoiceCallPolicyTests: XCTestCase {
    private func call(
        id: String = "c1",
        caller: String = "Ada Resident",
        session: String = "",
        uri: String = "https://voice.example/channel",
        creds: String = "secret",
        group: Bool = false,
        at: Double = 1_000
    ) -> IncomingVoiceCall482 {
        IncomingVoiceCall482(
            callId: id,
            sessionId: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            callerName: caller,
            sessionName: session,
            channelUri: uri,
            channelCredentials: creds,
            isGroupCall: group,
            receivedAtMonotonic: at
        )
    }

    func testLabelPrecedenceIsSingleAndConsistent() {
        XCTAssertEqual(call(caller: "Ada", session: "Group").label, "Ada")
        XCTAssertEqual(call(caller: "Ada", session: "Group", group: true).label, "Group")
        XCTAssertEqual(call(caller: "—", session: "Session").label, "Session")
        XCTAssertEqual(call(caller: "", session: "").label, "Voice Call")
    }

    func testRingTimeout45SecondsFiresOnce() {
        var life = IncomingVoiceCallLifecycle482()
        _ = life.onInvite(call(at: 100))
        XCTAssertEqual(life.ringingDeadlineMonotonic, 145)
        XCTAssertTrue(life.tick(nowMonotonic: 144.9).isEmpty)
        XCTAssertEqual(life.tick(nowMonotonic: 145).count, 1)
        XCTAssertTrue(life.tick(nowMonotonic: 200).isEmpty)
        XCTAssertNil(life.ringing)
    }

    func testSupersededInviteIsReported() {
        var life = IncomingVoiceCallLifecycle482()
        _ = life.onInvite(call(id: "old"))
        let events = life.onInvite(call(id: "new"))
        XCTAssertEqual(events.count, 2)
        if case .superseded(let old) = events[0] {
            XCTAssertEqual(old.callId, "old")
        } else {
            XCTFail("expected superseded first")
        }
        XCTAssertEqual(life.ringing?.callId, "new")
    }

    func testAcceptInlineCredentialsJoinsAndClearsRinging() {
        var life = IncomingVoiceCallLifecycle482()
        _ = life.onInvite(call())
        let events = life.accept(callId: "c1")
        XCTAssertEqual(events.count, 1)
        if case .accepted(_, let uri, let creds, let label) = events[0] {
            XCTAssertEqual(uri, "https://voice.example/channel")
            XCTAssertEqual(creds, "secret")
            XCTAssertEqual(label, "Ada Resident")
        } else {
            XCTFail("expected accepted")
        }
        XCTAssertNil(life.ringing)
    }

    func testAcceptWrongCallIdIsNoOp() {
        var life = IncomingVoiceCallLifecycle482()
        _ = life.onInvite(call())
        XCTAssertTrue(life.accept(callId: "other").isEmpty)
        XCTAssertTrue(life.reject(callId: "other").isEmpty)
        XCTAssertNotNil(life.ringing)
    }

    func testFailedCredentialResolutionKeepsRinging() {
        var life = IncomingVoiceCallLifecycle482()
        _ = life.onInvite(call(uri: "", creds: "", at: 50))
        XCTAssertTrue(life.acceptNeedsCredentialResolution)
        XCTAssertTrue(life.accept().isEmpty)
        let failed = life.completeAcceptResolution(callId: "c1", resolved: nil)
        XCTAssertEqual(failed.count, 1)
        XCTAssertNotNil(life.ringing)
        XCTAssertEqual(life.ringingDeadlineMonotonic, 95)
        let blank = life.completeAcceptResolution(callId: "c1", resolved: ("  ", "x"))
        XCTAssertEqual(blank.count, 1)
        XCTAssertNotNil(life.ringing)
        let ok = life.completeAcceptResolution(
            callId: "c1", resolved: ("https://voice.example/c", "tok")
        )
        XCTAssertEqual(ok.count, 1)
        XCTAssertNil(life.ringing)
    }

    func testRejectAndClearSemantics() {
        var life = IncomingVoiceCallLifecycle482()
        _ = life.onInvite(call())
        let rejected = life.reject()
        XCTAssertEqual(rejected.count, 1)
        if case .rejected = rejected[0] {} else { XCTFail("expected rejected") }
        _ = life.onInvite(call(id: "c2"))
        life.onJoinSucceeded(label: nil, isSpatial: true)
        XCTAssertEqual(life.activeCallLabel, "Spatial Voice")
        let cleared = life.clear()
        XCTAssertEqual(cleared.count, 1)
        if case .cleared = cleared[0] {} else { XCTFail("expected cleared, no reject event") }
        XCTAssertNil(life.activeCallLabel)
    }

    func testActiveLabelOnlyOnJoinSuccessWithDefaults() {
        var life = IncomingVoiceCallLifecycle482()
        XCTAssertNil(life.activeCallLabel)
        life.onJoinSucceeded(label: "  ", isSpatial: false)
        XCTAssertEqual(life.activeCallLabel, "Voice Call")
        life.onJoinSucceeded(label: "Ada Resident", isSpatial: false)
        XCTAssertEqual(life.activeCallLabel, "Ada Resident")
        life.onCallEnded()
        XCTAssertNil(life.activeCallLabel)
    }

    func testRingingSurfacePlan() {
        let plan = RingingCallSurfacePlan482(call: call())
        XCTAssertEqual(plan.categoryIdentifier, "LINKPOINT_VOICE_INCOMING_CALL")
        XCTAssertEqual(plan.actions, [.accept, .reject, .openVoiceUI])
        XCTAssertEqual(plan.interruptionLevel, "timeSensitive")
        XCTAssertTrue(plan.dismissOnTerminalEvent)
    }

    func testPersistencePlanMicPermissionGuard() {
        let mic = ActiveVoiceCallPersistencePlan482(
            label: "Ada", connecting: false, microphoneMuted: true,
            listenOnlyRequested: false, microphonePermissionGranted: true
        )
        XCTAssertEqual(mic.captureMode, .microphone)
        XCTAssertEqual(mic.audioSessionCategory, "playAndRecord")
        XCTAssertEqual(mic.actions, [.muteToggle, .hangUp, .openVoiceUI])
        XCTAssertEqual(mic.statusText, "Muted")

        let denied = ActiveVoiceCallPersistencePlan482(
            label: "Ada", connecting: false, microphoneMuted: false,
            listenOnlyRequested: false, microphonePermissionGranted: false
        )
        XCTAssertEqual(denied.captureMode, .listenOnly)
        XCTAssertEqual(denied.audioSessionCategory, "playback")
        XCTAssertEqual(denied.actions, [.hangUp, .openVoiceUI])
        XCTAssertEqual(denied.statusText, "Listen only")
        XCTAssertTrue(denied.requiresAudioBackgroundMode)

        let connecting = ActiveVoiceCallPersistencePlan482(
            label: "Spatial Voice", connecting: true, microphoneMuted: false,
            listenOnlyRequested: true, microphonePermissionGranted: true
        )
        XCTAssertEqual(connecting.captureMode, .listenOnly)
        XCTAssertEqual(connecting.audioSessionCategory, "playback")
        XCTAssertEqual(connecting.audioSessionMode, "voiceChat")
        XCTAssertEqual(connecting.statusText, "Connecting")
    }

    func testGroupInviteAcceptAndActiveCallLifecycle() {
        var life = IncomingVoiceCallLifecycle482()
        let groupInvite = call(
            id: "g1",
            caller: "Ada Resident",
            session: "Builders Group",
            uri: "https://voice.example/group-1",
            creds: "tok-1",
            group: true,
            at: 200
        )
        let ringEvents = life.onInvite(groupInvite)
        XCTAssertEqual(ringEvents, [.ringing(groupInvite)])
        XCTAssertEqual(RingingCallSurfacePlan482(call: groupInvite).title, "Builders Group")

        let acceptEvents = life.accept(callId: "g1")
        XCTAssertEqual(
            acceptEvents,
            [.accepted(groupInvite, channelUri: "https://voice.example/group-1", credentials: "tok-1", label: "Builders Group")]
        )
        XCTAssertNil(life.ringing)
        XCTAssertNil(life.activeCallLabel)

        life.onJoinSucceeded(label: "Builders Group", isSpatial: false)
        XCTAssertEqual(life.activeCallLabel, "Builders Group")

        let persistence = ActiveVoiceCallPersistencePlan482(
            label: "Builders Group",
            connecting: false,
            microphoneMuted: false,
            listenOnlyRequested: false,
            microphonePermissionGranted: true
        )
        XCTAssertEqual(persistence.audioSessionCategory, "playAndRecord")
        XCTAssertEqual(persistence.audioSessionMode, "voiceChat")
        XCTAssertTrue(persistence.requiresAudioBackgroundMode)
        XCTAssertEqual(persistence.statusText, "Connected")

        life.onCallEnded()
        XCTAssertNil(life.activeCallLabel)
    }

    @MainActor
    func testVoiceStoreCallResidentStateTransitions() {
        let store = VoiceStore()
        let targetId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

        // Disconnected session refuses outgoing call without faking .connecting.
        store.callResident(agentId: targetId, residentName: "Ada Resident")
        XCTAssertEqual(store.voiceSessionState, .idle)
        XCTAssertEqual(store.voiceStatusMessage, "Connect to a region before calling a resident.")

        // Connected session with blank agent ID refuses outgoing call.
        store.bindSession(gridKey: "agni", name: "Tester Resident")
        store.callResident(agentId: "   ", residentName: "Ada Resident")
        XCTAssertEqual(store.voiceSessionState, .idle)
        XCTAssertEqual(store.voiceStatusMessage, "Invalid resident for voice call.")

        // Unwired connected store transitions locally to .connecting with resident label.
        store.callResident(agentId: targetId, residentName: "Ada Resident")
        XCTAssertEqual(store.voiceSessionState, .connecting)
        XCTAssertEqual(store.voiceChannelLabel, "Ada Resident")
        XCTAssertEqual(store.voiceStatusMessage, "Calling Ada Resident…")

        // Wired handler receives normalized target UUID and trimmed label.
        var captured: (id: String, name: String)?
        store.onCallResident = { id, name in
            captured = (id, name)
        }
        store.callResident(agentId: targetId, residentName: "  Ada Resident  ")
        XCTAssertEqual(captured?.id, targetId.uuidString.lowercased())
        XCTAssertEqual(captured?.name, "Ada Resident")
    }

    @MainActor
    func testVoiceStoreRingingInviteForwardingAndAcceptRejectDispatch() {
        let store = VoiceStore()
        XCTAssertFalse(store.supportsIncomingVoiceCallSignaling)

        var acceptedCallId: String?
        var rejectedCallId: String?
        store.applySupportsIncomingVoiceCallSignaling(true)
        store.onAcceptIncomingVoiceCall = { callId in
            acceptedCallId = callId
        }
        store.onRejectIncomingVoiceCall = { callId in
            rejectedCallId = callId
        }
        XCTAssertTrue(store.supportsIncomingVoiceCallSignaling)

        let invite = call(id: "invite-1", caller: "Ada Resident", uri: "", creds: "")
        store.applyRingingIncomingCall(invite)
        XCTAssertEqual(store.ringingIncomingCall, invite)

        // Accepting dispatches to the wired CallKit/signaling handler without dropping
        // the ringing state prematurely (credential resolution may fail and keep ringing).
        _ = store.acceptIncomingVoiceCall(callId: "invite-1")
        XCTAssertEqual(acceptedCallId, "invite-1")
        XCTAssertEqual(store.ringingIncomingCall?.callId, "invite-1")

        // Rejecting clears the ringing banner immediately and dispatches the decline verb.
        _ = store.rejectIncomingVoiceCall(callId: "invite-1")
        XCTAssertEqual(rejectedCallId, "invite-1")
        XCTAssertNil(store.ringingIncomingCall)

        // Logout clears any ringing invite cleanly.
        store.applyRingingIncomingCall(invite)
        XCTAssertNotNil(store.ringingIncomingCall)
        store.resetForLogout()
        XCTAssertNil(store.ringingIncomingCall)
    }

    func testVoiceParityCoordinatorSpatialToP2PMultiagentTransition() {
        let coordinator = VoiceParityCoordinator()
        _ = coordinator.beginJoin(spec: .local(parcelLocalId: 42), gridKey: "agni")
        XCTAssertTrue(coordinator.spatialJoinDesired)
        XCTAssertEqual(coordinator.activeSpec, .local(parcelLocalId: 42))

        // Switching to a 1-on-1 P2P call clears spatial intent and sets multiagent target.
        let p2pTarget = VoiceParityCoordinator.GroupCallTarget(
            groupId: "33333333-3333-3333-3333-333333333333",
            groupName: "Ada Resident"
        )
        _ = coordinator.beginJoin(spec: .multiagent, gridKey: "agni", groupTarget: p2pTarget)
        XCTAssertFalse(coordinator.spatialJoinDesired)
        XCTAssertEqual(coordinator.activeSpec, .multiagent)
        XCTAssertEqual(coordinator.activeGroupTarget, p2pTarget)
        XCTAssertEqual(coordinator.onRegionEntered(), .preserveMultiagent)
    }
}
