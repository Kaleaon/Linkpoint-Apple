// Mirror cycle 454 (STAGED) — XCTest for PoseRiggedUnifyPolicy.
// Android PR #112 ea17f1bc; Apple proof pending, UNVERIFIED-ON-APPLE.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PoseRiggedUnifyPolicyTests: XCTestCase {
    typealias P = PoseRiggedUnifyPolicy

    func testSelfPoserDirtyOnlyOnChangeAndSelfOnly() {
        var store = P.SelfPoserOverrides()
        let head = ["mHead": PoserQuat(x: 0.1, y: 0, z: 0, w: 0.99)]
        XCTAssertEqual(store.set(head, trackedAvatarIds: [50, 51]), [50, 51])
        XCTAssertEqual(store.set(head, trackedAvatarIds: [50, 51]), [])
        XCTAssertEqual(store.overrides(isSelf: true), head)
        XCTAssertTrue(store.overrides(isSelf: false).isEmpty)
        XCTAssertEqual(store.set([:], trackedAvatarIds: [50]), [50])
    }

    func testAnimeshMeshOnly() {
        XCTAssertTrue(P.tracksAnimesh(sculpt: .mesh))
        XCTAssertFalse(P.tracksAnimesh(sculpt: .other))
        XCTAssertFalse(P.tracksAnimesh(sculpt: .none))
    }

    func testRiggedBuildAttachmentVsAnimesh() {
        let att = P.riggedBuild(objectLocalId: 9, objectScaleZ: 1,
                                ownerAvatarLocalId: 50, ownerScaleZ: 1.8, selfLocalId: 50,
                                isSelfAttachment: true, attachmentPointName: "Chest",
                                useGpu: true, jointCount: 90,
                                progressiveStreaming: true, distance: 200)
        XCTAssertFalse(att.isAnimesh); XCTAssertEqual(att.poseOwnerId, 50)
        XCTAssertEqual(att.fallbackScaleZ, 1.8); XCTAssertEqual(att.boneCount, 90)
        XCTAssertTrue(att.isRiggedAttachment && att.isBodyAttachment)
        XCTAssertTrue(att.isSelfAttachment); XCTAssertEqual(att.attachmentPointName, "Chest")
        XCTAssertTrue(att.prioritize) // owner is self
        let ani = P.riggedBuild(objectLocalId: 80, objectScaleZ: 2,
                                ownerAvatarLocalId: nil, ownerScaleZ: nil, selfLocalId: 50,
                                isSelfAttachment: true, attachmentPointName: "Chest",
                                useGpu: false, jointCount: 90,
                                progressiveStreaming: true, distance: 48)
        XCTAssertTrue(ani.isAnimesh); XCTAssertEqual(ani.poseOwnerId, 80)
        XCTAssertEqual(ani.boneCount, 0); XCTAssertFalse(ani.isSelfAttachment)
        XCTAssertNil(ani.attachmentPointName); XCTAssertFalse(ani.prioritize)
    }

    func testFallbackScaleClampAnimeshOnly() {
        XCTAssertEqual(P.fallbackPoseScaleZ(isAnimesh: true, scaleZ: 0.1), 0.5)
        XCTAssertEqual(P.fallbackPoseScaleZ(isAnimesh: true, scaleZ: 9), 3)
        XCTAssertEqual(P.fallbackPoseScaleZ(isAnimesh: false, scaleZ: 9), 9)
    }

    func testReskinDecisionOrder() {
        func r(skin: Bool = true, ani: Bool = false, state: Bool = true,
               jelly: Bool = false, applied: Int64 = 1, rev: Int64 = 2,
               gpu: Bool = true, df: Int = 3, wf: Int = 3) -> P.Reskin {
            P.reskin(hasSkin: skin, isAnimesh: ani, hasState: state,
                     jellyDolled: jelly, appliedPoseRevision: applied,
                     poseRevision: rev, isGpuSkinned: gpu,
                     decodedFaceCount: df, drawnFaceCount: wf)
        }
        XCTAssertEqual(r(skin: false), .skipNoSkin)
        XCTAssertEqual(r(state: false), .skipNoState)
        XCTAssertEqual(r(jelly: true), .skipJellyDolled)
        XCTAssertEqual(r(ani: true, jelly: true), .uploadBonePalette)
        XCTAssertEqual(r(applied: 2), .skipRevisionCurrent)
        XCTAssertEqual(r(gpu: false, df: 2), .skipFaceCountMismatch)
        XCTAssertEqual(r(gpu: false), .reskinCpuFaces)
    }

    func testDistanceGateInclusive() {
        XCTAssertTrue(P.withinReskinDistance(dx: 48, dy: 0, dz: 0,
                                             isGpuSkinned: false, maxSkinDistance: 48, maxGpuSkinDistance: 96))
        XCTAssertFalse(P.withinReskinDistance(dx: 49, dy: 0, dz: 0,
                                              isGpuSkinned: false, maxSkinDistance: 48, maxGpuSkinDistance: 96))
        XCTAssertTrue(P.withinReskinDistance(dx: 49, dy: 0, dz: 0,
                                             isGpuSkinned: true, maxSkinDistance: 48, maxGpuSkinDistance: 96))
    }

    func testAvatarPoserStateEulerToQuaternionAndPresets() {
        let identity = PoserQuat.fromEulerDegrees(pitch: 0, yaw: 0, roll: 0)
        XCTAssertEqual(identity.x, 0, accuracy: 1e-5)
        XCTAssertEqual(identity.y, 0, accuracy: 1e-5)
        XCTAssertEqual(identity.z, 0, accuracy: 1e-5)
        XCTAssertEqual(identity.w, 1, accuracy: 1e-5)

        var state = AvatarPoserState()
        XCTAssertTrue(state.toQuaternionMap().isEmpty)

        // Setting a non-zero rotation auto-enables the poser.
        state.setRotation(PoserEulerDegrees(pitch: 25, yaw: -15, roll: 10), for: "mHead")
        XCTAssertTrue(state.enabled)
        XCTAssertEqual(state.activeJointCount, 1)
        XCTAssertEqual(state.toQuaternionMap().count, 1)

        // Disabling returns an empty quaternion map while preserving sliders.
        state.enabled = false
        XCTAssertTrue(state.toQuaternionMap().isEmpty)
        XCTAssertEqual(state.activeJointCount, 1)

        // Built-in preset populates joints and enables poser.
        if let wave = PoserPreset.builtIn.first(where: { $0.id == "wave" }) {
            state.applyPreset(wave)
            XCTAssertTrue(state.enabled)
            XCTAssertEqual(state.activeJointCount, wave.rotations.count)
        } else {
            XCTFail("Expected built-in wave preset")
        }

        state.resetJoint("mHead")
        XCTAssertEqual(state.rotation(for: "mHead"), .zero)

        state.resetAll()
        XCTAssertEqual(state.activeJointCount, 0)
        XCTAssertTrue(state.toQuaternionMap().isEmpty)
    }

    #if !canImport(LinkpointCore)
        @MainActor
        func testAvatarPoseCoordinatorSelfPoserOverridesAndAnimesh() {
            let coordinator = AvatarPoseCoordinator()
            _ = coordinator.state(for: 50)
            _ = coordinator.state(for: 51)
            XCTAssertEqual(Set(coordinator.trackedAvatarIds), Set([50, 51]))

            let head = ["mHead": PoserQuat.fromEulerDegrees(pitch: 20, yaw: 0, roll: 0)]
            coordinator.selfPoserOverrides = head
            XCTAssertTrue(coordinator.state(for: 50).overridesDirty)
            XCTAssertTrue(coordinator.state(for: 51).overridesDirty)
            XCTAssertEqual(coordinator.poserOverrides(isSelf: true), head)
            XCTAssertTrue(coordinator.poserOverrides(isSelf: false).isEmpty)

            // Same map is a no-op: clear the dirty flags, re-assign,
            // and nothing is dirtied again.
            coordinator.notePoseStepped(localId: 50, phaseSeconds: 0)
            coordinator.notePoseStepped(localId: 51, phaseSeconds: 0)
            coordinator.selfPoserOverrides = head
            XCTAssertFalse(coordinator.state(for: 50).overridesDirty)
            XCTAssertFalse(coordinator.state(for: 51).overridesDirty)

            // Mesh-only Animesh tracking.
            XCTAssertFalse(coordinator.trackAnimesh(localId: 80, sculptKind: .other))
            XCTAssertTrue(coordinator.trackAnimesh(localId: 80, sculptKind: .mesh))
            XCTAssertNotNil(coordinator.animeshState(for: 80))

            // RenderingSettingsStore forwards poser updates into AvatarPoseCoordinator.
            let store = RenderingSettingsStore()
            var received: [String: PoserQuat] = [:]
            store.onSelfPoserOverridesChanged = { received = $0 }

            var poser = AvatarPoserState()
            poser.setRotation(PoserEulerDegrees(pitch: 15, yaw: 10, roll: 0), for: "mHead")
            store.updateAvatarPoserState(poser)
            XCTAssertEqual(store.avatarPoseCoordinator.selfPoserOverrides.count, 1)
            XCTAssertEqual(received.count, 1)

            store.resetForLogout()
            XCTAssertTrue(store.avatarPoseCoordinator.selfPoserOverrides.isEmpty)
            XCTAssertFalse(store.avatarPoserState.enabled)
        }
    #endif
}

