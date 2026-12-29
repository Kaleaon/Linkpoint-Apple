// Mirror cycle 490 (iOS): behaviour tests for PR #177(a)
// confirm-destructive catalog + 5s Undo policy.
// UNVERIFIED-ON-APPLE (no Xcode on the VM; Appetize owed).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ConfirmDestructiveUndoPolicyTests: XCTestCase {
    typealias P = ConfirmDestructiveUndoPolicy

    func testCatalogCoversAllAndroidConfirmActions() {
        XCTAssertEqual(ConfirmDestructiveAction.allCases.count, 31)
        XCTAssertEqual(UndoableResetAction.allCases.count, 6)
        for action in ConfirmDestructiveAction.allCases {
            let spec = P.spec(for: action, name: "X", secondary: "grid", count: 2)
            XCTAssertFalse(spec.title.isEmpty, "\(action)")
            XCTAssertFalse(spec.message.isEmpty, "\(action)")
            XCTAssertFalse(spec.confirmLabel.isEmpty, "\(action)")
            XCTAssertFalse(spec.confirmAccessibilityId.isEmpty, "\(action)")
        }
    }

    func testExactAndroidCopyAndTags() {
        let logout = P.spec(for: .logout)
        XCTAssertEqual(logout.title, "Log Out?")
        XCTAssertTrue(logout.message.contains("return to the login screen"))
        let delete = P.spec(for: .deleteWorldObject, name: "Chair")
        XCTAssertEqual(delete.title, "Delete In-World Object?")
        XCTAssertTrue(delete.message.contains("\"Chair\""))
        XCTAssertEqual(delete.confirmAccessibilityId, "world_action_delete_confirm")
        let account = P.spec(
            for: .removeSavedAccount, name: "Kal", secondary: "Second Life"
        )
        XCTAssertEqual(
            account.message,
            "Removes the saved profile for \"Kal\" (Second Life) from this device."
        )
        XCTAssertFalse(account.message.localizedCaseInsensitiveContains("keystore"))
        XCTAssertFalse(account.message.localizedCaseInsensitiveContains("password"))
        XCTAssertEqual(account.confirmAccessibilityId, "alt_remove_confirm")
        let audit1 = P.spec(for: .clearMcpAuditLog, count: 1)
        XCTAssertEqual(
            audit1.message,
            "Permanently removes 1 recorded MCP tool-call audit entry."
        )
        let audit3 = P.spec(for: .clearMcpAuditLog, count: 3)
        XCTAssertEqual(
            audit3.message,
            "Permanently removes all 3 recorded MCP tool-call audit entries."
        )
        let bucket = P.spec(for: .clearCacheBucket, name: "Textures")
        XCTAssertEqual(bucket.title, "Clear Textures Cache?")
        XCTAssertEqual(
            P.spec(for: .clearShaderCache).confirmAccessibilityId,
            "filamat_clear_cache_confirm"
        )
        XCTAssertEqual(
            P.spec(for: .rotateMcpToken).confirmAccessibilityId,
            "mcp_rotate_token_confirm"
        )
        let deed = P.spec(
            for: .deedParcelToGroup, name: "Sunset Meadow", secondary: "Builders Guild"
        )
        XCTAssertEqual(deed.title, "Deed Land to Group?")
        XCTAssertTrue(deed.message.contains("Sunset Meadow"))
        XCTAssertTrue(deed.message.contains("Builders Guild"))
        XCTAssertEqual(deed.confirmAccessibilityId, "parcel_confirm_deed_group")
        let abandon = P.spec(for: .abandonParcel, name: "Sunset Meadow")
        XCTAssertEqual(abandon.title, "Abandon Land?")
        XCTAssertTrue(abandon.message.contains("Sunset Meadow"))
        XCTAssertEqual(abandon.confirmAccessibilityId, "parcel_confirm_abandon")

        let divide = P.spec(
            for: .divideParcel,
            name: "Sunset Meadow",
            secondary: "512 m² (W 0m, S 0m, E 16m, N 32m)"
        )
        XCTAssertEqual(divide.title, "Subdivide Land?")
        XCTAssertTrue(divide.message.contains("Sunset Meadow"))
        XCTAssertTrue(divide.message.contains("512 m²"))
        XCTAssertEqual(divide.confirmLabel, "Subdivide Land")
        XCTAssertEqual(divide.confirmAccessibilityId, "parcel_confirm_divide")

        let join = P.spec(
            for: .joinParcel,
            name: "Sunset Meadow",
            secondary: "1024 m² (W 0m, S 0m, E 32m, N 32m)"
        )
        XCTAssertEqual(join.title, "Join Land?")
        XCTAssertTrue(join.message.contains("Sunset Meadow"))
        XCTAssertTrue(join.message.contains("1024 m²"))
        XCTAssertEqual(join.confirmLabel, "Join Land")
        XCTAssertEqual(join.confirmAccessibilityId, "parcel_confirm_join")

        let customGrid = P.spec(for: .deleteCustomGrid, name: "OSGrid")
        XCTAssertEqual(customGrid.title, "Delete Custom Grid?")
        XCTAssertTrue(customGrid.message.contains("\"OSGrid\""))
        XCTAssertEqual(customGrid.confirmLabel, "Delete Grid")
        XCTAssertEqual(customGrid.confirmAccessibilityId, "login_delete_custom_grid_confirm")

        let namedPassword = P.spec(
            for: .clearSavedPasswords,
            name: "Ada Resident",
            secondary: "Second Life"
        )
        XCTAssertEqual(namedPassword.title, "Clear Saved Password?")
        XCTAssertTrue(namedPassword.message.contains("\"Ada Resident\""))
        XCTAssertTrue(namedPassword.message.contains("Second Life"))
        XCTAssertEqual(namedPassword.confirmAccessibilityId, "login_clear_saved_password_confirm")

        let allPasswords = P.spec(for: .clearSavedPasswords)
        XCTAssertEqual(allPasswords.title, "Remove Saved Passwords?")
        XCTAssertEqual(allPasswords.confirmAccessibilityId, "settings_clear_saved_passwords_confirm")

        let resetAo = P.spec(for: .resetAoDefaults)
        XCTAssertEqual(resetAo.title, "Reset Animation Overrider?")
        XCTAssertEqual(resetAo.confirmLabel, "Reset")
        XCTAssertEqual(resetAo.confirmAccessibilityId, "ao_reset_defaults_confirm")

        let resetTheme = P.spec(for: .resetCustomTheme)
        XCTAssertEqual(resetTheme.title, "Reset Custom Theme?")
        XCTAssertEqual(resetTheme.confirmLabel, "Reset Theme")
        XCTAssertEqual(resetTheme.confirmAccessibilityId, "custom_theme_reset_confirm")

        let returnOneOwner = P.spec(
            for: .returnParcelSelectedOwners,
            name: "Sunset Meadow",
            count: 1,
            primCount: 1
        )
        XCTAssertEqual(returnOneOwner.title, "Return Selected Owners' Objects?")
        XCTAssertEqual(
            returnOneOwner.message,
            "Returns 1 prim owned by 1 selected owner on \"Sunset Meadow\" back to their owners' inventories. This cannot be undone."
        )
        XCTAssertEqual(returnOneOwner.confirmLabel, "Return Objects")
        XCTAssertEqual(returnOneOwner.confirmAccessibilityId, "parcel_confirm_return_selected_owners")

        let returnManyOwners = P.spec(
            for: .returnParcelSelectedOwners,
            name: "Sunset Meadow",
            count: 3,
            primCount: 42
        )
        XCTAssertEqual(
            returnManyOwners.message,
            "Returns 42 prims owned by 3 selected owners on \"Sunset Meadow\" back to their owners' inventories. This cannot be undone."
        )

        let clearDestinations = P.spec(for: .clearLoginDestinationHistory)
        XCTAssertEqual(clearDestinations.title, "Clear Login Destination History?")
        XCTAssertEqual(clearDestinations.confirmLabel, "Clear History")
        XCTAssertEqual(clearDestinations.confirmAccessibilityId, "privacy_clear_login_destinations_confirm")
        XCTAssertEqual(clearDestinations.dismissAccessibilityId, "confirm_destructive_dismiss")

        let clearGridWeb = P.spec(for: .clearGridWebData, name: "second-life")
        XCTAssertEqual(clearGridWeb.title, "Clear Grid Web Data?")
        XCTAssertTrue(clearGridWeb.message.contains("second-life"))
        XCTAssertEqual(clearGridWeb.confirmLabel, "Clear Web Data")
        XCTAssertEqual(clearGridWeb.confirmAccessibilityId, "sound_settings_shared_media_clear_grid_data_confirm")

        let resetSpend = P.spec(for: .resetSpendGuardrails)
        XCTAssertEqual(resetSpend.title, "Reset Spend Guardrails?")
        XCTAssertEqual(resetSpend.confirmLabel, "Reset to Defaults")
        XCTAssertEqual(resetSpend.confirmAccessibilityId, "spend_guardrails_reset_confirm")

        let unlinkPrims = P.spec(for: .unlinkSelectedPrims, name: "Linkset Chair", count: 3)
        XCTAssertEqual(unlinkPrims.title, "Unlink Selected Prims?")
        XCTAssertTrue(unlinkPrims.message.contains("3 selected prims"))
        XCTAssertEqual(unlinkPrims.confirmLabel, "Unlink")
        XCTAssertEqual(unlinkPrims.confirmAccessibilityId, "build_obj_unlink_confirm")

        let resetAllPoser = P.spec(for: .resetAllPoserOverrides)
        XCTAssertEqual(resetAllPoser.title, "Reset All Pose Overrides?")
        XCTAssertEqual(resetAllPoser.confirmLabel, "Reset All")
        XCTAssertEqual(resetAllPoser.confirmAccessibilityId, "poser_reset_all_confirm")

        let muteResident = P.spec(for: .muteResident, name: "Spammer Resident")
        XCTAssertEqual(muteResident.title, "Mute Resident?")
        XCTAssertTrue(muteResident.message.contains("Spammer Resident"))
        XCTAssertEqual(muteResident.confirmLabel, "Mute")
        XCTAssertEqual(muteResident.confirmAccessibilityId, "radar_mute_resident_confirm")

        let derenderAvatar = P.spec(for: .derenderAvatar, name: "Noisy Avatar")
        XCTAssertEqual(derenderAvatar.title, "Derender Avatar?")
        XCTAssertTrue(derenderAvatar.message.contains("Noisy Avatar"))
        XCTAssertEqual(derenderAvatar.confirmLabel, "Derender")
        XCTAssertEqual(derenderAvatar.confirmAccessibilityId, "radar_derender_avatar_confirm")
    }

    func testUndoMessagesAndConstants() {
        XCTAssertEqual(P.undoTimeoutSeconds, 5.0)
        XCTAssertEqual(P.minTouchPoints, 44.0)
        XCTAssertEqual(P.undoAccessibilityId, "undo_snackbar_action")
        XCTAssertEqual(
            P.undoMessage(for: .deleteContact, name: "Erin"),
            "Deleted contact \"Erin\""
        )
        XCTAssertEqual(
            P.undoMessage(for: .clearBugReports, count: 1),
            "Cleared 1 captured report"
        )
        XCTAssertEqual(
            P.undoMessage(for: .clearBugReports, count: 4),
            "Cleared 4 captured reports"
        )
        XCTAssertEqual(
            P.undoMessage(for: .resetShapeNeutral),
            "Reset body shape sliders to neutral"
        )
        XCTAssertEqual(P.undoTimeout(voiceOverRunning: false), 5.0)
        XCTAssertGreaterThan(P.undoTimeout(voiceOverRunning: true), 5.0)
    }

    func testConfirmGateExactlyOnceAndDismiss() {
        var gate = ConfirmDestructiveGate()
        XCTAssertNil(gate.confirm())
        XCTAssertEqual(gate.request(.logout), .present)
        XCTAssertEqual(gate.confirm(), .logout)
        XCTAssertNil(gate.confirm(), "double-tap must not double-fire")
        XCTAssertEqual(gate.request(.deleteAoSet, targetId: "a", aoSetCount: 3), .present)
        gate.dismiss()
        XCTAssertNil(gate.confirm())
        // New request replaces pending.
        _ = gate.request(.logout)
        _ = gate.request(.clearShaderCache)
        XCTAssertEqual(gate.confirm(), .clearShaderCache)
    }

    func testConfirmGuardsAvatarAndLastAoSet() {
        var gate = ConfirmDestructiveGate()
        XCTAssertEqual(
            gate.request(.deleteWorldObject, targetIsAvatar: true),
            .avatarNotDeletable
        )
        XCTAssertNil(gate.pending)
        XCTAssertEqual(
            gate.request(.deleteWorldObject, targetIsAvatar: false),
            .present
        )
        gate.dismiss()
        XCTAssertEqual(
            gate.request(.deleteAoSet, aoSetCount: 1),
            .lastAoSetProtected
        )
        XCTAssertNil(gate.pending)
        XCTAssertEqual(gate.request(.deleteAoSet, aoSetCount: 2), .present)
    }

    func testUndoWindowTapBeforeDeadlineExactlyOnce() {
        var window = UndoWindow()
        window.start(.resetControlsDefaults, message: "Reset", now: 100)
        XCTAssertTrue(window.isVisible(now: 104.9))
        XCTAssertEqual(window.undo(now: 104.9), .resetControlsDefaults)
        XCTAssertNil(window.undo(now: 104.9))
        XCTAssertFalse(window.isVisible(now: 104.9))
    }

    func testUndoWindowTimeoutAtDeadlineNoRestore() {
        var window = UndoWindow()
        window.start(.clearGamepadBindings, message: "Cleared", now: 0)
        XCTAssertTrue(window.isVisible(now: 4.999))
        XCTAssertFalse(window.isVisible(now: 5.0))
        XCTAssertNil(window.undo(now: 5.0))
        XCTAssertNil(window.action)
    }

    func testUndoReplacementSupersedesAndOldTimerCannotKillNew() {
        var window = UndoWindow()
        window.start(.deleteContact, message: "Deleted", now: 0)
        let oldGeneration = window.currentGeneration
        window.start(.resetPoseAll, message: "Reset pose", now: 4)
        XCTAssertEqual(window.supersededCount, 1)
        // Old timer firing at its deadline must not dismiss new.
        XCTAssertFalse(window.expire(generation: oldGeneration, now: 5))
        XCTAssertTrue(window.isVisible(now: 5))
        XCTAssertEqual(window.undo(now: 8.9), .resetPoseAll)
    }

    func testUndoExpireOwnGenerationAndManualDismiss() {
        var window = UndoWindow()
        window.start(.clearBugReports, message: "Cleared", now: 10)
        let gen = window.currentGeneration
        XCTAssertFalse(window.expire(generation: gen, now: 14))
        XCTAssertTrue(window.expire(generation: gen, now: 15))
        XCTAssertFalse(window.isVisible(now: 15))
        window.start(.resetShapeNeutral, message: "Reset", now: 20)
        window.dismiss()
        XCTAssertNil(window.undo(now: 21))
    }

    func testBugReportMergeDistinctNewestFirstPendingPreference() {
        typealias E = BugReportUndoMerge.Entry
        let snapshot = [E(id: "a", timestampMs: 300), E(id: "b", timestampMs: 100)]
        let current = [E(id: "c", timestampMs: 200), E(id: "a", timestampMs: 999)]
        let merged = BugReportUndoMerge.merged(snapshot: snapshot, current: current)
        XCTAssertEqual(merged.map(\.id), ["a", "c", "b"])
        XCTAssertEqual(merged.first?.timestampMs, 300, "snapshot copy wins")
        XCTAssertEqual(
            BugReportUndoMerge.pendingCrashId(
                merged: merged, snapshotPendingId: "b", currentPendingId: "c"
            ),
            "b"
        )
        XCTAssertEqual(
            BugReportUndoMerge.pendingCrashId(
                merged: merged, snapshotPendingId: "gone", currentPendingId: "c"
            ),
            "c"
        )
        XCTAssertEqual(
            BugReportUndoMerge.pendingCrashId(
                merged: merged, snapshotPendingId: nil, currentPendingId: nil
            ),
            "a"
        )
        XCTAssertNil(
            BugReportUndoMerge.pendingCrashId(
                merged: [], snapshotPendingId: "x", currentPendingId: nil
            )
        )
    }
}
