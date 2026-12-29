// Mirror cycle 490 (iOS): Android PR #177(a) merge
// f941349300862ce0273d4905f0ac29ac75664419 (31 files; shipped
// v2.0.0.346) "Confirm irreversible server/cache actions, add
// 5s Undo for local resets, and gate parcel admin permissions".
// This leg mirrors (a) ONLY: the confirm-destructive catalog
// and the 5-second Undo for local resets. (b) parcel-admin
// gating (canManageParcel, read-only banner, simulator-sync
// waits, ParcelPermissionsAndSyncTest) is NEXT cycle and is
// deliberately excluded here; the two parcel return-objects
// CONFIRM entries are catalogued because the dialog is (a),
// but no gating logic is mirrored.
//
// Android (a) semantics, read from the merge diff:
//  - ConfirmDestructiveDialog: modal AlertDialog, error-colour
//    confirm button + cancel, both >=48dp, test tags
//    confirm_destructive_confirm/_dismiss by default.
//  - UndoSnackbar: UNDO_SNACKBAR_TIMEOUT_MS = 5_000, shell-level
//    SnackbarHostState (LocalSnackbarHostState from Root) so the
//    Undo survives child recomposition/empty-state transitions,
//    action button >=48dp, tag undo_snackbar_action, no dismiss
//    action; tapping Undo runs onUndo and returns true, timeout
//    dismisses and returns false.
//  - Confirm-gated: logout, delete in-world object (world sheet
//    + build studio), parcel return others/group, cache-root
//    switch+wipe, clear current-grid/all-grids/bucket caches,
//    clear saved passwords, sound bucket, shader (.filamat)
//    cache, delete AO set (only when sets > 1), rotate MCP
//    bearer token, clear MCP audit log, remove saved account,
//    delete pose preset.
//  - Undo (snapshot first, then reset, 5s to restore): delete
//    contact (saveContact(removed)), clear captured bug reports
//    (snapshotReports/restoreReports: file bytes + reports +
//    pendingCrashId; restore merges snapshot+current distinctBy
//    id, sorted timestamp desc, pending re-selected preferring
//    the snapshot id), reset controls to defaults, clear
//    gamepad bindings, reset shape sliders to neutral, reset
//    all posed bones (restoreAvatarPose).
//
// Credited, not duplicated: iOS already confirms clear-all
// caches (CacheSettingsView alert), inventory permanent
// delete/empty-trash/bulk delete, clear chat logs, gamepad
// restore-standard, camera preset replace/delete (ad-hoc
// .alert + role:.destructive); Director 100-step undo/redo is
// a different mechanism and stays. Gaps this file closes:
// no unified catalog, saved-account Remove and cache-bucket
// clear fire immediately on iOS today, and there is no 5s
// Undo toast/host or snapshot contract at all.
//
// iOS PARAMETERS (translation, never Android/macOS copy):
// single-window touch shell — the Undo host lives at shell
// root above sheets so it survives sheet dismissal, anchored
// to the bottom safe area (home indicator), 44pt touch floor
// (not 48dp), SwiftUI .alert/.confirmationDialog with
// role:.destructive + role:.cancel, VoiceOver announcement
// of the Undo message, strict lifecycle: the deadline is
// monotonic and backgrounding does not extend it (an Undo
// that expires while backgrounded is expired, never revived).
// No Xcode here: UNVERIFIED-ON-APPLE, Appetize owed.
//
// Android defects recorded, NOT copied:
//  - showUndoSnackbar dismisses the current snackbar silently:
//    a second reset destroys the first Undo and its caller
//    sees the same `false` as a timeout. Here replacement is
//    explicit (superseded count) so callers can tell.
//  - The timeout job dismisses whatever currentSnackbarData
//    is when it fires; a replacement racing the deadline can
//    be dismissed by the old job. Here expiry is keyed to the
//    window's own deadline/identity, never "current".
//  - withDismissAction=false and a fixed 5s window: no manual
//    dismiss, and assistive-tech users get no extra time.
//    Here dismiss is allowed and VoiceOver extends the
//    window (accessibleTimeoutSeconds) — deliberate deviation.
//  - Undo label defaults to hardcoded English "Undo"; the
//    confirm dialog's dismiss label defaults to a cache-
//    settings cancel string. Here both labels are required
//    inputs from the caller's localization.
//  - Confirm onConfirm does not dismiss: every caller must
//    clear its own state, so a double-tap before recompose
//    can double-fire. ConfirmGate below is exactly-once.
//  - AO-set delete with one set left silently does nothing
//    (dialog suppressed, no feedback); guard outcome is
//    explicit here (lastSetProtected).
//  - restoreReports swallows per-file write errors
//    (best-effort) and snapshotReports silently skips
//    unreadable files; here restore reports failures.
//  - Most Android guard tests are source-string contains()
//    checks, not behaviour; the XCTest here is behavioural.