// Session 1751 Pose Stand (Android e3a4ba89 port).
final class PoseStandControllerTests: XCTestCase {
    func testActivatePausesAoAndStopsNonStandAnims() {
        let controller = PoseStandController()
        let existing = UUID(uuidString:
            "2408fe9e-df1d-1d7d-f4ff-1384fa7b350f")!
        let second = UUID(uuidString:
            "15468e00-3400-bb66-cecc-646d7c14458e")!
        let nullUuid = UUID(uuidString:
            "00000000-0000-0000-0000-000000000000")!
        let tx = controller.activate(
            stance: .tPose,
            currentAoEnabled: true,
            activeAvatarAnimations: [
                existing, second, existing, nullUuid,
            ],
            connected: true
        )
        XCTAssertTrue(tx.state.active)
        XCTAssertEqual(tx.state.selectedStance, .tPose)
        XCTAssertEqual(tx.state.rememberedAoEnabled, true)
        XCTAssertTrue(tx.state.aoPausedByStand)
        XCTAssertEqual(tx.aoEnabledChange, false)
        XCTAssertNil(tx.localPreviewAnimationId)
        XCTAssertTrue(tx.clearLocalPreview)
        XCTAssertEqual(tx.animationUpdates, [
            PoseStandAnimationUpdate(
                animationId: existing, start: false
            ),
            PoseStandAnimationUpdate(
                animationId: second, start: false
            ),
            PoseStandAnimationUpdate(
                animationId: PoseStandStance.tPose.animationId,
                start: true
            ),
        ])
    }

