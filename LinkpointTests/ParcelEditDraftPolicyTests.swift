import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParcelEditDraftPolicyTests: XCTestCase {
    private func parcel(
        localId: Int = 7,
        name: String = "Home",
        passPrice: Int = 10
    ) -> ParcelDraftSnapshot {
        ParcelDraftSnapshot(
            localId: localId,
            name: name,
            description: "desc",
            musicUrl: "",
            mediaUrl: "",
            parcelFlags: 3,
            landingTypeCode: 1,
            userLocation: ParcelDraftVec(x: 10, y: 20, z: 30),
            userLookAt: ParcelDraftVec(x: 1, y: 0, z: 0),
            otherCleanTime: 60,
            passPrice: passPrice,
            passHours: 2
        )
    }

    func testCleanDraftDismissesAndApplyDisabled() {
        let draft = ParcelEditDraftPolicy(parcel: parcel())
        XCTAssertFalse(draft.hasDirtyFields)
        XCTAssertFalse(draft.interactiveDismissDisabled)
        XCTAssertEqual(draft.sheetDismissDecision(), .dismissNow)
        XCTAssertFalse(draft.applyButtonEnabled(canManageParcel: true))
    }

    func testEditThenRevertClearsDirty() {
        var draft = ParcelEditDraftPolicy(parcel: parcel())
        draft.setName("New")
        XCTAssertTrue(draft.isDirty(.name))
        XCTAssertTrue(draft.interactiveDismissDisabled)
        XCTAssertEqual(
            draft.sheetDismissDecision(),
            .promptApplyDiscardKeepEditing
        )
        XCTAssertTrue(draft.applyButtonEnabled(canManageParcel: true))
        XCTAssertFalse(draft.applyButtonEnabled(canManageParcel: false))
        draft.setName("Home")
        XCTAssertFalse(draft.hasDirtyFields)
    }

    func testReconcileSyncsCleanPreservesDirtyNoConflict() {
        var draft = ParcelEditDraftPolicy(parcel: parcel())
        draft.setName("Mine")
        var incoming = parcel()
        incoming.description = "server desc"
        draft.reconcile(incoming)
        XCTAssertEqual(draft.name, "Mine")
        XCTAssertEqual(draft.description, "server desc")
        XCTAssertFalse(draft.serverChangedWhileDirty)
    }

    func testReconcileConflictAndConvergence() {
        var draft = ParcelEditDraftPolicy(parcel: parcel())
        draft.setName("Mine")
        draft.reconcile(parcel(name: "Theirs"))
        XCTAssertTrue(draft.serverChangedWhileDirty)
        XCTAssertEqual(draft.name, "Mine")
        draft.keepLocalEdits()
        XCTAssertFalse(draft.serverChangedWhileDirty)

        var converged = ParcelEditDraftPolicy(parcel: parcel())
        converged.setName("Same")
        converged.reconcile(parcel(name: "Same"))
        XCTAssertFalse(converged.serverChangedWhileDirty)
    }

    func testNegativeServerPassPriceNoPhantomConflict() {
        var draft = ParcelEditDraftPolicy(parcel: parcel(passPrice: -5))
        XCTAssertEqual(draft.passPriceText, "0")
        draft.setPassPriceText("5")
        draft.reconcile(parcel(passPrice: -9))
        XCTAssertFalse(draft.serverChangedWhileDirty)
    }

    func testParcelSwitchCleanDirtyDismissedThird() {
        var clean = ParcelEditDraftPolicy(parcel: parcel())
        clean.reconcile(parcel(localId: 8, name: "Other"))
        XCTAssertEqual(clean.localId, 8)
        XCTAssertNil(clean.pendingParcelSwitch)

        var draft = ParcelEditDraftPolicy(parcel: parcel())
        draft.setName("Mine")
        draft.reconcile(parcel(localId: 8, name: "Other"))
        XCTAssertEqual(draft.pendingParcelSwitch?.localId, 8)
        draft.keepEditingAfterParcelSwitch()
        XCTAssertNil(draft.pendingParcelSwitch)
        draft.reconcile(parcel(localId: 8, name: "Other"))
        XCTAssertNil(draft.pendingParcelSwitch)
        draft.reconcile(parcel(localId: 9, name: "Third"))
        XCTAssertEqual(draft.pendingParcelSwitch?.localId, 9)
        draft.discardAndLoadPendingParcel()
        XCTAssertEqual(draft.localId, 9)
        XCTAssertFalse(draft.hasDirtyFields)
    }

    func testReloadServerValuesDiscardsEdits() {
        var draft = ParcelEditDraftPolicy(parcel: parcel())
        draft.setName("Mine")
        draft.reconcile(parcel(name: "Theirs"))
        draft.reloadServerValues()
        XCTAssertEqual(draft.name, "Theirs")
        XCTAssertFalse(draft.hasDirtyFields)
        XCTAssertFalse(draft.serverChangedWhileDirty)
    }

    func testScopedClearKeepsOtherDirtyAndSavedValue() {
        var draft = ParcelEditDraftPolicy(parcel: parcel())
        draft.setName("Mine")
        draft.setAutoReturnText("120")
        draft.clearDirtyForAutoReturn()
        XCTAssertFalse(draft.isDirty(.autoReturn))
        XCTAssertEqual(draft.autoReturnText, "120")
        XCTAssertTrue(draft.isDirty(.name))
    }

    func testScopedClearSyncsToConfirmedSnapshot() {
        var draft = ParcelEditDraftPolicy(parcel: parcel())
        draft.setName("Mine")
        var confirmed = parcel(name: "Mine")
        confirmed.description = "confirmed desc"
        draft.clearDirty(fields: [.name], confirmed: confirmed)
        XCTAssertFalse(draft.hasDirtyFields)
        XCTAssertEqual(draft.name, "Mine")
        XCTAssertEqual(draft.description, "confirmed desc")
    }

    func testRetryBoundsSnapAndCentreFallback() {
        let bounds = ParcelEditDraftPolicy.retryBounds(
            position: ParcelDraftVec(x: 10.5, y: 255, z: 0)
        )
        XCTAssertEqual(bounds.west, 8)
        XCTAssertEqual(bounds.south, 252)
        XCTAssertEqual(bounds.east, 12)
        XCTAssertEqual(bounds.north, 256)
        let centre = ParcelEditDraftPolicy.retryBounds(position: nil)
        XCTAssertEqual(centre.west, 124)
        XCTAssertEqual(centre.north, 128)
        let nan = ParcelEditDraftPolicy.retryBounds(
            position: ParcelDraftVec(x: .nan, y: 0, z: 0)
        )
        XCTAssertEqual(nan.west, 124)
    }

    func testObscureMusicMediaAndHighBitFlagsDraftTracking() {
        var base = parcel()
        base.parcelFlags = ParcelFlags.allowFly | ParcelFlags.allowVoiceChat
        base.obscureMusic = false
        base.obscureMedia = false

        var draft = ParcelEditDraftPolicy(parcel: base)
        XCTAssertFalse(draft.hasDirtyFields)
        XCTAssertFalse(draft.obscureMusic)
        XCTAssertFalse(draft.obscureMedia)

        draft.setObscureMusic(true)
        draft.setObscureMedia(true)
        draft.setFlags(
            ParcelFlags.allowFly
                | ParcelFlags.allowVoiceChat
                | ParcelFlags.soundLocal
                | ParcelFlags.denyAnonymous
                | ParcelFlags.denyAgeUnverified
        )

        XCTAssertTrue(draft.isDirty(.obscureMusic))
        XCTAssertTrue(draft.isDirty(.obscureMedia))
        XCTAssertTrue(draft.isDirty(.flags))
        XCTAssertEqual(draft.flags & ParcelFlags.denyAgeUnverified, ParcelFlags.denyAgeUnverified)

        // Incoming server update changing unrelated field preserves dirty privacy toggles without conflict.
        var incomingClean = base
        incomingClean.description = "Updated by co-owner"
        draft.reconcile(incomingClean)
        XCTAssertFalse(draft.serverChangedWhileDirty)
        XCTAssertTrue(draft.obscureMusic)
        XCTAssertTrue(draft.obscureMedia)
        XCTAssertEqual(draft.description, "Updated by co-owner")

        // Server flipping obscureMusic to match local edit converges cleanly; flipping media while dirty flags conflict.
        var incomingConflict = incomingClean
        incomingConflict.obscureMusic = true
        incomingConflict.parcelFlags = ParcelFlags.allowFly | ParcelFlags.denyAnonymous
        draft.reconcile(incomingConflict)
        XCTAssertTrue(draft.serverChangedWhileDirty)
        XCTAssertEqual(draft.flags & ParcelFlags.denyAgeUnverified, ParcelFlags.denyAgeUnverified)

        // Scoped clearDirty resets only the requested fields.
        draft.clearDirty(fields: [.obscureMusic, .obscureMedia])
        XCTAssertFalse(draft.isDirty(.obscureMusic))
        XCTAssertFalse(draft.isDirty(.obscureMedia))
        XCTAssertTrue(draft.isDirty(.flags))
    }
}
