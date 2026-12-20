// NavigationCoordinatorTests.swift — Unit tests for NavigationCoordinator,
// typed TeleportTarget retries, MapTileLoader, MinimapGeometry heading
// rotation, and all five documented radar-parity defect fixes.

import Observation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

@MainActor
private final class MockNavigationDriver: NavigationSessionDriver {
    var isConnected: Bool = true
    var currentRegionName: String? = "Ahern"
    var currentRegionHandle: Int64 = Int64(MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000))
    var currentPosition: (x: Float, y: Float, z: Float)? = (128, 128, 25)
    var currentBodyYaw: Float = 0
    var mapServerURL: String? = "https://map.secondlife.com"
    var nearbyAvatars: [RadarNearbyAvatar] = []
    var luaCommandPrefix: String = "/lua"
    var accountMaturity: MapAccountMaturity = .adult

    var homeCalls = 0
    var landmarkCalls: [String] = []
    var namedRegionCalls: [(String, Float, Float, Float, String?)] = []
    var regionHandleCalls: [(UInt64, Float, Float, Float, String)] = []
    var cancelCalls = 0
    var refreshCoreCalls = 0
    var completedNotifications = 0
    var movements: [AutoPilotMovement] = []
    var lookAtYaws: [Float] = []
    var setHomeCalls: [String] = []
    var createdLandmarks: [(String, String)] = []
    var joinedGroups: [(UUID, String)] = []
    var mapItemRequests: [(itemType: Int, regionHandle: UInt64)] = []
    var mapItemsHandler: ((Int, [MapOverlayItem]) -> Void)?

    var namedRegionResult: Result<Void, NavigationTeleportError> = .success(())
    var regionHandleResult: Result<Void, NavigationTeleportError> = .success(())
    var coreTeleportSession: TeleportSessionState?

    func currentTeleportSession() -> TeleportSessionState? { coreTeleportSession }
    func refreshCoreTeleportSession() -> TeleportSessionState? {
        refreshCoreCalls += 1
        return coreTeleportSession
    }

    func dispatchTeleportHome() -> Bool {
        homeCalls += 1
        return true
    }

    func dispatchTeleportLandmark(id: String) -> Bool {
        landmarkCalls.append(id)
        return true
    }

    func dispatchTeleportNamedRegion(
        regionName: String, x: Float, y: Float, z: Float, gridHost: String?
    ) -> Result<Void, NavigationTeleportError> {
        namedRegionCalls.append((regionName, x, y, z, gridHost))
        return namedRegionResult
    }

    func dispatchTeleportRegionHandle(
        handle: UInt64, x: Float, y: Float, z: Float, label: String
    ) -> Result<Void, NavigationTeleportError> {
        regionHandleCalls.append((handle, x, y, z, label))
        return regionHandleResult
    }

    func dispatchCancelTeleport() {
        cancelCalls += 1
        coreTeleportSession = nil
    }

    func dispatchSetHome(
        simName: String,
        position: (x: Float, y: Float, z: Float),
        lookAt: (x: Float, y: Float, z: Float)
    ) -> Bool {
        setHomeCalls.append(simName)
        return true
    }

    func dispatchCreateLandmark(name: String, description: String) -> Bool {
        createdLandmarks.append((name, description))
        return true
    }

    func dispatchAutoPilotMovement(_ movement: AutoPilotMovement) {
        movements.append(movement)
    }

    func dispatchLookAt(yaw: Float) {
        lookAtYaws.append(yaw)
    }

    func dispatchJoinGroup(groupId: UUID, name: String) -> Bool {
        joinedGroups.append((groupId, name))
        return true
    }

    func dispatchRequestMapItems(itemType: Int, regionHandle: UInt64) -> Bool {
        mapItemRequests.append((itemType: itemType, regionHandle: regionHandle))
        return true
    }

    func setMapItemsHandler(_ handler: ((Int, [MapOverlayItem]) -> Void)?) {
        mapItemsHandler = handler
    }

    func notifyTeleportCompleted() {
        completedNotifications += 1
    }
}

@MainActor
final class NavigationCoordinatorTests: XCTestCase {
    // MARK: - Typed TeleportTarget & Retry + Epoch Guard