    func testDeactivateStopsAndRestoresAo() {
        let controller = PoseStandController()
        controller.activate(
            stance: .armsDownward,
            currentAoEnabled: true, connected: true
        )
        let tx = controller.deactivate(connected: true)
        XCTAssertFalse(tx.state.active)
        XCTAssertFalse(tx.state.aoPausedByStand)
        XCTAssertNil(tx.state.rememberedAoEnabled)
        XCTAssertEqual(tx.aoEnabledChange, true)
        XCTAssertTrue(tx.clearLocalPreview)
        XCTAssertEqual(tx.animationUpdates, [
            PoseStandAnimationUpdate(
                animationId: PoseStandStance
                    .armsDownward.animationId,
                start: false
            ),
        ])
    }

    func testOfflineActivatePreviewsLocally() {
        let controller = PoseStandController()
        let tx = controller.activate(
            stance: .neutralStand,
            currentAoEnabled: false, connected: false
        )
        XCTAssertTrue(tx.state.active)
        XCTAssertTrue(tx.animationUpdates.isEmpty)
        XCTAssertNil(tx.aoEnabledChange)
        XCTAssertEqual(tx.localPreviewAnimationId,
                       PoseStandStance.neutralStand.animationId)
        XCTAssertFalse(tx.clearLocalPreview)
        let off = controller.onDisconnected()
        XCTAssertFalse(off.state.active)
        XCTAssertTrue(off.animationUpdates.isEmpty)
        XCTAssertTrue(off.clearLocalPreview)
    }

    func testSelectStanceSwapsWhileActive() {
        let controller = PoseStandController()
        let idle = controller.selectStance(.armsUpward)
        XCTAssertTrue(idle.animationUpdates.isEmpty)
        XCTAssertEqual(idle.state.selectedStance,
                       .armsUpward)
        controller.activate(
            currentAoEnabled: false, connected: true
        )
        let tx = controller.selectStance(
            .neutralSit, connected: true
        )
        XCTAssertEqual(tx.animationUpdates, [
            PoseStandAnimationUpdate(
                animationId: PoseStandStance
                    .armsUpward.animationId,
                start: false
            ),
            PoseStandAnimationUpdate(
                animationId: PoseStandStance
                    .neutralSit.animationId,
                start: true
            ),
        ])
        let same = controller.selectStance(
            .neutralSit, connected: true
        )
        XCTAssertTrue(same.animationUpdates.isEmpty)
    }

    func testAutoStandOpenCloseCycle() {
        let controller = PoseStandController(
            initialAutoStand: true
        )
        let opened = controller.onBodyShapeStudioOpened(
            currentAoEnabled: true, connected: true
        )
        XCTAssertTrue(opened.state.active)
        XCTAssertTrue(opened.state.autoStandActivated)
        let closed = controller.onBodyShapeStudioClosed(
            connected: true
        )
        XCTAssertFalse(closed.state.active)
        XCTAssertEqual(closed.aoEnabledChange, true)
    }

    func testManualStandSurvivesStudioClose() {
        let controller = PoseStandController(
            initialAutoStand: true
        )
        controller.activate(
            currentAoEnabled: false, connected: true
        )
        let tx = controller.onBodyShapeStudioClosed(
            connected: true
        )
        XCTAssertTrue(tx.state.active)
        XCTAssertTrue(tx.animationUpdates.isEmpty)
    }