import Foundation

/// Irreversible actions that must confirm first (PR #177(a)).
enum ConfirmDestructiveAction: String, CaseIterable, Equatable {
    case logout
    case deleteWorldObject
    case returnParcelOthers
    case returnParcelGroup
    case returnParcelSelectedOwners
    case deedParcelToGroup
    case abandonParcel
    case divideParcel
    case joinParcel
    case switchCacheRootWipe
    case clearCurrentGridCache
    case clearAllGridCaches
    case clearCacheBucket
    case clearSoundCacheBucket
    case clearSavedPasswords
    case clearShaderCache
    case deleteAoSet
    case rotateMcpToken
    case clearMcpAuditLog
    case removeSavedAccount
    case deletePosePreset
    case deleteCustomGrid
    case resetAoDefaults
    case resetCustomTheme
    case clearLoginDestinationHistory
    case clearGridWebData
    case resetSpendGuardrails
    case unlinkSelectedPrims
    case resetAllPoserOverrides
    case muteResident
    case derenderAvatar
}

/// Local resets that snapshot first and offer 5s Undo.
enum UndoableResetAction: String, CaseIterable, Equatable {
    case deleteContact
    case clearBugReports
    case resetControlsDefaults
    case clearGamepadBindings
    case resetShapeNeutral
    case resetPoseAll
}

struct ConfirmDestructiveSpec: Equatable {
    var title: String
    var message: String
    var confirmLabel: String
    /// Android test tag, kept as the iOS accessibility id.
    var confirmAccessibilityId: String
    var dismissAccessibilityId: String = "confirm_destructive_dismiss"
}

enum ConfirmDestructiveUndoPolicy {
    /// Android UNDO_SNACKBAR_TIMEOUT_MS = 5_000.
    static let undoTimeoutSeconds: Double = 5.0
    /// Deliberate iOS deviation: VoiceOver users get longer.
    static let accessibleUndoTimeoutSeconds: Double = 15.0
    /// iOS touch floor (Android uses 48dp).
    static let minTouchPoints: Double = 44.0
    static let undoAccessibilityId = "undo_snackbar_action"
    static let defaultConfirmAccessibilityId = "confirm_destructive_confirm"

    static func undoTimeout(voiceOverRunning: Bool) -> Double {
        voiceOverRunning ? accessibleUndoTimeoutSeconds : undoTimeoutSeconds
    }