    func testTypedTeleportRetryRelaunchesLandmarkHomeHandleAndNamedRegion() {
        let driver = MockNavigationDriver()
        let store = TeleportSessionStore()
        let coordinator = NavigationCoordinator(driver: driver, teleportStore: store)

        // 1. Landmark UUID retry
        coordinator.teleportToLandmark(id: "lm-uuid-123", name: "Sandbox Plaza")
        XCTAssertEqual(driver.landmarkCalls, ["lm-uuid-123"])
        XCTAssertEqual(coordinator.teleportSession?.target, .landmark(id: "lm-uuid-123", name: "Sandbox Plaza"))

        let failedLandmark = TeleportSessionState(
            destination: "Sandbox Plaza", target: .landmark(id: "lm-uuid-123", name: "Sandbox Plaza"), phase: .failed,
            error: "Timed out", attemptId: coordinator.teleportSession?.attemptId ?? 1
        )
        coordinator.observeTeleportUpdate(failedLandmark)
        coordinator.retryTeleport()
        XCTAssertEqual(driver.landmarkCalls, ["lm-uuid-123", "lm-uuid-123"])

        // 2. Named region / SLurl retry
        let dest = SlurlDestination(region: "Morris", x: 100, y: 150, z: 30, gridHost: nil)
        coordinator.teleportToSlurl(dest)
        XCTAssertEqual(driver.namedRegionCalls.count, 1)
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: dest.toDisplayLabel(),
            target: .namedRegion(regionName: "Morris", x: 100, y: 150, z: 30, gridHost: nil), phase: .failed,
            error: "Region offline", attemptId: coordinator.teleportSession?.attemptId ?? 2
        ))
        coordinator.retryTeleport()
        XCTAssertEqual(driver.namedRegionCalls.count, 2)
        XCTAssertEqual(driver.namedRegionCalls.last?.0, "Morris")

        // 3. Home retry
        coordinator.teleportHome()
        XCTAssertEqual(driver.homeCalls, 1)
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Home", target: .home, phase: .failed,
            error: "Interrupted", attemptId: coordinator.teleportSession?.attemptId ?? 3
        ))
        coordinator.retryTeleport()
        XCTAssertEqual(driver.homeCalls, 2)

        // 4. Region handle retry + graceful failure notice
        driver.regionHandleResult = .failure(NavigationTeleportError(
            message: "Direct-handle teleport is not yet supported on this runtime."
        ))
        let handle = MapSearchTeleportPolicy.regionHandle(gridX: 1005, gridY: 1002)
        coordinator.teleport(to: .regionHandle(handle: handle, x: 64, y: 64, z: 25, label: "Grid (1005, 1002)"))
        XCTAssertEqual(coordinator.teleportSession?.phase, .failed)
        XCTAssertEqual(coordinator.teleportSession?.error, "Direct-handle teleport is not yet supported on this runtime.")
        coordinator.retryTeleport()
        XCTAssertEqual(driver.regionHandleCalls.count, 2)
        XCTAssertEqual(coordinator.teleportSession?.phase, .failed)
    }

    func testTeleportEpochGuardRejectsStaleFailure() {
        let store = TeleportSessionStore()
        let first = store.startTeleportSession(target: .home)
        let second = store.startTeleportSession(target: .landmark(id: "lm-2", name: "Club"))
        XCTAssertGreaterThan(second.attemptId, first.attemptId)

        // Stale failure from attempt 1 must not clobber attempt 2.
        store.failTeleportSession(reason: "Stale error", attemptId: first.attemptId)
        XCTAssertEqual(store.session?.attemptId, second.attemptId)
        XCTAssertEqual(store.session?.phase, .initiating)
    }

    func testDisconnectedRetryFailsSynchronouslyWithoutDispatch() {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)
        coordinator.teleportToLandmark(id: "lm-1", name: "Plaza")
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Plaza", target: .landmark(id: "lm-1", name: "Plaza"), phase: .failed,
            error: "Timeout", attemptId: coordinator.teleportSession?.attemptId ?? 1
        ))
        driver.isConnected = false
        coordinator.retryTeleport()
        XCTAssertEqual(driver.landmarkCalls.count, 1)
        XCTAssertEqual(coordinator.teleportSession?.phase, .failed)
        XCTAssertEqual(coordinator.teleportSession?.error, "Not connected to Second Life")
    }

    // MARK: - Defect #1: UpdateCreateInventoryItem Low 267 & Landmark Reconciliation

    func testUpdateCreateInventoryItemDecodeAndLandmarkReconciliation() {
        let agentId = UUID()
        let txId = UUID()
        let folderId = UUID()
        let realItemId = UUID()
        let assetId = UUID()

        let body = RadarWire.encodeUpdateCreateInventoryItem(
            agentId: agentId,
            simApproved: true,
            transactionId: txId,
            itemId: realItemId,
            folderId: folderId,
            callbackId: 42,
            assetId: assetId,
            name: "Ahern (128, 128, 25)",
            description: "Ahern — 128, 128, 25"
        )
        let decoded = RadarWire.decodeUpdateCreateInventoryItem(body)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.agentId, agentId)
        XCTAssertEqual(decoded?.simApproved, true)
        XCTAssertEqual(decoded?.itemId, realItemId)
        XCTAssertEqual(decoded?.folderId, folderId)
        XCTAssertEqual(decoded?.assetId, assetId)
        XCTAssertEqual(decoded?.callbackId, 42)
        XCTAssertEqual(decoded?.name, "Ahern (128, 128, 25)")

        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)
        let synthetic = coordinator.createSyntheticLandmark(transactionId: txId, folderId: folderId, customName: nil)
        XCTAssertTrue(synthetic.isPendingReconciliation)
        XCTAssertEqual(synthetic.id, txId)

        let reconciled = coordinator.reconcileCreatedInventoryItem(packetBody: body)
        XCTAssertNotNil(reconciled)
        XCTAssertEqual(reconciled?.id, realItemId)
        XCTAssertEqual(reconciled?.isPendingReconciliation, false)
        XCTAssertEqual(coordinator.landmarkReconciler.items.count, 1)
        XCTAssertEqual(coordinator.landmarkReconciler.items.first?.id, realItemId)
    }

    // MARK: - Defect #2: Coarse Avatar Z

    func testCoarseAvatarTeleportUsesTargetZOrTerrainHeight() {
        let lower = RadarMapGeometry.teleportToAvatarDestination(
            target: (140, 150, 16), myPosition: (128, 128, 40), targetIsCoarse: true
        )
        XCTAssertEqual(lower.z, 16, accuracy: 0.01)

        let zeroZWithTerrain = RadarMapGeometry.teleportToAvatarDestination(
            target: (140, 150, 0), myPosition: (128, 128, 40), targetIsCoarse: true, terrainHeight: 22.5
        )
        XCTAssertEqual(zeroZWithTerrain.z, 22.5, accuracy: 0.01)
    }

    // MARK: - Defect #3: Post-Success TeleportHistoryState Recording

    func testTeleportHistoryMutatesOnlyOnSuccessAndNotOnFailure() {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        // Failed teleport does not record departure.
        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 128, y: 128, z: 25, gridHost: nil))
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Morris", phase: .failed, error: "Blocked", attemptId: 1
        ))
        XCTAssertFalse(coordinator.teleportHistory.canGoBack)

        // Successful teleport records departure ("Ahern").
        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 128, y: 128, z: 25, gridHost: nil))
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Morris", regionName: "Morris", phase: .completed, stepPercent: 100, attemptId: 2
        ))
        XCTAssertTrue(coordinator.teleportHistory.canGoBack)
        XCTAssertEqual(coordinator.teleportHistory.backStack.last?.regionName, "Ahern")

        // Move driver to Morris; attempt Back which FAILS -> history must NOT mutate!
        driver.currentRegionName = "Morris"
        driver.namedRegionResult = .failure(NavigationTeleportError(message: "Failed"))
        coordinator.teleportBack()
        XCTAssertTrue(coordinator.teleportHistory.canGoBack)
        XCTAssertFalse(coordinator.teleportHistory.canGoForward)

        // Retry Back with success -> history commits Back transition!
        driver.namedRegionResult = .success(())
        coordinator.teleportBack()
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Ahern", regionName: "Ahern", phase: .completed, stepPercent: 100, attemptId: 4
        ))
        XCTAssertFalse(coordinator.teleportHistory.canGoBack)
        XCTAssertTrue(coordinator.teleportHistory.canGoForward)
        XCTAssertEqual(coordinator.teleportHistory.forwardStack.last?.regionName, "Morris")
    }

    // MARK: - Defect #4: AutoPilot Stall Detection & Cancellation

    func testAutoPilotStallTimeoutManualCancelAndTeleportCancel() {
        var engine = AutoPilotEngine()
        engine.stallTimeoutTicks = 3
        engine.startWalkingTo(x: 200, y: 128, z: 25, label: "Plaza", from: (128, 128, 25))
        // Stationary across 3 ticks -> stalls.
        for i in 1 ... 2 {
            let step = engine.step(myPosition: (128, 128, 25), bodyYaw: 0)
            if case .steering = step {
                XCTAssertLessThan(i, 3)
            } else {
                XCTFail("Expected steering before stall timeout")
            }
        }
        let stalled = engine.step(myPosition: (128, 128, 25), bodyYaw: 0)
        if case .stalled(let msg) = stalled {
            XCTAssertTrue(msg.contains("unable to reach"))
        } else {
            XCTFail("Expected .stalled outcome, got \(stalled)")
        }
        XCTAssertEqual(engine.state, .idle)

        // Manual movement cancels Auto-Pilot via coordinator.
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)
        let avatar = RadarNearbyAvatar(id: UUID(), name: "Alex", x: 160, y: 128, z: 25)
        coordinator.walkToAvatar(avatar)
        XCTAssertNotEqual(coordinator.autoPilotState, .idle)
        coordinator.noteManualMovement(forward: 1, strafe: 0, up: 0, turn: 0)
        XCTAssertEqual(coordinator.autoPilotState, .idle)

        // Teleport cancels Auto-Pilot.
        coordinator.walkToAvatar(avatar)
        XCTAssertNotEqual(coordinator.autoPilotState, .idle)
        coordinator.teleportHome()
        XCTAssertEqual(coordinator.autoPilotState, .idle)
    }

    // MARK: - Defect #5: Slash Commands (/lua precedence + Resident not nearby)

    func testSlashCommandsPreserveLuaPrecedenceAndEmitResidentNotNearby() {
        let driver = MockNavigationDriver()
        let alice = RadarNearbyAvatar(id: UUID(), name: "Alice Resident", x: 140, y: 130, z: 25)
        driver.nearbyAvatars = [alice]
        let coordinator = NavigationCoordinator(driver: driver)

        // /lua always wins first.
        XCTAssertEqual(coordinator.handleChatLine("/lua print('hi')"), .forwardToMacro)

        // Missing resident returns explicit notice.
        let missingFollow = coordinator.handleChatLine("/follow NobodyHere")
        XCTAssertEqual(missingFollow, .notice(RadarResidentMatcher.notNearbyNotice))
        XCTAssertEqual(coordinator.lastNavigationNotice, "Resident not nearby")

        let missingLook = coordinator.handleChatLine("/lookat Ghost")
        XCTAssertEqual(missingLook, .notice(RadarResidentMatcher.notNearbyNotice))

        // Nearby resident matches case-insensitively.
        let followAlice = coordinator.handleChatLine("/follow alice")
        if case .handled = followAlice {
            XCTAssertNotEqual(coordinator.autoPilotState, .idle)
        } else {
            XCTFail("Expected .handled for nearby resident")
        }

        let lookAlice = coordinator.handleChatLine("/lookat Alice")
        if case .handled = lookAlice {
            XCTAssertEqual(driver.lookAtYaws.count, 1)
        } else {
            XCTFail("Expected .handled for /lookat")
        }

        // /stop cancels autopilot.
        _ = coordinator.handleChatLine("/stop")
        XCTAssertEqual(coordinator.autoPilotState, .idle)
    }

    func testSocialChatStoreCentralizesChannelZeroNavigationSlashRouting() {
        let driver = MockNavigationDriver()
        let alice = RadarNearbyAvatar(id: UUID(), name: "Alice Resident", x: 140, y: 130, z: 25)
        driver.nearbyAvatars = [alice]
        let coordinator = NavigationCoordinator(driver: driver)
        let store = SocialChatStore(chatLogStore: nil)
        store.onHandleNavigationChatLine = { [weak coordinator] line, range in
            coordinator?.handleChatLine(line, range: range)
        }

        var forwardedLines: [(line: String, range: LocalChatSpeechRange, channel: Int)] = []
        store.onSendChatLine = { line, range, channel, completion in
            forwardedLines.append((line: line, range: range, channel: channel))
            let route = LocalChatPipeline.classify(
                line: line,
                luaPrefix: "/lua",
                speechRange: range,
                channel: channel,
                cmdLineEnabled: true,
                lookupCommand: { $0.lowercased() == "/standup" ? "STAND_UP" : nil }
            )
            switch route {
            case .empty:
                completion(.empty)
            case .macro:
                completion(.macro)
            case .cmdLineCandidate:
                completion(.consumed)
            case .chat:
                completion(.sent)
            }
        }

        func send(
            _ line: String,
            range: LocalChatSpeechRange = .say,
            channel: Int = 0
        ) -> ChatComposerOutcome? {
            var captured: ChatComposerOutcome?
            store.sendChatLine(line, speechRange: range, channel: channel) { outcome in
                captured = outcome
            }
            return captured
        }

        // 1. Channel-0 navigation slash commands execute locally and never broadcast chat.
        XCTAssertEqual(
            send("/tp 128 128 30"),
            .navigationHandled(notice: "Teleporting to 128, 128, 30")
        )
        XCTAssertEqual(driver.namedRegionCalls.count, 1)
        XCTAssertEqual(driver.namedRegionCalls.last?.0, "Ahern")

        XCTAssertEqual(
            send("/teleport SandBox/64/96/40"),
            .navigationHandled(notice: "Teleporting to SandBox")
        )
        XCTAssertEqual(driver.namedRegionCalls.count, 2)
        XCTAssertEqual(driver.namedRegionCalls.last?.0, "SandBox")

        XCTAssertEqual(send("/home"), .navigationHandled(notice: "Teleporting home"))
        XCTAssertEqual(send("/gth"), .navigationHandled(notice: "Teleporting home"))
        XCTAssertEqual(driver.homeCalls, 2)

        XCTAssertEqual(send("/sethome"), .navigationHandled(notice: "Home location set"))
        XCTAssertEqual(driver.setHomeCalls, ["Ahern"])

        if case .navigationHandled(let notice)? = send("/landmark") {
            XCTAssertTrue(notice?.contains("Landmark") == true)
        } else {
            XCTFail("Expected .navigationHandled for /landmark")
        }
        XCTAssertEqual(
            send("/lm Cafe"),
            .navigationHandled(notice: "Landmark \"Cafe\" created")
        )
        XCTAssertEqual(driver.createdLandmarks.count, 2)

        XCTAssertEqual(
            send("/follow Alice"),
            .navigationHandled(notice: "Following Alice Resident")
        )
        XCTAssertNotEqual(coordinator.autoPilotState, .idle)

        XCTAssertEqual(
            send("/lookat Alice"),
            .navigationHandled(notice: "Looking at Alice Resident")
        )
        XCTAssertEqual(driver.lookAtYaws.count, 1)

        XCTAssertEqual(send("/stop"), .navigationHandled(notice: "Auto-Pilot stopped"))
        XCTAssertEqual(coordinator.autoPilotState, .idle)

        // 2. Missing nearby resident returns .navigationNotice without broadcasting chat.
        XCTAssertEqual(
            send("/follow MissingName"),
            .navigationNotice(RadarResidentMatcher.notNearbyNotice)
        )
        XCTAssertEqual(
            send("/lookat MissingName"),
            .navigationNotice(RadarResidentMatcher.notNearbyNotice)
        )

        // 3. Incomplete slash commands return .empty (keeping draft) and never broadcast.
        XCTAssertEqual(send("/tp"), .empty)
        XCTAssertEqual(send("/teleport"), .empty)
        XCTAssertEqual(send("/follow"), .empty)
        XCTAssertEqual(send("/lookat"), .empty)

        // 4. LocalChatMode overload also routes channel-0 navigation commands.
        var modeOutcome: ChatComposerOutcome?
        store.sendChatLine("/home", mode: .shout, channel: 0) { outcome in
            modeOutcome = outcome
        }
        XCTAssertEqual(modeOutcome, .navigationHandled(notice: "Teleporting home"))
        XCTAssertEqual(driver.homeCalls, 3)

        // Zero packets forwarded for all handled, failed, or incomplete navigation commands above.
        XCTAssertTrue(forwardedLines.isEmpty)

        // 5. /lua precedence always wins even if a navigation command name follows.
        XCTAssertEqual(send("/lua /home"), .macro)
        XCTAssertEqual(send("  /lua print(1)"), .macro)
        XCTAssertEqual(driver.homeCalls, 3)

        // 6. Chat triggers (/me, /say, /whisper, /shout, /<channel>) and CmdLine words forward intact.
        XCTAssertEqual(send("/me waves"), .sent)
        XCTAssertEqual(send("/say Hello", range: .whisper), .sent)
        XCTAssertEqual(send("/whisper Quiet", range: .shout), .sent)
        XCTAssertEqual(send("/shout Hey", range: .whisper), .sent)
        XCTAssertEqual(send("/1 open"), .sent)
        XCTAssertEqual(send("/standup"), .consumed)
        XCTAssertEqual(forwardedLines.map(\.line), [
            "/lua /home",
            "  /lua print(1)",
            "/me waves",
            "/say Hello",
            "/whisper Quiet",
            "/shout Hey",
            "/1 open",
            "/standup",
        ])

        // 7. Non-zero channels bypass NavigationCoordinator completely.
        forwardedLines.removeAll()
        XCTAssertEqual(send("/home", range: .say, channel: 1), .sent)
        XCTAssertEqual(send("/tp 128 128 30", range: .shout, channel: 7), .sent)
        XCTAssertEqual(driver.homeCalls, 3)
        XCTAssertEqual(driver.namedRegionCalls.count, 2)
        XCTAssertEqual(forwardedLines.count, 2)
        XCTAssertEqual(forwardedLines[0].line, "/home")
        XCTAssertEqual(forwardedLines[0].channel, 1)
        XCTAssertEqual(forwardedLines[1].line, "/tp 128 128 30")
        XCTAssertEqual(forwardedLines[1].range, .shout)
        XCTAssertEqual(forwardedLines[1].channel, 7)
    }

    // MARK: - MapTileLoader: Sanitization, No SL Fallback, LRU, Pause/Cancel

    func testMapTileLoaderNoSLFallbackLRUAndPause() async {
        // OpenSim/missing map-server-url must NEVER fetch Second Life tile hosts.
        var requestedURLs: [URL] = []
        let loader = MapTileLoader(maxEntries: 2) { url in
            requestedURLs.append(url)
            return Data([0x89, 0x50, 0x4E, 0x47])
        }

        XCTAssertNil(loader.requestTile(x: 1000, y: 1000, mapServerURL: nil))
        XCTAssertNil(loader.requestTile(x: 1000, y: 1000, mapServerURL: "ftp://invalid.example"))
        XCTAssertTrue(requestedURLs.isEmpty)

        // Valid grid map-server-url fetches and caches with LRU eviction.
        let server = "https://tiles.mygrid.example/maps/"
        let t1 = loader.requestTile(x: 1000, y: 1000, mapServerURL: server)
        let t2 = loader.requestTile(x: 1001, y: 1000, mapServerURL: server)
        await t1?.value
        await t2?.value
        XCTAssertEqual(loader.cachedCount, 2)
        XCTAssertNotNil(loader.cachedData(x: 1000, y: 1000, mapServerURL: server))

        // Adding 3rd entry evicts least recently used (1001 was touched after 1000, wait: we just called cachedData on 1000 so 1001 is LRU).
        let t3 = loader.requestTile(x: 1002, y: 1000, mapServerURL: server)
        await t3?.value
        XCTAssertEqual(loader.cachedCount, 2)
        XCTAssertNotNil(loader.cachedData(x: 1000, y: 1000, mapServerURL: server))
        XCTAssertNil(loader.cachedData(x: 1001, y: 1000, mapServerURL: server))
        XCTAssertNotNil(loader.cachedData(x: 1002, y: 1000, mapServerURL: server))

        // Pause blocks new fetches.
        loader.pauseAndCancelInFlight()
        XCTAssertNil(loader.requestTile(x: 1003, y: 1000, mapServerURL: server))
    }

    // MARK: - MinimapGeometry Heading Rotation & Directory Inspectors

    func testMinimapHeadingRotationAndDirectoryGroupFeePolicy() {
        // Looking east (bearing 90 deg -> yaw = -pi/2): a marker due east (+10, 0)
        // rotates to straight ahead (+Y = +10, dx = 0).
        let yawEast = Float(-Double.pi / 2)
        let rotated = MinimapGeometry.rotatedOffset(offsetDx: 10, offsetDy: 0, cameraYawRadians: yawEast)
        XCTAssertEqual(rotated.dx, 0, accuracy: 0.001)
        XCTAssertEqual(rotated.dy, 10, accuracy: 0.001)

        // Group join fee confirmation rule.
        let paidGroup = DirectoryGroupItem(
            id: UUID(), name: "Builders", charter: "", memberCount: 10,
            openEnrollment: true, membershipFee: 50, isMember: false
        )
        XCTAssertTrue(paidGroup.requiresFeeConfirmation)
        let freeGroup = DirectoryGroupItem(
            id: UUID(), name: "Free", charter: "", memberCount: 10,
            openEnrollment: true, membershipFee: 0, isMember: false
        )
        XCTAssertFalse(freeGroup.requiresFeeConfirmation)
    }

    // MARK: - Consolidated State: Completion Hook, CanGoBack/Forward, Epoch Guard & Foreground Polling

    func testTeleportCompletionNotifiesDriverOnceAndUpdatesCanGoBackForward() {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        XCTAssertFalse(coordinator.canGoBack)
        XCTAssertFalse(coordinator.canGoForward)
        XCTAssertEqual(driver.completedNotifications, 0)

        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 128, y: 128, z: 25, gridHost: nil))
        let attemptId = coordinator.teleportSession?.attemptId ?? 1

        // Non-terminal update must not fire completion callback or mutate history.
        coordinator.observeTeleportUpdate(TeleportSessionState(
            destination: "Morris", regionName: "Morris", phase: .contacting, stepPercent: 40, attemptId: attemptId
        ))
        XCTAssertEqual(driver.completedNotifications, 0)
        XCTAssertFalse(coordinator.canGoBack)

        // Transition into .completed fires notifyTeleportCompleted() once and commits history.
        let completed = TeleportSessionState(
            destination: "Morris", regionName: "Morris", phase: .completed, stepPercent: 100, attemptId: attemptId
        )
        coordinator.observeTeleportUpdate(completed)
        XCTAssertEqual(driver.completedNotifications, 1)
        XCTAssertTrue(coordinator.canGoBack)
        XCTAssertFalse(coordinator.canGoForward)

        // Repeated .completed update must not double-notify.
        coordinator.observeTeleportUpdate(completed)
        XCTAssertEqual(driver.completedNotifications, 1)
    }

    func testFailTeleportAttemptHonorsEpochGuardAndPreservesHistory() {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        coordinator.teleport(to: .namedRegion(regionName: "Morris", x: 128, y: 128, z: 25, gridHost: nil))
        let firstAttemptId = coordinator.teleportSession?.attemptId ?? 1

        coordinator.teleport(to: .namedRegion(regionName: "Sandbox", x: 64, y: 64, z: 25, gridHost: nil))
        let secondAttemptId = coordinator.teleportSession?.attemptId ?? 2
        XCTAssertGreaterThan(secondAttemptId, firstAttemptId)

        // Stale async failure from attempt 1 must be ignored.
        coordinator.failTeleportAttempt(attemptId: firstAttemptId, reason: "Stale slash failure")
        XCTAssertEqual(coordinator.teleportSession?.attemptId, secondAttemptId)
        XCTAssertEqual(coordinator.teleportSession?.phase, .initiating)

        // Matching attempt failure transitions to .failed and does not corrupt history.
        coordinator.failTeleportAttempt(attemptId: secondAttemptId, reason: "Region unreachable")
        XCTAssertEqual(coordinator.teleportSession?.phase, .failed)
        XCTAssertEqual(coordinator.teleportSession?.error, "Region unreachable")
        XCTAssertFalse(coordinator.canGoBack)
        XCTAssertEqual(driver.completedNotifications, 0)
    }

    func testBackgroundSuspendsTeleportObservationAndForegroundResumesSingleLoop() async {
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        // Start in background: launching a teleport must not poll while backgrounded.
        coordinator.setForegroundActive(false)
        coordinator.teleportHome()
        let attemptId = coordinator.teleportSession?.attemptId ?? 1
        driver.coreTeleportSession = TeleportSessionState(
            destination: "Home", regionName: "Ahern", phase: .contacting, stepPercent: 50, attemptId: attemptId
        )

        // Longer than two 250ms poll intervals: a wrongly-running
        // background loop would have refreshed by now.
        try? await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(driver.refreshCoreCalls, 0)

        // Return to foreground: single 250ms polling task queries core
        // and completes cleanly. Wait for the terminal phase with a
        // deadline instead of a fixed sleep — a fixed 350ms window
        // raced MainActor scheduling on loaded CI runners (Appetize
        // 49625489210: refresh still 0, phase .initiating).
        driver.coreTeleportSession = TeleportSessionState(
            destination: "Home", regionName: "Ahern", phase: .completed, stepPercent: 100, attemptId: attemptId
        )
        coordinator.setForegroundActive(true)
        let deadline = ContinuousClock.now + .seconds(10)
        while coordinator.teleportSession?.phase != .completed,
              ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertGreaterThanOrEqual(driver.refreshCoreCalls, 1)
        XCTAssertEqual(coordinator.teleportSession?.phase, .completed)
        XCTAssertEqual(driver.completedNotifications, 1)

        // Single loop: terminal phase stops polling, so the refresh
        // count is stable across further poll intervals.
        let settledRefreshCalls = driver.refreshCoreCalls
        try? await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(driver.refreshCoreCalls, settledRefreshCalls)
        XCTAssertEqual(driver.completedNotifications, 1)
    }

    // MARK: - @Observable Per-Property Granularity & Benchmark

    func testWorldMapViewportUpdatesDoNotInvalidateTeleportHistoryObserver() {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        let historyInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.teleportHistory
            _ = coordinator.canGoBack
            _ = coordinator.canGoForward
        } onChange: {
            historyInvalidations.value += 1
        }
        for frame in 1 ... 100 {
            coordinator.worldMapViewport = WorldMapViewport(
                centerGridX: 1000.5 + Float(frame) * 0.05,
                centerGridY: 1000.5 + Float(frame) * 0.02,
                tileSize: Float(64 + (frame % 32))
            )
        }
        XCTAssertEqual(historyInvalidations.value, 0)

        let viewportInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.worldMapViewport
        } onChange: {
            viewportInvalidations.value += 1
        }
        coordinator.worldMapViewport = WorldMapViewport(centerGridX: 1010.0, centerGridY: 1010.0, tileSize: 80)
        XCTAssertEqual(viewportInvalidations.value, 1)
    }

    func testAutoPilotUnchangedTicksAndRedundantStopDoNotInvalidateObservers() {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        // Calling stopAutoPilot() when already idle must not invalidate autoPilotState.
        let idleStopInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.autoPilotState
        } onChange: {
            idleStopInvalidations.value += 1
        }
        coordinator.stopAutoPilot()
        XCTAssertEqual(idleStopInvalidations.value, 0)

        // Start walking toward a nearby target.
        let target = RadarNearbyAvatar(id: UUID(), name: "Bob", x: 150, y: 128, z: 25)
        coordinator.walkToAvatar(target)
        guard case .walkingTo = coordinator.autoPilotState else {
            return XCTFail("Expected active walkingTo state")
        }

        // Unchanged 10 Hz ticks must trigger zero invalidations on autoPilotState and teleportHistory.
        let unchangedAutoPilotInvalidations = Counter()
        let historyInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.autoPilotState
        } onChange: {
            unchangedAutoPilotInvalidations.value += 1
        }
        withObservationTracking {
            _ = coordinator.teleportHistory
        } onChange: {
            historyInvalidations.value += 1
        }
        for _ in 0 ..< 10 {
            _ = coordinator.stepAutoPilotOnce()
        }
        XCTAssertEqual(unchangedAutoPilotInvalidations.value, 0)
        XCTAssertEqual(historyInvalidations.value, 0)

        // Moving closer updates autoPilotState once without invalidating teleportHistory.
        driver.currentPosition = (135, 128, 25)
        _ = coordinator.stepAutoPilotOnce()
        XCTAssertEqual(unchangedAutoPilotInvalidations.value, 1)
        XCTAssertEqual(historyInvalidations.value, 0)
    }

    func testMapTileLoaderTracksRevisionWithoutInvalidatingOnInternalState() async {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let loader = MapTileLoader(maxEntries: 4) { _ in
            Data([0x89, 0x50, 0x4E, 0x47])
        }

        // Mutating @ObservationIgnored internal fields must not invalidate revision observers.
        let pauseInvalidations = Counter()
        withObservationTracking {
            _ = loader.revision
        } onChange: {
            pauseInvalidations.value += 1
        }
        loader.pauseAndCancelInFlight()
        loader.resume()
        XCTAssertEqual(pauseInvalidations.value, 0)

        // Completing a tile fetch increments revision and invalidates observers reading revision.
        let task = loader.requestTile(x: 1000, y: 1000, mapServerURL: "https://tiles.mygrid.example/maps/")
        await task?.value
        XCTAssertEqual(loader.revision, 1)
        XCTAssertEqual(pauseInvalidations.value, 1)
    }

    func testObservationTrackingBenchmarkMapGesturesAndAutoPilotTicks() {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver)

        // Baseline (ObservableObject): every worldMapViewport mutation (120 frames) and
        // every autopilot tick (50 ticks) broadcast objectWillChange to all observers.
        let baselineMapGestureBroadcasts = 120
        let baselineAutoPilotTickBroadcasts = 50

        // Post-fix: 120 simulated map gesture frames produce 0 cross-domain invalidations.
        let mapCrossDomainInvalidations = Counter()
        withObservationTracking {
            _ = coordinator.teleportHistory
            _ = coordinator.teleportSession
            _ = coordinator.canGoBack
            _ = coordinator.canGoForward
        } onChange: {
            mapCrossDomainInvalidations.value += 1
        }
        for frame in 1 ... baselineMapGestureBroadcasts {
            coordinator.worldMapViewport = WorldMapViewport(
                centerGridX: 1000.5 + Float(frame) * 0.01,
                centerGridY: 1000.5 - Float(frame) * 0.01,
                tileSize: Float(64 + (frame % 48))
            )
        }
        XCTAssertEqual(mapCrossDomainInvalidations.value, 0)
        XCTAssertLessThan(mapCrossDomainInvalidations.value, baselineMapGestureBroadcasts)

        // Post-fix: 50 simulated autopilot ticks produce 0 cross-domain invalidations
        // and 0 autoPilotState invalidations during the 49 unchanged ticks prior to stall timeout.
        let target = RadarNearbyAvatar(id: UUID(), name: "BenchmarkTarget", x: 160, y: 128, z: 25)
        coordinator.walkToAvatar(target)

        let autoPilotCrossDomainInvalidations = Counter()
        let autoPilotStateInvalidations = Counter()

        withObservationTracking {
            _ = coordinator.teleportHistory
            _ = coordinator.teleportSession
        } onChange: {
            autoPilotCrossDomainInvalidations.value += 1
        }
        withObservationTracking {
            _ = coordinator.autoPilotState
        } onChange: {
            autoPilotStateInvalidations.value += 1
        }

        // Ticks 1..<50: position is unchanged, so equality guard suppresses autoPilotState writes.
        for _ in 1 ..< AutoPilotEngine.defaultStallTimeoutTicks {
            _ = coordinator.stepAutoPilotOnce()
        }
        XCTAssertEqual(autoPilotStateInvalidations.value, 0)
        XCTAssertEqual(autoPilotCrossDomainInvalidations.value, 0)

        // Tick 50: stall timeout fires and legitimately transitions autoPilotState to .idle once.
        _ = coordinator.stepAutoPilotOnce()
        XCTAssertEqual(autoPilotStateInvalidations.value, 1)
        XCTAssertEqual(autoPilotCrossDomainInvalidations.value, 0)
        XCTAssertLessThan(autoPilotCrossDomainInvalidations.value, baselineAutoPilotTickBroadcasts)
        XCTAssertEqual(coordinator.autoPilotState, .idle)
    }

    // MARK: - World Map Tile Debouncing, Cancellation, Concurrency Cap & Cache Separation

    private func waitUntilIdle(_ loader: MapTileLoader, timeoutNanoseconds: UInt64 = 5_000_000_000) async {
        let step: UInt64 = 5_000_000
        var elapsed: UInt64 = 0
        while (loader.inFlightCount > 0 || loader.pendingCount > 0) && elapsed < timeoutNanoseconds {
            try? await Task.sleep(for: .nanoseconds(step))
            elapsed += step
        }
    }

    func testDebouncedThirtyFramePanReducesRequestsAndCapsConcurrency() async {
        // Baseline: unthrottled per-frame dispatch across 30 consecutive pan frames.
        let baselineTracker = TileFetchMetricsRecorder(delayNanoseconds: 0)
        let baselineDriver = MockNavigationDriver()
        let baselineLoader = MapTileLoader { url in
            try await baselineTracker.fetch(url)
        }
        let baselineCoordinator = NavigationCoordinator(
            driver: baselineDriver,
            tileLoader: baselineLoader
        )
        baselineCoordinator.setMapOrRadarVisible(true)
        baselineCoordinator.worldMapViewport = WorldMapViewport(
            centerGridX: 1000.5, centerGridY: 1000.5, tileSize: WorldMapViewport.defaultTileSize
        )

        for frame in 1 ... 30 {
            baselineCoordinator.worldMapViewport = WorldMapViewport(
                centerGridX: 1000.5 + Float(frame),
                centerGridY: 1000.5,
                tileSize: WorldMapViewport.defaultTileSize
            )
            baselineCoordinator.requestVisibleWorldMapTiles(width: 390, height: 600)
            await waitUntilIdle(baselineLoader)
        }
        let baselineRequests = await baselineTracker.totalRequests

        // Debounced path: 30 rapid gesture frames call scheduleVisibleWorldMapTiles,
        // then flush once on gesture end with requestVisibleWorldMapTiles.
        let debouncedTracker = TileFetchMetricsRecorder(delayNanoseconds: 2_000_000)
        let debouncedDriver = MockNavigationDriver()
        let debouncedLoader = MapTileLoader(maxConcurrentFetches: 6) { url in
            try await debouncedTracker.fetch(url)
        }
        let debouncedCoordinator = NavigationCoordinator(
            driver: debouncedDriver,
            tileLoader: debouncedLoader
        )
        debouncedCoordinator.setMapOrRadarVisible(true)
        debouncedCoordinator.worldMapViewport = WorldMapViewport(
            centerGridX: 1000.5, centerGridY: 1000.5, tileSize: WorldMapViewport.defaultTileSize
        )

        for frame in 1 ... 30 {
            debouncedCoordinator.worldMapViewport = WorldMapViewport(
                centerGridX: 1000.5 + Float(frame),
                centerGridY: 1000.5,
                tileSize: WorldMapViewport.defaultTileSize
            )
            debouncedCoordinator.scheduleVisibleWorldMapTiles(width: 390, height: 600)
        }

        // No per-frame fetch storm before the 200ms debounce window elapses.
        let midGestureRequests = await debouncedTracker.totalRequests
        XCTAssertEqual(midGestureRequests, 0)

        // Gesture end flushes immediately for the final viewport.
        debouncedCoordinator.requestVisibleWorldMapTiles(width: 390, height: 600)
        await waitUntilIdle(debouncedLoader)

        let debouncedRequests = await debouncedTracker.totalRequests
        let peakConcurrent = await debouncedTracker.peakConcurrent

        XCTAssertGreaterThan(baselineRequests, 0)
        XCTAssertGreaterThan(debouncedRequests, 0)
        XCTAssertLessThanOrEqual(peakConcurrent, 6)
        XCTAssertLessThanOrEqual(Double(debouncedRequests), Double(baselineRequests) * 0.25)
    }

    func testViewportPanCancelsOffscreenTilesAndPreservesOverlap() async throws {
        let gate = GatedTileFetcher()
        let loader = MapTileLoader(maxConcurrentFetches: 2) { url in
            try await gate.fetch(url)
        }
        let server = "https://tiles.mygrid.example/maps"

        // Region A: 4 tiles; first 2 are in-flight, remaining 2 are queued.
        let regionA: [(x: Int, y: Int)] = [
            (x: 1000, y: 1000),
            (x: 1001, y: 1000),
            (x: 1002, y: 1000),
            (x: 1003, y: 1000),
        ]
        loader.syncVisibleTiles(
            coordinates: regionA,
            center: (x: 1000.5, y: 1000.5),
            mapServerURL: server
        )

        await gate.waitForActiveCount(2)
        XCTAssertEqual(loader.inFlightCount, 2)
        XCTAssertEqual(loader.pendingCount, 2)

        let revisionBeforeCancel = loader.revision

        // Pan to overlapping Region B keeping (1000, 1000) visible while dropping (1001..1003, 1000).
        let regionB: [(x: Int, y: Int)] = [
            (x: 1000, y: 1000),
            (x: 1100, y: 1100),
        ]
        loader.syncVisibleTiles(
            coordinates: regionB,
            center: (x: 1000.5, y: 1000.5),
            mapServerURL: server
        )

        // Wait briefly for cancellation handler to record cancelled off-screen tile.
        try? await Task.sleep(for: .milliseconds(25))

        let overlapKey = try XCTUnwrap(MapTileLoader.cacheKey(x: 1000, y: 1000, mapServerURL: server))
        let droppedKey = try XCTUnwrap(MapTileLoader.cacheKey(x: 1001, y: 1000, mapServerURL: server))
        let cancelledKeys = await gate.cancelledKeys
        XCTAssertTrue(cancelledKeys.contains(droppedKey))
        XCTAssertFalse(cancelledKeys.contains(overlapKey))

        // Cancellation must not increment revision or negative-cache cancelled tiles.
        XCTAssertEqual(loader.revision, revisionBeforeCancel)
        XCTAssertEqual(loader.failedCachedCount, 0)

        // Release remaining active fetches and confirm overlap + new tile load cleanly.
        await gate.releaseAll()
        await waitUntilIdle(loader)
        XCTAssertNotNil(loader.cachedData(x: 1000, y: 1000, mapServerURL: server))
        XCTAssertNotNil(loader.cachedData(x: 1100, y: 1100, mapServerURL: server))
        XCTAssertNil(loader.cachedData(x: 1001, y: 1000, mapServerURL: server))

        // Disjoint pan cancels all active and queued fetches for the previous region.
        let gate2 = GatedTileFetcher()
        let loader2 = MapTileLoader(maxConcurrentFetches: 2) { url in
            try await gate2.fetch(url)
        }
        loader2.syncVisibleTiles(
            coordinates: [(x: 2000, y: 2000), (x: 2001, y: 2000), (x: 2002, y: 2000)],
            center: (x: 2000.5, y: 2000.5),
            mapServerURL: server
        )
        await gate2.waitForActiveCount(2)
        loader2.syncVisibleTiles(
            coordinates: [(x: 2500, y: 2500)],
            center: (x: 2500.5, y: 2500.5),
            mapServerURL: server
        )
        try? await Task.sleep(for: .milliseconds(25))
        let disjointKey0 = try XCTUnwrap(MapTileLoader.cacheKey(x: 2000, y: 2000, mapServerURL: server))
        let disjointKey1 = try XCTUnwrap(MapTileLoader.cacheKey(x: 2001, y: 2000, mapServerURL: server))
        let disjointCancelled = await gate2.cancelledKeys
        XCTAssertTrue(disjointCancelled.contains(disjointKey0))
        XCTAssertTrue(disjointCancelled.contains(disjointKey1))
        await gate2.releaseAll()
        await waitUntilIdle(loader2)
        XCTAssertNotNil(loader2.cachedData(x: 2500, y: 2500, mapServerURL: server))
        XCTAssertNil(loader2.cachedData(x: 2002, y: 2000, mapServerURL: server))
    }

    func testSyncVisibleTilesPrioritizesCenterFirstWithinConcurrencyLimit() async throws {
        let recorder = TileFetchMetricsRecorder(delayNanoseconds: 5_000_000)
        let loader = MapTileLoader(maxConcurrentFetches: 2) { url in
            try await recorder.fetch(url)
        }
        let server = "https://tiles.mygrid.example/maps"

        var coords: [(x: Int, y: Int)] = []
        for gx in 998 ... 1002 {
            for gy in 998 ... 1002 {
                coords.append((x: gx, y: gy))
            }
        }

        loader.syncVisibleTiles(
            coordinates: coords,
            center: (x: 1000.5, y: 1000.5),
            mapServerURL: server
        )
        await waitUntilIdle(loader)

        let peak = await recorder.peakConcurrent
        let urls = await recorder.requestedURLs
        let centerKey = try XCTUnwrap(MapTileLoader.cacheKey(x: 1000, y: 1000, mapServerURL: server))
        let cornerKey = try XCTUnwrap(MapTileLoader.cacheKey(x: 998, y: 998, mapServerURL: server))

        XCTAssertLessThanOrEqual(peak, 2)
        XCTAssertEqual(urls.count, 25)
        XCTAssertEqual(urls.first?.absoluteString, centerKey)
        if let centerIndex = urls.firstIndex(where: { $0.absoluteString == centerKey }),
           let cornerIndex = urls.firstIndex(where: { $0.absoluteString == cornerKey }) {
            XCTAssertLessThan(centerIndex, cornerIndex)
        } else {
            XCTFail("Expected both center and corner tile URLs to be requested")
        }
    }

    func testZoomedOut225TileViewportAvoidsSelfEvictionWithMixedFailures() async {
        let recorder = TileFetchMetricsRecorder(delayNanoseconds: 0) { url in
            // Fail roughly half of the tiles (odd sum of grid coords) to simulate water 404s.
            let parts = url.lastPathComponent.split(separator: "-")
            guard parts.count >= 4,
                  let gx = Int(parts[2]),
                  let gy = Int(parts[3]) else {
                return false
            }
            return (gx + gy) % 2 != 0
        }
        let loader = MapTileLoader { url in
            try await recorder.fetch(url)
        }
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(driver: driver, tileLoader: loader)
        coordinator.setMapOrRadarVisible(true)
        // centerGridX/Y = 1007.0 with tileSize 48 and 576x576 yields 1000...1014 x 1000...1014 (15x15 = 225 tiles).
        coordinator.worldMapViewport = WorldMapViewport(
            centerGridX: 1007.0,
            centerGridY: 1007.0,
            tileSize: WorldMapViewport.minTileSize
        )

        coordinator.requestVisibleWorldMapTiles(width: 576, height: 576)
        await waitUntilIdle(loader)

        let firstPassRequests = await recorder.totalRequests
        let peakConcurrent = await recorder.peakConcurrent
        XCTAssertEqual(firstPassRequests, 225)
        XCTAssertEqual(loader.cachedCount, 113)
        XCTAssertEqual(loader.failedCachedCount, 112)
        XCTAssertLessThanOrEqual(peakConcurrent, MapTileLoader.defaultMaxConcurrentFetches)

        // Subsequent sync for the exact same zoomed-out viewport must trigger zero refetches.
        coordinator.requestVisibleWorldMapTiles(width: 576, height: 576)
        await waitUntilIdle(loader)

        let secondPassRequests = await recorder.totalRequests
        XCTAssertEqual(secondPassRequests, firstPassRequests)
    }

    func testPauseClearAndBackgroundDrainInFlightPendingAndDebounce() async {
        let gate = GatedTileFetcher()
        let loader = MapTileLoader(maxConcurrentFetches: 2) { url in
            try await gate.fetch(url)
        }
        let server = "https://tiles.mygrid.example/maps"
        let coords = (0 ..< 6).map { (x: 1000 + $0, y: 1000) }

        loader.syncVisibleTiles(coordinates: coords, center: (x: 1000.5, y: 1000.5), mapServerURL: server)
        await gate.waitForActiveCount(2)
        XCTAssertEqual(loader.inFlightCount, 2)
        XCTAssertEqual(loader.pendingCount, 4)

        loader.pauseAndCancelInFlight()
        XCTAssertTrue(loader.isPaused)
        XCTAssertEqual(loader.inFlightCount, 0)
        XCTAssertEqual(loader.pendingCount, 0)

        loader.resume()
        loader.syncVisibleTiles(coordinates: coords, center: (x: 1000.5, y: 1000.5), mapServerURL: server)
        await gate.waitForActiveCount(2)
        XCTAssertEqual(loader.inFlightCount, 2)
        XCTAssertEqual(loader.pendingCount, 4)

        loader.clear()
        XCTAssertEqual(loader.inFlightCount, 0)
        XCTAssertEqual(loader.pendingCount, 0)
        XCTAssertEqual(loader.cachedCount, 0)
        XCTAssertEqual(loader.failedCachedCount, 0)

        // Backgrounding cancels any pending debounced tile sync.
        let recorder = TileFetchMetricsRecorder(delayNanoseconds: 0)
        let bgLoader = MapTileLoader { url in
            try await recorder.fetch(url)
        }
        let driver = MockNavigationDriver()
        let coordinator = NavigationCoordinator(
            driver: driver,
            tileLoader: bgLoader,
            worldMapTileDebounceNanoseconds: 30_000_000
        )
        coordinator.setMapOrRadarVisible(true)
        coordinator.scheduleVisibleWorldMapTiles(width: 390, height: 600)
        coordinator.setForegroundActive(false)
        try? await Task.sleep(for: .milliseconds(80))
        let bgRequests = await recorder.totalRequests
        XCTAssertEqual(bgRequests, 0)
    }

    func testFocusWorldMapCentersViewportAndPreservesPendingFocus() {
        let driver = MockNavigationDriver()
        driver.currentRegionHandle = Int64(MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000))
        driver.currentRegionName = "Home Region"
        let coordinator = NavigationCoordinator(driver: driver)

        let targetCoords = MapSearchTeleportPolicy.directoryCoords(
            globalX: 1050.0 * 256.0 + 128.0,
            globalY: 1060.0 * 256.0 + 64.0,
            globalZ: 28.0,
            flags: 0
        )
        coordinator.focusWorldMap(
            name: "Featured Venue",
            simName: "Skyline Plaza",
            coords: targetCoords
        )

        XCTAssertTrue(coordinator.hasPendingWorldMapFocus)
        XCTAssertEqual(coordinator.worldMapViewport.centerGridX, 1050.5, accuracy: 0.02)
        XCTAssertEqual(coordinator.worldMapViewport.centerGridY, 1060.25, accuracy: 0.02)
        if case .onlineRegion(let gx, let gy, let lx, let ly, let regionName, _, let handle) = coordinator.selectedMapTap {
            XCTAssertEqual(gx, 1050)
            XCTAssertEqual(gy, 1060)
            XCTAssertEqual(lx, 128, accuracy: 0.5)
            XCTAssertEqual(ly, 64, accuracy: 0.5)
            XCTAssertEqual(regionName, "Skyline Plaza")
            XCTAssertEqual(handle, targetCoords.regionHandle)
        } else {
            XCTFail("Expected onlineRegion selection after focusWorldMap")
        }

        // First onAppear preserves the pending focus instead of recentering on current region.
        coordinator.centerWorldMapOnCurrentRegionIfNeeded()
        XCTAssertFalse(coordinator.hasPendingWorldMapFocus)
        XCTAssertEqual(coordinator.worldMapViewport.centerGridX, 1050.5, accuracy: 0.02)
        XCTAssertEqual(coordinator.worldMapViewport.centerGridY, 1060.25, accuracy: 0.02)

        // Subsequent onAppear recenters on current region normally.
        coordinator.centerWorldMapOnCurrentRegionIfNeeded()
        XCTAssertEqual(coordinator.worldMapViewport.centerGridX, 1000.5, accuracy: 0.02)
        XCTAssertEqual(coordinator.worldMapViewport.centerGridY, 1000.5, accuracy: 0.02)
    }

    func testNavigationCoordinateIntPolicySaturatesInsteadOfTrapping() {
        // In-range behaviour is unchanged: truncation toward
        // zero for labels/landmarks, rounding for destinations.
        XCTAssertEqual(NavigationCoordinateIntPolicy.truncated(128.9), 128)
        XCTAssertEqual(NavigationCoordinateIntPolicy.truncated(-128.9), -128)
        XCTAssertEqual(NavigationCoordinateIntPolicy.truncated(Float(25.5)), 25)
        XCTAssertEqual(NavigationCoordinateIntPolicy.rounded(128.5), 129)
        XCTAssertEqual(NavigationCoordinateIntPolicy.rounded(Float(127.4)), 127)
        // Server/persisted extremes saturate; NaN reads as 0.
        XCTAssertEqual(NavigationCoordinateIntPolicy.truncated(Double.nan), 0)
        XCTAssertEqual(NavigationCoordinateIntPolicy.truncated(Double.infinity), Int.max)
        XCTAssertEqual(NavigationCoordinateIntPolicy.truncated(-1e30), Int.min)
        XCTAssertEqual(NavigationCoordinateIntPolicy.rounded(Float.nan), 0)
        XCTAssertEqual(NavigationCoordinateIntPolicy.rounded(Float.infinity), Int.max)
        XCTAssertEqual(NavigationCoordinateIntPolicy.rounded(-Float.infinity), Int.min)
        // The landmark clamp bounds extremes instead of
        // trapping in the conversion ahead of it.
        XCTAssertEqual(
            NavigationCoordinateIntPolicy.clampedRounded(.infinity, minimum: 0, maximum: 255),
            255
        )
        XCTAssertEqual(
            NavigationCoordinateIntPolicy.clampedRounded(.nan, minimum: 0, maximum: 4095),
            0
        )
        XCTAssertEqual(
            NavigationCoordinateIntPolicy.clampedRounded(128.6, minimum: 0, maximum: 255),
            129
        )
    }

    // MARK: - World Map MapItem Overlays, Maturity Gating, Hit-Testing & Reset

    func testMapItemOverlayRequestsOnlyOnlineVisibleRegionsAndRespectsPauseGuards() {
        let suiteName = "NavigationCoordinatorOverlayTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let driver = MockNavigationDriver()
        driver.accountMaturity = .moderate
        let prefs = MapOverlayLegendPreferences(defaults: defaults)
        prefs.setEnabled(true, for: .people)
        prefs.setEnabled(false, for: .infohubs)
        prefs.setEnabled(false, for: .generalEvents)
        prefs.setEnabled(true, for: .adultEvents) // Should be gated out by .moderate maturity

        let coordinator = NavigationCoordinator(
            driver: driver,
            overlayLegendPreferences: prefs
        )
        coordinator.worldMapViewport = WorldMapViewport(centerGridX: 1000.5, centerGridY: 1000.5, tileSize: 100)
        coordinator.mergeMapBlock(.init(x: 1001, y: 1000, name: "OnlineEast", access: 13, waterHeight: 20, agents: 2))
        coordinator.mergeMapBlock(.init(x: 999, y: 1000, name: "OfflineWest", access: 254, waterHeight: 20, agents: 0))

        // While map is hidden, zero MapItemRequest packets are dispatched.
        coordinator.setMapOrRadarVisible(false)
        coordinator.requestVisibleMapItems(width: 400, height: 400)
        XCTAssertTrue(driver.mapItemRequests.isEmpty)

        // While backgrounded, zero MapItemRequest packets are dispatched.
        coordinator.setMapOrRadarVisible(true)
        coordinator.setForegroundActive(false)
        coordinator.requestVisibleMapItems(width: 400, height: 400)
        XCTAssertTrue(driver.mapItemRequests.isEmpty)

        // Foreground + visible: requests People only for online visible regions (1000,1000 and 1001,1000),
        // skipping OfflineWest (access 254) and skipping Adult Events (gated by .moderate).
        coordinator.setForegroundActive(true)
        coordinator.requestVisibleMapItems(width: 400, height: 400)
        let requestedHandles = Set(driver.mapItemRequests.map(\.regionHandle))
        let requestedTypes = Set(driver.mapItemRequests.map(\.itemType))
        XCTAssertEqual(requestedTypes, [MapSearchTeleportPolicy.mapItemTypeAgentLocations])
        XCTAssertTrue(requestedHandles.contains(MapSearchTeleportPolicy.regionHandle(gridX: 1000, gridY: 1000)))
        XCTAssertTrue(requestedHandles.contains(MapSearchTeleportPolicy.regionHandle(gridX: 1001, gridY: 1000)))
        XCTAssertFalse(requestedHandles.contains(MapSearchTeleportPolicy.regionHandle(gridX: 999, gridY: 1000)))

        // Disabling People stops future requests and hides markers immediately.
        let parcel = MapOverlayItem(
            category: .people,
            globalX: 1000 * 256 + 128,
            globalY: 1000 * 256 + 128,
            extra: 4
        )
        driver.mapItemsHandler?(MapSearchTeleportPolicy.mapItemTypeAgentLocations, [parcel])
        let bounds = coordinator.worldMapViewport.visibleGridBounds(width: 400, height: 400)
        XCTAssertEqual(coordinator.visibleMapOverlayItems(in: bounds).count, 1)

        coordinator.setOverlayCategory(.people, enabled: false)
        XCTAssertTrue(coordinator.visibleMapOverlayItems(in: bounds).isEmpty)
        driver.mapItemRequests.removeAll()
        coordinator.requestVisibleMapItems(width: 400, height: 400)
        XCTAssertTrue(driver.mapItemRequests.isEmpty)
    }

    func testMapItemOverlayTapSelectsItemAndResetForDisconnectClearsCache() {
        let suiteName = "NavigationCoordinatorOverlayTapTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Could not create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let driver = MockNavigationDriver()
        let prefs = MapOverlayLegendPreferences(defaults: defaults)
        prefs.setEnabled(true, for: .landForSale)

        let coordinator = NavigationCoordinator(
            driver: driver,
            overlayLegendPreferences: prefs
        )
        coordinator.worldMapViewport = WorldMapViewport(centerGridX: 1000.5, centerGridY: 1000.5, tileSize: 100)
        coordinator.mergeMapBlock(.init(x: 1000, y: 1000, name: "Ahern", access: 13, waterHeight: 20, agents: 5))

        let parcel = MapOverlayItem(
            category: .landForSale,
            globalX: 1000 * 256 + 128,
            globalY: 1000 * 256 + 128,
            extra: 512,
            extra2: 2000,
            name: "Mainland Corner"
        )
        driver.mapItemsHandler?(MapSearchTeleportPolicy.mapItemTypeLandForSale, [parcel])

        // Tap at viewport center (200, 200) hits the Land for Sale marker at (1000.5, 1000.5).
        coordinator.handleWorldMapTap(tapX: 200, tapY: 200, width: 400, height: 400)
        XCTAssertEqual(coordinator.selectedMapOverlayItem, parcel)
        if case .onlineRegion(let gx, let gy, let lx, let ly, let regionName, _, _) = coordinator.selectedMapTap {
            XCTAssertEqual(gx, 1000)
            XCTAssertEqual(gy, 1000)
            XCTAssertEqual(lx, 128, accuracy: 0.5)
            XCTAssertEqual(ly, 128, accuracy: 0.5)
            XCTAssertEqual(regionName, "Ahern")
        } else {
            XCTFail("Expected onlineRegion tap aligned to overlay item")
        }

        // Session reset clears cached overlay items and selected overlay callout.
        coordinator.resetForDisconnect()
        XCTAssertNil(coordinator.selectedMapOverlayItem)
        let bounds = coordinator.worldMapViewport.visibleGridBounds(width: 400, height: 400)
        XCTAssertTrue(coordinator.visibleMapOverlayItems(in: bounds).isEmpty)
    }

    // MARK: - Off-Main ImageIO Decoding, CachedImage Benchmark & Revision Coalescing

    private static let valid4x4PNGData = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x04,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x26, 0x93, 0x09,
        0x29, 0x00, 0x00, 0x00, 0x10, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x50, 0x48, 0x58, 0x00,
        0x47, 0x0C, 0xC4, 0x71, 0x00, 0xCC, 0x43, 0x12,
        0x01, 0xB0, 0xB4, 0x9C, 0xD7, 0x00, 0x00, 0x00,
        0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60,
        0x82,
    ])

    func testMapTileLoaderOffMainDecodeAndGestureBenchmark256Tiles() async throws {
        final class Counter: @unchecked Sendable {
            var value = 0
        }

        let decodeRecorder = DecodeThreadRecorder()
        let pngData = Self.valid4x4PNGData
        let loader = MapTileLoader(maxEntries: 256, maxConcurrentFetches: 6) { _ in
            pngData
        }
        loader.onImageDecode = { isMainThread in
            decodeRecorder.record(isMainThread: isMainThread)
        }

        let server = "https://tiles.mygrid.example/maps/"
        var coords: [(x: Int, y: Int)] = []
        coords.reserveCapacity(256)
        for dx in 0 ..< 16 {
            for dy in 0 ..< 16 {
                coords.append((x: 1000 + dx, y: 1000 + dy))
            }
        }

        loader.syncVisibleTiles(
            coordinates: coords,
            center: (x: 1008.0, y: 1008.0),
            mapServerURL: server
        )
        await waitUntilIdle(loader)
        XCTAssertEqual(loader.cachedCount, 256)

        #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
            let initialCounts = decodeRecorder.snapshot()
            XCTAssertEqual(initialCounts.total, 256)
            XCTAssertEqual(initialCounts.onMainThread, 0)

            let firstImage = try XCTUnwrap(
                loader.cachedImage(x: 1000, y: 1000, mapServerURL: server)
            )
            let lastImage = try XCTUnwrap(
                loader.cachedImage(x: 1015, y: 1015, mapServerURL: server)
            )

            // Baseline: synchronous main-thread PlatformImage(data:) decoding over 256 tiles.
            let baselineStart = ContinuousClock.now
            var baselineDecoded = 0
            for _ in 0 ..< 256 {
                if PlatformImage(data: pngData) != nil {
                    baselineDecoded += 1
                }
            }
            let baselineDuration = baselineStart.duration(to: .now)
            XCTAssertEqual(baselineDecoded, 256)

            // Post-fix: 120 simulated pan/zoom gesture frames over 256 cached tiles
            // must perform zero decodes, zero spurious observation invalidations, and
            // average under 1 ms per frame.
            let invalidations = Counter()
            withObservationTracking {
                _ = loader.revision
            } onChange: {
                invalidations.value += 1
            }

            let frameCount = 120
            let lookupStart = ContinuousClock.now
            var hitCount = 0
            for _ in 0 ..< frameCount {
                for coord in coords {
                    if loader.cachedImage(x: coord.x, y: coord.y, mapServerURL: server) != nil {
                        hitCount += 1
                    }
                }
            }
            let lookupDuration = lookupStart.duration(to: .now)
            let totalLookupMs = Double(lookupDuration.components.seconds) * 1000.0
                + Double(lookupDuration.components.attoseconds) / 1e15
            let averageFrameMs = totalLookupMs / Double(frameCount)
            let baselineMs = Double(baselineDuration.components.seconds) * 1000.0
                + Double(baselineDuration.components.attoseconds) / 1e15

            XCTAssertEqual(hitCount, frameCount * 256)
            XCTAssertEqual(invalidations.value, 0)

            let afterCounts = decodeRecorder.snapshot()
            XCTAssertEqual(afterCounts.total, 256)
            XCTAssertEqual(afterCounts.onMainThread, 0)

            // Repeat lookups return the exact cached PlatformImage instance without re-decoding.
            XCTAssertTrue(loader.cachedImage(x: 1000, y: 1000, mapServerURL: server) === firstImage)
            XCTAssertTrue(loader.cachedImage(x: 1015, y: 1015, mapServerURL: server) === lastImage)
            XCTAssertLessThan(averageFrameMs, 1.0, "Expected <1ms/frame cachedImage lookup (got \(averageFrameMs)ms vs baseline \(baselineMs)ms)")
        #endif

        // Non-decodable raw bytes keep cachedData and cachedCount intact while cachedImage returns nil.
        let nonDecodableLoader = MapTileLoader(maxEntries: 4) { _ in
            Data([0x89, 0x50, 0x4E, 0x47])
        }
        let nonDecodableTask = nonDecodableLoader.requestTile(x: 1000, y: 1000, mapServerURL: server)
        await nonDecodableTask?.value
        XCTAssertEqual(nonDecodableLoader.cachedCount, 1)
        XCTAssertEqual(
            nonDecodableLoader.cachedData(x: 1000, y: 1000, mapServerURL: server),
            Data([0x89, 0x50, 0x4E, 0x47])
        )
        #if canImport(UIKit) || canImport(AppKit)
            XCTAssertNil(nonDecodableLoader.cachedImage(x: 1000, y: 1000, mapServerURL: server))
        #endif
    }

    func testMapTileLoaderEvictsDecodedImagesInLockstepOnLRUAndClearAndPolicyChange() async {
        let pngData = Self.valid4x4PNGData
        let loader = MapTileLoader(maxEntries: 2) { _ in pngData }
        let server = "https://tiles.mygrid.example/maps/"

        await loader.requestTile(x: 1000, y: 1000, mapServerURL: server)?.value
        await loader.requestTile(x: 1001, y: 1000, mapServerURL: server)?.value
        XCTAssertEqual(loader.cachedCount, 2)
        // Touch (1000, 1000) so (1001, 1000) becomes LRU eldest.
        XCTAssertNotNil(loader.cachedData(x: 1000, y: 1000, mapServerURL: server))

        await loader.requestTile(x: 1002, y: 1000, mapServerURL: server)?.value
        XCTAssertEqual(loader.cachedCount, 2)
        XCTAssertNil(loader.cachedData(x: 1001, y: 1000, mapServerURL: server))
        #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
            XCTAssertNotNil(loader.cachedImage(x: 1000, y: 1000, mapServerURL: server))
            XCTAssertNil(loader.cachedImage(x: 1001, y: 1000, mapServerURL: server))
            XCTAssertNotNil(loader.cachedImage(x: 1002, y: 1000, mapServerURL: server))
        #endif

        let revisionBeforeClear = loader.revision
        loader.clear()
        XCTAssertEqual(loader.cachedCount, 0)
        XCTAssertEqual(loader.revision, revisionBeforeClear + 1)
        #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
            XCTAssertNil(loader.cachedImage(x: 1000, y: 1000, mapServerURL: server))
        #endif

        await loader.requestTile(x: 1000, y: 1000, mapServerURL: server)?.value
        XCTAssertEqual(loader.cachedCount, 1)
        let revisionBeforePolicy = loader.revision
        loader.updateEndpointSecurityPolicy(.allowLocalTesting)
        XCTAssertEqual(loader.cachedCount, 0)
        XCTAssertEqual(loader.revision, revisionBeforePolicy + 1)
        #if canImport(ImageIO) && (canImport(UIKit) || canImport(AppKit))
            XCTAssertNil(loader.cachedImage(x: 1000, y: 1000, mapServerURL: server))
        #endif
    }

    func testMapTileLoaderCoalescesConcurrentBurstRevisionsAndFlushesSingleTileImmediately() async {
        let pngData = Self.valid4x4PNGData
        let server = "https://tiles.mygrid.example/maps/"

        // Single-tile fetch flushes revision immediately without waiting for the 16 ms window.
        let singleLoader = MapTileLoader(maxEntries: 8) { _ in pngData }
        XCTAssertEqual(singleLoader.revision, 0)
        await singleLoader.requestTile(x: 1000, y: 1000, mapServerURL: server)?.value
        XCTAssertEqual(singleLoader.revision, 1)

        // Concurrent burst of 6 arriving tiles coalesces into a single revision increment.
        let gate = GatedTileFetcher()
        let burstLoader = MapTileLoader(maxEntries: 16, maxConcurrentFetches: 6) { url in
            try await gate.fetch(url)
        }
        let burstCoords = (0 ..< 6).map { (x: 1000 + $0, y: 1000) }
        burstLoader.syncVisibleTiles(
            coordinates: burstCoords,
            center: (x: 1002.5, y: 1000.5),
            mapServerURL: server
        )
        await gate.waitForActiveCount(6)
        let revisionBeforeBurst = burstLoader.revision

        await gate.releaseAll()
        await waitUntilIdle(burstLoader)

        XCTAssertEqual(burstLoader.cachedCount, 6)
        XCTAssertEqual(burstLoader.revision - revisionBeforeBurst, 1)
    }
}