    func testManualAoChangeClearsSnapshot() {
        let controller = PoseStandController()
        controller.activate(
            currentAoEnabled: true, connected: true
        )
        controller.onManualAoChanged(false)
        let tx = controller.deactivate(connected: true)
        XCTAssertNil(tx.aoEnabledChange)
    }

    func testStanceCatalogFromId() {
        XCTAssertEqual(PoseStandStance.allCases.count, 7)
        XCTAssertEqual(
            PoseStandStance.fromId("arms_forward"),
            .armsForward
        )
        XCTAssertEqual(
            PoseStandStance.fromId("bogus"), .tPose
        )
        XCTAssertEqual(
            PoseStandStance.fromId(nil), .tPose
        )
        XCTAssertEqual(
            PoseStandStance.tPose.firestormKey,
            "PS_T_Pose"
        )
    }
}

final class PoseStandPreferencesLabelsTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "pose-stand-c909-"
            + UUID().uuidString
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(
            forName: suiteName
        )
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testLoadDefaultsWhenNothingStored() {
        let store = PoseStandPreferencesStore(
            defaults: defaults
        )
        XCTAssertEqual(
            store.load(), PoseStandPreferences()
        )
        XCTAssertEqual(
            store.load().selectedStance, .tPose
        )
        XCTAssertFalse(store.load().autoStand)
    }

    func testSaveLoadRoundTrip() {
        let store = PoseStandPreferencesStore(
            defaults: defaults
        )
        store.save(PoseStandPreferences(
            autoStand: true,
            selectedStance: .armsForward
        ))
        XCTAssertEqual(
            store.load(),
            PoseStandPreferences(
                autoStand: true,
                selectedStance: .armsForward
            )
        )
        XCTAssertEqual(
            defaults.string(
                forKey: PoseStandPreferencesStore
                    .selectedStanceKey
            ),
            "arms_forward"
        )
    }

    func testUnknownStoredStanceFallsBackToTPose() {
        defaults.set(
            "bogus_stance",
            forKey: PoseStandPreferencesStore
                .selectedStanceKey
        )
        let store = PoseStandPreferencesStore(
            defaults: defaults
        )
        XCTAssertEqual(
            store.load().selectedStance, .tPose
        )
    }

    func testMakeControllerSeedsFromPreferences() {
        let store = PoseStandPreferencesStore(
            defaults: defaults
        )
        store.saveAutoStand(true)
        store.saveSelectedStance(.neutralSit)
        let controller = store.makeController()
        XCTAssertEqual(
            controller.state.selectedStance, .neutralSit
        )
        XCTAssertTrue(
            controller.state.autoStandOnShapeStudio
        )
        XCTAssertFalse(controller.state.active)
    }

    func testSaveStatePersistsDurableFieldsOnly() {
        let store = PoseStandPreferencesStore(
            defaults: defaults
        )
        var state = PoseStandState()
        state.active = true
        state.selectedStance = .armsUpward
        state.autoStandOnShapeStudio = true
        store.save(state: state)
        XCTAssertEqual(
            store.load(),
            PoseStandPreferences(
                autoStand: true,
                selectedStance: .armsUpward
            )
        )
    }

    func testLabelsEnglishDefaultsAndKeys() {
        let labels = PoseStandLabels()
        XCTAssertEqual(labels.title, "Pose Stand")
        XCTAssertEqual(labels.on, "Pose Stand: On")
        XCTAssertEqual(labels.off, "Pose Stand: Off")
        XCTAssertEqual(labels.aoPaused, "AO Paused")
        XCTAssertEqual(labels.autoStand, "Auto-Stand")
        XCTAssertEqual(
            labels.hudAoHint(hudName: "My AO"),
            "Scripted HUD AO (My AO) may override "
                + "Pose Stand until paused."
        )
        XCTAssertEqual(PoseStandLabels.keys.count, 13)
        XCTAssertEqual(
            Set(PoseStandLabels.keys).count, 13
        )
        XCTAssertEqual(
            labels.stanceLabel(.armsDownward),
            "Arms Down"
        )
        XCTAssertEqual(
            labels.stanceLabel(.neutralStand), "Stand"
        )
    }

    func testLabelsDegradePerField() {
        let labels = PoseStandLabels(lookup: { key in
            switch key {
            case "world_pose_stand_title": return "  "
            case "world_pose_stand_on": return key
            case "world_pose_stand_off":
                return "Pose Stand: Aus"
            case "world_pose_stand_hud_ao_hint":
                return "HUD %1$s blockiert."
            default: return nil
            }
        })
        XCTAssertEqual(labels.title, "Pose Stand")
        XCTAssertEqual(labels.on, "Pose Stand: On")
        XCTAssertEqual(labels.off, "Pose Stand: Aus")
        XCTAssertEqual(
            labels.hudAoHint(hudName: "AO"),
            "HUD AO blockiert."
        )
        let broken = PoseStandLabels(lookup: { _ in
            "no placeholder here"
        })
        XCTAssertEqual(
            broken.hudAoHint(hudName: "AO"),
            "Scripted HUD AO (AO) may override "
                + "Pose Stand until paused."
        )
    }
}