    /// Exact Android (a) copy. `name`/`count` fill the %1$s/%1$d
    /// slots; callers pass localized strings in production —
    /// these pin the source semantics the catalog must carry.
    static func spec(
        for action: ConfirmDestructiveAction,
        name: String = "",
        secondary: String = "",
        count: Int = 0,
        primCount: Int = 0
    ) -> ConfirmDestructiveSpec {
        switch action {
        case .logout:
            return ConfirmDestructiveSpec(
                title: "Log Out?",
                message: "Disconnect from the current Second Life / OpenSim session and return to the login screen?",
                confirmLabel: "Log Out",
                confirmAccessibilityId: "topbar_logout_confirm"
            )
        case .deleteWorldObject:
            return ConfirmDestructiveSpec(
                title: "Delete In-World Object?",
                message: "Deletes \"\(name)\" from the region and sends it to Trash if you have permission. This action runs on the simulator.",
                confirmLabel: "Delete",
                confirmAccessibilityId: "world_action_delete_confirm"
            )
        case .returnParcelOthers:
            return ConfirmDestructiveSpec(
                title: "Return Non-Owner Objects?",
                message: "Returns all objects on this parcel owned by other residents back to their owners' inventories. This cannot be undone.",
                confirmLabel: "Return",
                confirmAccessibilityId: "parcel_confirm_return_others"
            )
        case .returnParcelGroup:
            return ConfirmDestructiveSpec(
                title: "Return Group Objects?",
                message: "Returns all group-owned or group-set objects on this parcel back to their owners' inventories. This cannot be undone.",
                confirmLabel: "Return",
                confirmAccessibilityId: "parcel_confirm_return_group"
            )
        case .returnParcelSelectedOwners:
            let ownerPhrase: String
            if count == 1 {
                ownerPhrase = "1 selected owner"
            } else if count > 1 {
                ownerPhrase = "\(count) selected owners"
            } else {
                ownerPhrase = "the selected owners"
            }
            let primPhrase: String
            if primCount == 1 {
                primPhrase = "1 prim"
            } else if primCount > 1 {
                primPhrase = "\(primCount) prims"
            } else {
                primPhrase = "all objects"
            }
            let parcelSuffix = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "this parcel"
                : "\"\(name)\""
            return ConfirmDestructiveSpec(
                title: "Return Selected Owners' Objects?",
                message: "Returns \(primPhrase) owned by \(ownerPhrase) on \(parcelSuffix) back to their owners' inventories. This cannot be undone.",
                confirmLabel: "Return Objects",
                confirmAccessibilityId: "parcel_confirm_return_selected_owners"
            )
        case .deedParcelToGroup:
            let groupSuffix = secondary.isEmpty ? "the selected group" : "\"\(secondary)\""
            return ConfirmDestructiveSpec(
                title: "Deed Land to Group?",
                message: "Transfers ownership of \"\(name)\" to \(groupSuffix). This action is irreversible and runs on the simulator.",
                confirmLabel: "Deed to Group",
                confirmAccessibilityId: "parcel_confirm_deed_group"
            )
        case .abandonParcel:
            return ConfirmDestructiveSpec(
                title: "Abandon Land?",
                message: "Releases ownership of \"\(name)\" back to the estate owner or Governor Linden without refund. This cannot be undone.",
                confirmLabel: "Abandon Land",
                confirmAccessibilityId: "parcel_confirm_abandon"
            )
        case .divideParcel:
            let parcelLabel = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "this parcel"
                : "\"\(name)\""
            let boundsSuffix = secondary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "the selected area"
                : secondary
            return ConfirmDestructiveSpec(
                title: "Subdivide Land?",
                message: "Splits \(boundsSuffix) out of \(parcelLabel) into a separate parcel on the simulator. This cannot be undone.",
                confirmLabel: "Subdivide Land",
                confirmAccessibilityId: "parcel_confirm_divide"
            )
        case .joinParcel:
            let parcelLabel = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "the selected parcels"
                : "\"\(name)\""
            let boundsSuffix = secondary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "the selected area"
                : secondary
            return ConfirmDestructiveSpec(
                title: "Join Land?",
                message: "Merges adjacent owned parcels inside \(boundsSuffix) with \(parcelLabel) on the simulator. This cannot be undone.",
                confirmLabel: "Join Land",
                confirmAccessibilityId: "parcel_confirm_join"
            )
        case .switchCacheRootWipe:
            return ConfirmDestructiveSpec(
                title: "Switch Cache Location & Wipe Old Root?",
                message: "Moving caches to \(name) clears active streaming buffers and deletes the previous cache root directory.",
                confirmLabel: "Switch & Wipe",
                confirmAccessibilityId: "settings_cache_switch_root_confirm"
            )
        case .clearCurrentGridCache:
            return ConfirmDestructiveSpec(
                title: "Clear Current Grid Cache?",
                message: "Deletes all cached files for the current grid. Assets will be re-downloaded as needed.",
                confirmLabel: "Clear",
                confirmAccessibilityId: "settings_cache_clear_current_grid_confirm"
            )
        case .clearAllGridCaches:
            return ConfirmDestructiveSpec(
                title: "Clear All Caches?",
                message: "Deletes all cached files for every grid. Assets will be re-downloaded as needed.",
                confirmLabel: "Clear All",
                confirmAccessibilityId: "settings_cache_clear_all_grids_confirm"
            )
        case .clearCacheBucket:
            return ConfirmDestructiveSpec(
                title: "Clear \(name) Cache?",
                message: "Deletes all cached files in \(name). Assets will be re-downloaded as needed.",
                confirmLabel: "Clear",
                confirmAccessibilityId: "settings_cache_clear_bucket_confirm"
            )
        case .clearSoundCacheBucket:
            return ConfirmDestructiveSpec(
                title: "Clear \(name) Cache?",
                message: "Deletes all cached files in \(name). Assets will be re-downloaded as needed.",
                confirmLabel: "Clear",
                confirmAccessibilityId: "sound_clear_cache_confirm"
            )
        case .clearSavedPasswords:
            if !name.isEmpty {
                let target = secondary.isEmpty ? "\"\(name)\"" : "\"\(name)\" (\(secondary))"
                return ConfirmDestructiveSpec(
                    title: "Clear Saved Password?",
                    message: "Removes the saved password for \(target) from Keychain on this device.",
                    confirmLabel: "Clear Password",
                    confirmAccessibilityId: "login_clear_saved_password_confirm"
                )
            }
            return ConfirmDestructiveSpec(
                title: "Remove Saved Passwords?",
                message: "Removes every saved account password stored on this device.",
                confirmLabel: "Remove Passwords",
                confirmAccessibilityId: "settings_clear_saved_passwords_confirm"
            )
        case .clearShaderCache:
            return ConfirmDestructiveSpec(
                title: "Clear Shader Cache?",
                message: "Deletes all compiled mobile .filamat shader cache files. They will be recompiled on the next 3D view load.",
                confirmLabel: "Clear Cache",
                confirmAccessibilityId: "filamat_clear_cache_confirm"
            )
        case .deleteAoSet:
            return ConfirmDestructiveSpec(
                title: "Delete AO Set?",
                message: "Permanently deletes the \"\(name)\" Animation Overrider set and its slot assignments.",
                confirmLabel: "Delete",
                confirmAccessibilityId: "ao_delete_set_confirm"
            )
        case .rotateMcpToken:
            return ConfirmDestructiveSpec(
                title: "Rotate MCP Bearer Token?",
                message: "Immediately invalidates the current Bearer token. Connected MCP clients will need the new token to reconnect.",
                confirmLabel: "Rotate Token",
                confirmAccessibilityId: "mcp_rotate_token_confirm"
            )
        case .clearMcpAuditLog:
            return ConfirmDestructiveSpec(
                title: "Clear MCP Audit Log?",
                message: count == 1
                    ? "Permanently removes 1 recorded MCP tool-call audit entry."
                    : "Permanently removes all \(count) recorded MCP tool-call audit entries.",
                confirmLabel: "Clear",
                confirmAccessibilityId: "mcp_clear_audit_confirm"
            )
        case .removeSavedAccount:
            return ConfirmDestructiveSpec(
                title: "Remove Saved Account?",
                message: "Removes the saved profile for \"\(name)\" (\(secondary)) from this device.",
                confirmLabel: "Remove Account",
                confirmAccessibilityId: "alt_remove_confirm"
            )
        case .deletePosePreset:
            return ConfirmDestructiveSpec(
                title: "Delete Pose Preset?",
                message: "Permanently removes the saved custom pose preset \"\(name)\".",
                confirmLabel: "Delete",
                confirmAccessibilityId: "poser_delete_preset_confirm"
            )
        case .deleteCustomGrid:
            return ConfirmDestructiveSpec(
                title: "Delete Custom Grid?",
                message: name.isEmpty
                    ? "Permanently removes the selected custom grid from this device."
                    : "Permanently removes the custom grid \"\(name)\" from this device.",
                confirmLabel: "Delete Grid",
                confirmAccessibilityId: "login_delete_custom_grid_confirm"
            )
        case .resetAoDefaults:
            return ConfirmDestructiveSpec(
                title: "Reset Animation Overrider?",
                message: "Turns off the Animation Overrider and restores viewer default sets and slot assignments.",
                confirmLabel: "Reset",
                confirmAccessibilityId: "ao_reset_defaults_confirm"
            )
        case .resetCustomTheme:
            return ConfirmDestructiveSpec(
                title: "Reset Custom Theme?",
                message: "Clears your saved custom theme colors and restores the selected base palette.",
                confirmLabel: "Reset Theme",
                confirmAccessibilityId: "custom_theme_reset_confirm"
            )
        case .clearLoginDestinationHistory:
            return ConfirmDestructiveSpec(
                title: "Clear Login Destination History?",
                message: "Removes cached favorite landmarks and recently visited login destinations from this device. This cannot be undone.",
                confirmLabel: "Clear History",
                confirmAccessibilityId: "privacy_clear_login_destinations_confirm"
            )
        case .clearGridWebData:
            let gridTarget = name.isEmpty ? "the active grid" : "\"\(name)\""
            return ConfirmDestructiveSpec(
                title: "Clear Grid Web Data?",
                message: "Deletes isolated cookies, logins, and Shared Media web storage for \(gridTarget). You may need to sign in again.",
                confirmLabel: "Clear Web Data",
                confirmAccessibilityId: "sound_settings_shared_media_clear_grid_data_confirm"
            )
        case .resetSpendGuardrails:
            return ConfirmDestructiveSpec(
                title: "Reset Spend Guardrails?",
                message: "Restores default L$ daily spend cap, single-payment threshold, duplicate window, and enforcement mode for this account.",
                confirmLabel: "Reset to Defaults",
                confirmAccessibilityId: "spend_guardrails_reset_confirm"
            )
        case .unlinkSelectedPrims:
            let unlinkMessage: String
            if count > 1 {
                unlinkMessage = "Unlinks \(count) selected prims in-world, permanently breaking their linkset."
            } else if !name.isEmpty {
                unlinkMessage = "Unlinks \"\(name)\" in-world, permanently breaking its linkset."
            } else {
                unlinkMessage = "Unlinks the selected prims in-world, permanently breaking their linkset."
            }
            return ConfirmDestructiveSpec(
                title: "Unlink Selected Prims?",
                message: unlinkMessage,
                confirmLabel: "Unlink",
                confirmAccessibilityId: "build_obj_unlink_confirm"
            )
        case .resetAllPoserOverrides:
            return ConfirmDestructiveSpec(
                title: "Reset All Pose Overrides?",
                message: "Clears every joint rotation override on your avatar and returns the poser to neutral.",
                confirmLabel: "Reset All",
                confirmAccessibilityId: "poser_reset_all_confirm"
            )
        case .muteResident:
            let muteMessage = name.isEmpty
                ? "Mutes this resident locally so their chat and sounds are hidden."
                : "Mutes \"\(name)\" locally so their chat and sounds are hidden."
            return ConfirmDestructiveSpec(
                title: "Mute Resident?",
                message: muteMessage,
                confirmLabel: "Mute",
                confirmAccessibilityId: "radar_mute_resident_confirm"
            )
        case .derenderAvatar:
            let derenderMessage = name.isEmpty
                ? "Hides this avatar locally for the current session by adding them to your temporary asset blacklist."
                : "Hides \"\(name)\" locally for the current session by adding them to your temporary asset blacklist."
            return ConfirmDestructiveSpec(
                title: "Derender Avatar?",
                message: derenderMessage,
                confirmLabel: "Derender",
                confirmAccessibilityId: "radar_derender_avatar_confirm"
            )
        }
    }