private final class DecodeThreadRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0
    private var onMainThread = 0

    func record(isMainThread: Bool) {
        lock.lock()
        total += 1
        if isMainThread {
            onMainThread += 1
        }
        lock.unlock()
    }

    func snapshot() -> (total: Int, onMainThread: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (total, onMainThread)
    }
}

private actor TileFetchMetricsRecorder {
    private let delayNanoseconds: UInt64
    private let shouldFail: (@Sendable (URL) -> Bool)?
    private(set) var requestedURLs: [URL] = []
    private(set) var activeCount: Int = 0
    private(set) var peakConcurrent: Int = 0

    var totalRequests: Int { requestedURLs.count }

    init(delayNanoseconds: UInt64, shouldFail: (@Sendable (URL) -> Bool)? = nil) {
        self.delayNanoseconds = delayNanoseconds
        self.shouldFail = shouldFail
    }

    func fetch(_ url: URL) async throws -> Data {
        requestedURLs.append(url)
        activeCount += 1
        if activeCount > peakConcurrent {
            peakConcurrent = activeCount
        }
        defer { activeCount -= 1 }
        if delayNanoseconds > 0 {
            try await Task.sleep(for: .nanoseconds(delayNanoseconds))
        }
        try Task.checkCancellation()
        if shouldFail?(url) == true {
            throw URLError(.badServerResponse)
        }
        return Data([0x89, 0x50, 0x4E, 0x47])
    }
}