final class PoseStandCatalogLabelsTests: XCTestCase {
    func testTypedKeysMatchLabelKeys() {
        let typed = [
            L10n.World.poseStandTitle, L10n.World.poseStandOn,
            L10n.World.poseStandOff,
            L10n.World.poseStandAoPaused,
            L10n.World.poseStandAutoStand,
            L10n.World.poseStandHudAoHint,
            L10n.World.poseStandStanceTPose,
            L10n.World.poseStandStanceArmsDownward,
            L10n.World.poseStandStanceArmsForward,
            L10n.World.poseStandStanceArmsStraight,
            L10n.World.poseStandStanceArmsUpward,
            L10n.World.poseStandStanceNeutralStand,
            L10n.World.poseStandStanceNeutralSit,
        ]
        XCTAssertEqual(
            Set(typed.map(\.rawValue)),
            Set(PoseStandLabels.keys)
        )
        for key in typed {
            XCTAssertTrue(
                L10n.World.allKeys.contains(key),
                key.rawValue
            )
        }
    }

    func testStanceLabelsOverrideAndDegrade() {
        let labels = PoseStandLabels(lookup: { key in
            switch key {
            case "world_pose_stand_stance_arms_downward":
                return "Arme runter"
            case "world_pose_stand_stance_neutral_sit":
                return key
            default: return nil
            }
        })
        XCTAssertEqual(
            labels.stanceLabel(.armsDownward),
            "Arme runter"
        )
        XCTAssertEqual(labels.stanceLabel(.neutralSit), "Sit")
        XCTAssertEqual(labels.stanceLabel(.tPose), "T-Pose")
        XCTAssertEqual(
            PoseStandLabels.english.stanceLabel(.neutralStand),
            "Stand"
        )
    }

    func testCatalogHintTemplateFormPassesGuard() {
        let labels = PoseStandLabels(lookup: { key in
            key == "world_pose_stand_hud_ao_hint"
                ? "Scripted HUD AO (%@) may override "
                + "Pose Stand until paused."
                : nil
        })
        XCTAssertEqual(
            labels.hudAoHint(hudName: "My AO"),
            "Scripted HUD AO (My AO) may override "
                + "Pose Stand until paused."
        )
    }
}

final class PoseStandPresetBridgeTests: XCTestCase {
    func testEveryStanceMapsToExactPreset() {
        for stance in PoseStandStance.allCases {
            let preset = stance.preset
            XCTAssertNotNil(preset, stance.rawValue)
            XCTAssertEqual(preset?.assetId,
                           stance.animationId)
            XCTAssertEqual(preset?.firestormKey,
                           stance.firestormKey)
            XCTAssertEqual(preset?.stance, stance)
        }
    }

    func testFourPresetsHaveNoAndroidStance() {
        let unmapped = ClientAoPoseStandPreset.catalog
            .filter { $0.stance == nil }
            .map(\.firestormKey)
        XCTAssertEqual(unmapped, [
            "PS_Arms_downward_Legs_together",
            "PS_Arms_forward_Legs_together",
            "PS_Arms_straight_sitting",
            "PS_Arms_upward_Legs_together",
        ])
        XCTAssertEqual(
            ClientAoPoseStandPreset.catalog.count, 11
        )
    }
}

final class PoseStandSheetReconcile910Tests: XCTestCase {
    func testSheetOwnersReplaceNeverStack() {
        let swap = PoseStandSheetReconcile910.mountPlan(
            current: .legacyClientAoPreset,
            requested: .poseStand
        )
        XCTAssertEqual(swap.owner, .poseStand)
        XCTAssertTrue(swap.replacesExisting)
        let same = PoseStandSheetReconcile910.mountPlan(
            current: .poseStand, requested: .poseStand
        )
        XCTAssertFalse(same.replacesExisting)
        let dismiss = PoseStandSheetReconcile910.mountPlan(
            current: .poseStand, requested: .none
        )
        XCTAssertFalse(dismiss.replacesExisting)
    }

    func testBothSheetsRouteThroughControllerAndDismissalKeepsStand() {
        for owner in [PoseStandSheetOwner910.poseStand,
                      .legacyClientAoPreset] {
            let plan = PoseStandSheetReconcile910.mountPlan(
                current: .none, requested: owner
            )
            XCTAssertTrue(plan.routesThroughController)
            XCTAssertFalse(plan.dismissalDeactivatesStand)
        }
        XCTAssertEqual(
            PoseStandSheetReconcile910
                .minimumTouchTargetPoints, 44
        )
    }