    /// Undo toast copy (Android strings_shell/settings/world).
    static func undoMessage(
        for action: UndoableResetAction,
        name: String = "",
        count: Int = 0
    ) -> String {
        switch action {
        case .deleteContact:
            return "Deleted contact \"\(name)\""
        case .clearBugReports:
            return count == 1
                ? "Cleared 1 captured report"
                : "Cleared \(count) captured reports"
        case .resetControlsDefaults:
            return "Reset keyboard and gamepad bindings to defaults"
        case .clearGamepadBindings:
            return "Cleared all gamepad bindings"
        case .resetShapeNeutral:
            return "Reset body shape sliders to neutral"
        case .resetPoseAll:
            return "Reset all posed avatar bones"
        }
    }
}

/// Why a confirm request was refused before presentation.
enum ConfirmGuardOutcome: Equatable {
    case present
    /// Delete-object never applies to an avatar (Android
    /// `showDeleteConfirm && !hit.isAvatar`).
    case avatarNotDeletable
    /// The last AO set is protected (Android sets.size > 1);
    /// explicit here instead of Android's silent no-op.
    case lastAoSetProtected
}

/// Exactly-once confirm gate: request -> confirm/dismiss.
/// A second confirm (double-tap) returns nil; requesting a
/// new action replaces the pending one.
struct ConfirmDestructiveGate: Equatable {
    private(set) var pending: ConfirmDestructiveAction?
    private(set) var pendingTargetId: String?