private actor GatedTileFetcher {
    // Continuations and cancellation are keyed by a per-fetch token, not the
    // tile key: a key cancelled by pause/pan must be fetchable again on the
    // next sync (cancellation is not negative-cached). cancelledKeys stays a
    // historical record for assertions only.
    private var continuations: [UUID: CheckedContinuation<Data, Error>] = [:]
    private var cancelledTokens: Set<UUID> = []
    private(set) var cancelledKeys: Set<String> = []

    func fetch(_ url: URL) async throws -> Data {
        let key = url.absoluteString
        let token = UUID()
        return try await withTaskCancellationHandler {
            try await self.suspend(key: key, token: token)
        } onCancel: {
            Task {
                await self.cancel(key: key, token: token)
            }
        }
    }

    private func suspend(key: String, token: UUID) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            if Task.isCancelled || cancelledTokens.contains(token) {
                cancelledTokens.insert(token)
                cancelledKeys.insert(key)
                continuation.resume(throwing: CancellationError())
            } else {
                continuations[token] = continuation
            }
        }
    }

    private func cancel(key: String, token: UUID) {
        cancelledTokens.insert(token)
        cancelledKeys.insert(key)
        if let continuation = continuations.removeValue(forKey: token) {
            continuation.resume(throwing: CancellationError())
        }
    }

    func waitForActiveCount(_ target: Int, timeoutNanoseconds: UInt64 = 2_000_000_000) async {
        let step: UInt64 = 5_000_000
        var elapsed: UInt64 = 0
        while continuations.count < target && elapsed < timeoutNanoseconds {
            try? await Task.sleep(for: .nanoseconds(step))
            elapsed += step
        }
    }

    func releaseAll() {
        let pending = continuations
        continuations.removeAll()
        for continuation in pending.values {
            continuation.resume(returning: Data([0x89, 0x50, 0x4E, 0x47]))
        }
    }
}