    func testActivatePausesAoBeforeAnimations() {
        let controller = PoseStandController()
        let other = UUID()
        let transition = controller.activate(
            currentAoEnabled: true,
            activeAvatarAnimations: [other, other],
            connected: true
        )
        XCTAssertEqual(
            PoseStandSheetReconcile910.effects(for: transition),
            [.setAoEnabled(false),
             .animation(id: other, start: false),
             .animation(
                 id: PoseStandStance.tPose.animationId,
                 start: true
             ),
             .clearLocalPreview,
             .persistPreferences]
        )
    }

    func testDeactivateStopsStanceBeforeRestoringAo() {
        let controller = PoseStandController()
        _ = controller.activate(
            currentAoEnabled: true, connected: true
        )
        let transition = controller.deactivate(connected: true)
        XCTAssertEqual(
            PoseStandSheetReconcile910.effects(for: transition),
            [.animation(
                id: PoseStandStance.tPose.animationId,
                start: false
            ),
            .setAoEnabled(true),
            .clearLocalPreview,
            .persistPreferences]
        )
    }

    func testOfflineActivatePreviewsWithoutPackets() {
        let controller = PoseStandController()
        let transition = controller.activate(
            stance: .neutralSit,
            currentAoEnabled: false,
            connected: false
        )
        XCTAssertEqual(
            PoseStandSheetReconcile910.effects(for: transition),
            [.localPreview(
                id: PoseStandStance.neutralSit.animationId
            ),
            .persistPreferences]
        )
    }

    func testDispatcherDropsStaleAndDuplicatePlans() {
        var dispatcher = PoseStandDispatcher910()
        let plan = PoseStandDispatchPlan910(
            sequence: 2, effects: [.persistPreferences]
        )
        XCTAssertEqual(
            dispatcher.submit(plan, sceneActive: true),
            [.persistPreferences]
        )
        XCTAssertTrue(
            dispatcher.submit(plan, sceneActive: true).isEmpty
        )
        XCTAssertTrue(dispatcher.submit(
            PoseStandDispatchPlan910(
                sequence: 1, effects: [.clearLocalPreview]
            ),
            sceneActive: true
        ).isEmpty)
    }

    func testBackgroundDefersAndCoalescesToLatest() {
        var dispatcher = PoseStandDispatcher910()
        XCTAssertTrue(dispatcher.submit(
            PoseStandDispatchPlan910(
                sequence: 1, effects: [.clearLocalPreview]
            ),
            sceneActive: false
        ).isEmpty)
        XCTAssertTrue(dispatcher.submit(
            PoseStandDispatchPlan910(
                sequence: 2, effects: [.persistPreferences]
            ),
            sceneActive: false
        ).isEmpty)
        XCTAssertEqual(dispatcher.flushOnForeground(),
                       [.persistPreferences])
        XCTAssertTrue(dispatcher.flushOnForeground().isEmpty)
    }

    func testForegroundSubmitSupersedesPending() {
        var dispatcher = PoseStandDispatcher910()
        _ = dispatcher.submit(
            PoseStandDispatchPlan910(
                sequence: 1, effects: [.clearLocalPreview]
            ),
            sceneActive: false
        )
        XCTAssertEqual(dispatcher.submit(
            PoseStandDispatchPlan910(
                sequence: 2, effects: [.persistPreferences]
            ),
            sceneActive: true
        ), [.persistPreferences])
        XCTAssertTrue(dispatcher.flushOnForeground().isEmpty)
    }
}

final class PoseStandDispatchMount1756Tests: XCTestCase {
    func testActivateEffectsOrderThroughDispatcher() {
        let controller = PoseStandController()
        let transition = controller.activate(
            stance: .armsUpward, currentAoEnabled: true
        )
        var dispatcher = PoseStandDispatcher910()
        let effects = dispatcher.submit(
            PoseStandDispatchPlan910(
                sequence: 1,
                effects: PoseStandSheetReconcile910.effects(
                    for: transition
                )
            ),
            sceneActive: true
        )
        XCTAssertEqual(effects.first, .setAoEnabled(false))
        XCTAssertEqual(effects.last, .persistPreferences)
        XCTAssertTrue(effects.contains(
            .animation(
                id: PoseStandStance.armsUpward.animationId,
                start: true
            )
        ))
    }

    func testBackgroundDefersAndForegroundFlushesOnce() {
        let controller = PoseStandController()
        _ = controller.activate(
            stance: .tPose, currentAoEnabled: false
        )
        let transition = controller.selectStance(.neutralSit)
        var dispatcher = PoseStandDispatcher910()
        XCTAssertTrue(dispatcher.submit(
            PoseStandDispatchPlan910(
                sequence: 1,
                effects: PoseStandSheetReconcile910.effects(
                    for: transition
                )
            ),
            sceneActive: false
        ).isEmpty)
        XCTAssertEqual(
            dispatcher.flushOnForeground().last,
            .persistPreferences
        )
        XCTAssertTrue(dispatcher.flushOnForeground().isEmpty)
    }