    mutating func request(
        _ action: ConfirmDestructiveAction,
        targetId: String? = nil,
        targetIsAvatar: Bool = false,
        aoSetCount: Int = Int.max
    ) -> ConfirmGuardOutcome {
        if action == .deleteWorldObject && targetIsAvatar {
            return .avatarNotDeletable
        }
        if action == .deleteAoSet && aoSetCount <= 1 {
            return .lastAoSetProtected
        }
        pending = action
        pendingTargetId = targetId
        return .present
    }

    /// Returns the action to execute exactly once.
    mutating func confirm() -> ConfirmDestructiveAction? {
        defer { pending = nil; pendingTargetId = nil }
        return pending
    }

    mutating func dismiss() {
        pending = nil
        pendingTargetId = nil
    }
}

/// One live 5s Undo window. Times are monotonic seconds
/// supplied by the caller (never wall clock), so backgrounding
/// or clock changes cannot extend or revive the window.
struct UndoWindow: Equatable {
    private(set) var action: UndoableResetAction?
    private(set) var message: String = ""
    private(set) var deadline: Double = 0
    /// Windows destroyed by a newer reset before expiry —
    /// Android loses these silently; counted here.
    private(set) var supersededCount: Int = 0
    private var generation: Int = 0

    mutating func start(
        _ action: UndoableResetAction,
        message: String,
        now: Double,
        voiceOverRunning: Bool = false
    ) {
        if self.action != nil && now < deadline {
            supersededCount += 1
        }
        generation += 1
        self.action = action
        self.message = message
        deadline = now + ConfirmDestructiveUndoPolicy.undoTimeout(
            voiceOverRunning: voiceOverRunning
        )
    }