    func testDeactivateRestoresAoAfterStanceStop() {
        let controller = PoseStandController()
        _ = controller.activate(
            stance: .tPose, currentAoEnabled: true
        )
        let effects = PoseStandSheetReconcile910.effects(
            for: controller.deactivate()
        )
        let stopIndex = effects.firstIndex(of: .animation(
            id: PoseStandStance.tPose.animationId,
            start: false
        ))
        let restoreIndex = effects.firstIndex(
            of: .setAoEnabled(true)
        )
        XCTAssertNotNil(stopIndex)
        XCTAssertNotNil(restoreIndex)
        if let stopIndex, let restoreIndex {
            XCTAssertLessThan(stopIndex, restoreIndex)
        }
    }

    func testAutoStandTogglePersistsOnly() {
        let controller = PoseStandController()
        let effects = PoseStandSheetReconcile910.effects(
            for: controller.setAutoStand(true)
        )
        XCTAssertEqual(effects, [.persistPreferences])
        XCTAssertTrue(
            controller.state.autoStandOnShapeStudio
        )
    }
}

final class ShapeStudioAutoStandMount1757Tests: XCTestCase {
    func testAutoActivateTruthTable() {
        for mask in 0 ..< 32 {
            let result = ShapeStudioAutoStandMountPolicy
                .shouldAutoActivate(
                    autoStand: mask & 1 != 0,
                    controllerActive: mask & 2 != 0,
                    runtimeActive: mask & 4 != 0,
                    connected: mask & 8 != 0,
                    hasMappedPreset: mask & 16 != 0
                )
            XCTAssertEqual(result, mask == 0b11001)
        }
    }

    func testReleaseOnlyAutoActivated() {
        XCTAssertTrue(ShapeStudioAutoStandMountPolicy
            .shouldRelease(
                controllerActive: true,
                autoActivated: true
            ))
        XCTAssertFalse(ShapeStudioAutoStandMountPolicy
            .shouldRelease(
                controllerActive: true,
                autoActivated: false
            ))
        XCTAssertFalse(ShapeStudioAutoStandMountPolicy
            .shouldRelease(
                controllerActive: false,
                autoActivated: true
            ))
    }

    func testOpenedClosedLifecycleThroughController() {
        let controller = PoseStandController(
            initialStance: .armsUpward,
            initialAutoStand: true
        )
        let opened = controller.onBodyShapeStudioOpened(
            currentAoEnabled: true
        )
        XCTAssertTrue(opened.state.active)
        XCTAssertTrue(opened.state.autoStandActivated)
        XCTAssertEqual(opened.animationUpdates.last?.animationId,
                       PoseStandStance.armsUpward.animationId)
        let closed = controller.onBodyShapeStudioClosed()
        XCTAssertFalse(closed.state.active)
        XCTAssertEqual(closed.aoEnabledChange, true)
    }

    func testManualStandSurvivesStudioClose() {
        let controller = PoseStandController(
            initialAutoStand: true
        )
        _ = controller.activate(
            stance: .tPose, currentAoEnabled: false
        )
        let closed = controller.onBodyShapeStudioClosed()
        XCTAssertTrue(closed.state.active)
        XCTAssertTrue(closed.animationUpdates.isEmpty)
    }
}

final class PoseStandSheetArbitration912Tests: XCTestCase {
    func testClaimFromNoneDoesNotReplace() {
        var arb = PoseStandSheetArbitration912()
        let plan = arb.claim(.poseStand)
        XCTAssertEqual(plan.owner, .poseStand)
        XCTAssertFalse(plan.replacesExisting)
        XCTAssertTrue(plan.routesThroughController)
        XCTAssertFalse(plan.dismissalDeactivatesStand)
        XCTAssertEqual(arb.owner, .poseStand)
    }

    func testSecondClaimReplacesNeverStacks() {
        var arb = PoseStandSheetArbitration912()
        _ = arb.claim(.legacyClientAoPreset)
        let plan = arb.claim(.poseStand)
        XCTAssertTrue(plan.replacesExisting)
        XCTAssertEqual(arb.owner, .poseStand)
        let back = arb.claim(.legacyClientAoPreset)
        XCTAssertTrue(back.replacesExisting)
        XCTAssertEqual(arb.owner, .legacyClientAoPreset)
    }

    func testReclaimSameOwnerIsNotReplace() {
        var arb = PoseStandSheetArbitration912()
        _ = arb.claim(.poseStand)
        let plan = arb.claim(.poseStand)
        XCTAssertFalse(plan.replacesExisting)
        XCTAssertEqual(arb.owner, .poseStand)
    }

    func testStaleReleaseNeverClearsNewOwner() {
        var arb = PoseStandSheetArbitration912()
        _ = arb.claim(.legacyClientAoPreset)
        _ = arb.claim(.poseStand)
        arb.release(.legacyClientAoPreset)
        XCTAssertEqual(arb.owner, .poseStand)
        arb.release(.poseStand)
        XCTAssertEqual(arb.owner, .none)
        arb.release(.poseStand)
        XCTAssertEqual(arb.owner, .none)
    }
}

final class PoseStandLocalPreviewPolicyTests: XCTestCase {
    func testPreviewIdReverseMapsEveryStance() {
        for stance in PoseStandStance.allCases {
            XCTAssertEqual(
                PoseStandLocalPreviewPolicy.stance(
                    forPreviewId: stance.animationId
                ),
                stance
            )
        }
    }

    func testUnknownAndNilPreviewIdsMapToNil() {
        XCTAssertNil(PoseStandLocalPreviewPolicy.stance(
            forPreviewId: nil
        ))
        XCTAssertNil(PoseStandLocalPreviewPolicy.stance(
            forPreviewId: UUID(
                uuidString: "00000000-0000-0000-0000-000000000000"
            )!
        ))
    }

    func testPreviewRowVisibleOnlyWhileOffline() {
        let id = PoseStandStance.armsUpward.animationId
        XCTAssertEqual(
            PoseStandLocalPreviewPolicy.visibleStance(
                previewId: id, isConnected: false
            ),
            .armsUpward
        )
        XCTAssertNil(
            PoseStandLocalPreviewPolicy.visibleStance(
                previewId: id, isConnected: true
            )
        )
    }

    func testToggleEnabledTruthTable() {
        for mask in 0 ..< 8 {
            let connected = mask & 1 != 0
            let mapped = mask & 2 != 0
            let active = mask & 4 != 0
            XCTAssertEqual(
                PoseStandLocalPreviewPolicy.toggleEnabled(
                    isConnected: connected,
                    hasMappedStance: mapped,
                    isActive: active
                ),
                mask != 0, "mask \(mask)"
            )
        }
    }
}

final class PoseStandPreviewRendererPolicy915Tests:
    XCTestCase {
    func testRendererIdOnlyWhileOfflineMapped() {
        for stance in PoseStandStance.allCases {
            XCTAssertEqual(
                PoseStandPreviewRendererPolicy915
                    .rendererAnimationId(
                        previewId: stance.animationId,
                        isConnected: false
                    ),
                stance.animationId
            )
            XCTAssertNil(
                PoseStandPreviewRendererPolicy915
                    .rendererAnimationId(
                        previewId: stance.animationId,
                        isConnected: true
                    )
            )
        }
        XCTAssertNil(
            PoseStandPreviewRendererPolicy915
                .rendererAnimationId(
                    previewId: nil, isConnected: false
                )
        )
        XCTAssertNil(
            PoseStandPreviewRendererPolicy915
                .rendererAnimationId(
                    previewId: UUID(
                        uuidString: "00000000-0000-0000-0000-000000000000"
                    )!,
                    isConnected: false
                )
        )
    }

    func testSetIsIdempotentAndReplaces() {
        let a = PoseStandStance.armsUpward.animationId
        let b = PoseStandStance.tPose.animationId
        XCTAssertEqual(
            PoseStandPreviewRendererPolicy915.action(
                previousApplied: nil, next: a,
                currentRenderer: nil
            ),
            .set(a)
        )
        XCTAssertEqual(
            PoseStandPreviewRendererPolicy915.action(
                previousApplied: a, next: a,
                currentRenderer: a
            ),
            .none
        )
        XCTAssertEqual(
            PoseStandPreviewRendererPolicy915.action(
                previousApplied: a, next: b,
                currentRenderer: a
            ),
            .set(b)
        )
    }

    func testClearNeverStompsOtherSurfacePreview() {
        let a = PoseStandStance.armsUpward.animationId
        let other = PoseStandStance.tPose.animationId
        XCTAssertEqual(
            PoseStandPreviewRendererPolicy915.action(
                previousApplied: a, next: nil,
                currentRenderer: a
            ),
            .clear
        )
        XCTAssertEqual(
            PoseStandPreviewRendererPolicy915.action(
                previousApplied: a, next: nil,
                currentRenderer: other
            ),
            .none
        )
        XCTAssertEqual(
            PoseStandPreviewRendererPolicy915.action(
                previousApplied: nil, next: nil,
                currentRenderer: other
            ),
            .none
        )
        XCTAssertEqual(
            PoseStandPreviewRendererPolicy915.action(
                previousApplied: a, next: nil,
                currentRenderer: nil
            ),
            .none
        )
    }
}