    func isVisible(now: Double) -> Bool {
        action != nil && now < deadline
    }

    /// Tap Undo: returns the action to restore, exactly once,
    /// only strictly before the deadline.
    mutating func undo(now: Double) -> UndoableResetAction? {
        guard isVisible(now: now) else {
            if action != nil && now >= deadline { action = nil }
            return nil
        }
        defer { action = nil }
        return action
    }

    /// Manual dismiss (Android has none; iOS allows it).
    mutating func dismiss() {
        action = nil
    }

    /// Timer fire for generation `gen`: expires only its own
    /// window, never a newer replacement (Android race).
    mutating func expire(generation gen: Int, now: Double) -> Bool {
        guard gen == generation, action != nil, now >= deadline else {
            return false
        }
        action = nil
        return true
    }

    var currentGeneration: Int { generation }
}

/// Bug-report clear/Undo snapshot merge (Android
/// snapshotReports/restoreReports): snapshot + current,
/// distinct by id (snapshot copy wins), newest first;
/// pending crash re-selected preferring the snapshot id.
enum BugReportUndoMerge {
    struct Entry: Equatable {
        var id: String
        var timestampMs: Int64
    }

    static func merged(
        snapshot: [Entry],
        current: [Entry]
    ) -> [Entry] {
        var seen = Set<String>()
        var out: [Entry] = []
        for entry in snapshot + current where seen.insert(entry.id).inserted {
            out.append(entry)
        }
        return out.sorted { $0.timestampMs > $1.timestampMs }
    }

    static func pendingCrashId(
        merged: [Entry],
        snapshotPendingId: String?,
        currentPendingId: String?
    ) -> String? {
        if let id = snapshotPendingId, merged.contains(where: { $0.id == id }) {
            return id
        }
        if let id = currentPendingId, merged.contains(where: { $0.id == id }) {
            return id
        }
        return merged.first?.id
    }
}
