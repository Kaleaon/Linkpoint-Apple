// AnimationExplorerPolicy.swift — Pure-Swift policy, bounded self-avatar
// animation history, row projection, ownership detection, filtering, and
// relative age formatting for the docked Animation Explorer panel.
//
// Mirrors Linkpoint-Android's `AnimationExplorerLogic.kt` and `SceneStore.kt`
// bounded self-avatar history (PR #1846 / 1cbdc000d).

import Foundation

/// Filter tabs for the docked Animation Explorer panel.
public enum AnimationExplorerTab: String, CaseIterable, Equatable, Sendable {
    case active
    case recent
}

/// Bounded recent animation history entry for the self avatar.
public struct AnimationExplorerHistoryEntry: Equatable, Hashable, Sendable {
    public let animationId: UUID
    public let sequenceId: Int
    public let sourceObjectId: UUID?
    public let startedAtMs: Int64
    public let active: Bool

    public init(
        animationId: UUID,
        sequenceId: Int,
        sourceObjectId: UUID?,
        startedAtMs: Int64,
        active: Bool
    ) {
        self.animationId = animationId
        self.sequenceId = sequenceId
        self.sourceObjectId = sourceObjectId
        self.startedAtMs = startedAtMs
        self.active = active
    }
}

/// Incoming paired `(animationId, sequenceId, sourceObjectId)` tuple from an
/// `AvatarAnimation` packet for the self avatar.
public struct AnimationExplorerSignaledEntry: Equatable, Hashable, Sendable {
    public let animationId: UUID
    public let sequenceId: Int
    public let sourceObjectId: UUID?

    public init(
        animationId: UUID,
        sequenceId: Int,
        sourceObjectId: UUID?
    ) {
        self.animationId = animationId
        self.sequenceId = sequenceId
        self.sourceObjectId = sourceObjectId
    }
}

/// Lightweight scene object metadata used for ownership and attachment detection.
public struct AnimationExplorerSceneObjectInfo: Equatable, Sendable {
    public let fullId: UUID
    public let localId: Int64
    public let parentId: Int64
    public let ownerId: UUID?
    public let isAvatar: Bool

    public init(
        fullId: UUID,
        localId: Int64,
        parentId: Int64 = 0,
        ownerId: UUID? = nil,
        isAvatar: Bool = false
    ) {
        self.fullId = fullId
        self.localId = localId
        self.parentId = parentId
        self.ownerId = ownerId
        self.isAvatar = isAvatar
    }
}

/// Lightweight cached object properties used for source object name and owner resolution.
public struct AnimationExplorerObjectPropsInfo: Equatable, Sendable {
    public let name: String
    public let ownerId: UUID?

    public init(name: String, ownerId: UUID? = nil) {
        self.name = name
        self.ownerId = ownerId
    }
}

/// Lightweight avatar name record matching Second Life display/legacy/username priority.
public struct AnimationExplorerAvatarNameInfo: Equatable, Sendable {
    public let displayName: String
    public let legacyFullName: String
    public let canonicalUsername: String

    public init(
        displayName: String = "",
        legacyFullName: String = "",
        canonicalUsername: String = ""
    ) {
        self.displayName = displayName
        self.legacyFullName = legacyFullName
        self.canonicalUsername = canonicalUsername
    }

    public var preferredName: String? {
        let trimmedDisplay = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDisplay.isEmpty { return trimmedDisplay }
        let trimmedLegacy = legacyFullName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLegacy.isEmpty { return trimmedLegacy }
        let trimmedUser = canonicalUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedUser.isEmpty { return trimmedUser }
        return nil
    }
}

/// Resolved UI row model for one active or recent animation on the self avatar.
public struct AnimationExplorerRow: Equatable, Identifiable, Sendable {
    public let key: String
    public let animationId: UUID
    public let sequenceId: Int
    public let sourceObjectId: UUID?
    public let sourceName: String
    public let hasKnownSource: Bool
    public let ownerName: String?
    public let isOwnedBySelf: Bool
    public let isSourceAvatar: Bool
    public let priority: Int?
    public let active: Bool
    public let startedAtMs: Int64
    public let isPreviewing: Bool
    public let isBlacklisted: Bool
    public let canRevokeOrBlacklist: Bool

    public var id: String { key }

    public init(
        key: String,
        animationId: UUID,
        sequenceId: Int,
        sourceObjectId: UUID?,
        sourceName: String,
        hasKnownSource: Bool,
        ownerName: String?,
        isOwnedBySelf: Bool,
        isSourceAvatar: Bool,
        priority: Int?,
        active: Bool,
        startedAtMs: Int64,
        isPreviewing: Bool,
        isBlacklisted: Bool,
        canRevokeOrBlacklist: Bool
    ) {
        self.key = key
        self.animationId = animationId
        self.sequenceId = sequenceId
        self.sourceObjectId = sourceObjectId
        self.sourceName = sourceName
        self.hasKnownSource = hasKnownSource
        self.ownerName = ownerName
        self.isOwnedBySelf = isOwnedBySelf
        self.isSourceAvatar = isSourceAvatar
        self.priority = priority
        self.active = active
        self.startedAtMs = startedAtMs
        self.isPreviewing = isPreviewing
        self.isBlacklisted = isBlacklisted
        self.canRevokeOrBlacklist = canRevokeOrBlacklist
    }
}

/// Bounded self-avatar animation history store (maximum 100 entries, newest-first,
/// self-avatar-only, evicting on avatar removal or disconnect, and pruning inactive
/// entries on memory pressure while preserving currently playing entries).
public struct AnimationExplorerHistoryStore: Equatable, Sendable {
    public static let maxEntries = 100

    private var selfAvatarId: UUID?
    public private(set) var entries: [AnimationExplorerHistoryEntry] = []

    public init(selfAvatarId: UUID? = nil) {
        self.selfAvatarId = AnimationExplorerPolicy.nonZeroUUID(selfAvatarId)
    }

    /// Configures or replaces the tracked self avatar UUID. Switching to a different
    /// self avatar clears any previous avatar's history.
    public mutating func setSelfAvatarId(_ avatarId: UUID?) {
        let normalized = AnimationExplorerPolicy.nonZeroUUID(avatarId)
        if normalized != selfAvatarId {
            selfAvatarId = normalized
            entries.removeAll()
        }
    }

    /// Applies one `AvatarAnimation` update. Non-self avatars are ignored so busy
    /// regions never accumulate remote avatar animation history.
    @discardableResult
    public mutating func applyAvatarAnimation(
        avatarId: UUID,
        signaled: [AnimationExplorerSignaledEntry],
        timestampMs: Int64
    ) -> Bool {
        guard let selfId = selfAvatarId, avatarId == selfId else {
            return false
        }

        struct AnimSeqKey: Hashable {
            let animationId: UUID
            let sequenceId: Int
        }

        var incomingOrder: [AnimSeqKey] = []
        var incomingByKey: [AnimSeqKey: AnimationExplorerSignaledEntry] = [:]
        incomingOrder.reserveCapacity(signaled.count)
        incomingByKey.reserveCapacity(signaled.count)

        for item in signaled {
            guard item.animationId != AnimationExplorerPolicy.zeroUUID else { continue }
            let cleanSource = AnimationExplorerPolicy.nonZeroUUID(item.sourceObjectId)
            let key = AnimSeqKey(animationId: item.animationId, sequenceId: item.sequenceId)
            if incomingByKey[key] == nil {
                incomingOrder.append(key)
            }
            incomingByKey[key] = AnimationExplorerSignaledEntry(
                animationId: item.animationId,
                sequenceId: item.sequenceId,
                sourceObjectId: cleanSource
            )
        }

        var matchedKeys = Set<AnimSeqKey>()
        var updatedExisting: [AnimationExplorerHistoryEntry] = []
        updatedExisting.reserveCapacity(entries.count)

        for existing in entries {
            let key = AnimSeqKey(animationId: existing.animationId, sequenceId: existing.sequenceId)
            if let live = incomingByKey[key], matchedKeys.insert(key).inserted {
                updatedExisting.append(
                    AnimationExplorerHistoryEntry(
                        animationId: existing.animationId,
                        sequenceId: existing.sequenceId,
                        sourceObjectId: live.sourceObjectId ?? existing.sourceObjectId,
                        startedAtMs: existing.startedAtMs,
                        active: true
                    )
                )
            } else if existing.active {
                updatedExisting.append(
                    AnimationExplorerHistoryEntry(
                        animationId: existing.animationId,
                        sequenceId: existing.sequenceId,
                        sourceObjectId: existing.sourceObjectId,
                        startedAtMs: existing.startedAtMs,
                        active: false
                    )
                )
            } else {
                updatedExisting.append(existing)
            }
        }

        var newlyStarted: [AnimationExplorerHistoryEntry] = []
        for key in incomingOrder where !matchedKeys.contains(key) {
            if let live = incomingByKey[key] {
                newlyStarted.append(
                    AnimationExplorerHistoryEntry(
                        animationId: live.animationId,
                        sequenceId: live.sequenceId,
                        sourceObjectId: live.sourceObjectId,
                        startedAtMs: timestampMs,
                        active: true
                    )
                )
            }
        }

        // Keep newest-first ordering (newly started entries first, then prior entries)
        // and cap storage at `maxEntries` (100).
        var combined: [AnimationExplorerHistoryEntry] = []
        combined.reserveCapacity(newlyStarted.count + updatedExisting.count)
        combined.append(contentsOf: newlyStarted.reversed())
        combined.append(contentsOf: updatedExisting)
        if combined.count > Self.maxEntries {
            combined = Array(combined.prefix(Self.maxEntries))
        }
        entries = combined
        return true
    }

    /// Optimistically marks a single animation inactive so Stop / Stop & Revoke
    /// updates the UI immediately before the follow-up `AvatarAnimation` arrives.
    @discardableResult
    public mutating func markAnimationStopped(_ animationId: UUID) -> Bool {
        guard animationId != AnimationExplorerPolicy.zeroUUID else { return false }
        var changed = false
        entries = entries.map { entry in
            if entry.animationId == animationId && entry.active {
                changed = true
                return AnimationExplorerHistoryEntry(
                    animationId: entry.animationId,
                    sequenceId: entry.sequenceId,
                    sourceObjectId: entry.sourceObjectId,
                    startedAtMs: entry.startedAtMs,
                    active: false
                )
            }
            return entry
        }
        return changed
    }

    /// Evicts history if `avatarId` matches the tracked self avatar.
    @discardableResult
    public mutating func evictOnAvatarRemoved(_ avatarId: UUID) -> Bool {
        guard avatarId == selfAvatarId, !entries.isEmpty else { return false }
        entries.removeAll()
        return true
    }

    /// Clears all tracked history on disconnect or session reset.
    public mutating func clearOnDisconnect() {
        entries.removeAll()
        selfAvatarId = nil
    }

    /// Prunes inactive (`active == false`) entries under memory pressure while
    /// retaining currently playing (`active == true`) entries.
    @discardableResult
    public mutating func pruneInactiveForMemoryPressure() -> Int {
        let before = entries.count
        entries.removeAll { !$0.active }
        return before - entries.count
    }
}

/// Pure-Swift projection, ownership detection, filtering, and relative age
/// formatting helpers for the docked Animation Explorer panel.
public enum AnimationExplorerPolicy {
    /// Zero UUID (`00000000-0000-0000-0000-000000000000`), matching SL's `LLUUID::null`.
    public static let zeroUUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    /// Permission bitmask covering all revocable script permissions for `RevokePermissions`.
    public static let allRevocablePermissionsMask: UInt32 = 0xFFFF_FFFF

    /// Normalizes `nil` or `zeroUUID` to `nil`.
    public static func nonZeroUUID(_ uuid: UUID?) -> UUID? {
        guard let uuid, uuid != zeroUUID else { return nil }
        return uuid
    }

    /// Builds display rows from bounded self-avatar animation history, resolving
    /// source object names, owner names, self-ownership (including worn attachments),
    /// decoded `.anim` `basePriority`, blacklist state, and local preview state.
    public static func buildRows(
        entries: [AnimationExplorerHistoryEntry],
        selfId: UUID?,
        sceneObjects: [UUID: AnimationExplorerSceneObjectInfo],
        objectProperties: [UUID: AnimationExplorerObjectPropsInfo],
        objectOwners: [UUID: UUID],
        avatarNames: [UUID: AnimationExplorerAvatarNameInfo],
        activePreviewAnimId: UUID?,
        blacklistedIds: Set<UUID>,
        priorityLookup: (UUID) -> Int?,
        unknownSourceLabel: String
    ) -> [AnimationExplorerRow] {
        let normalizedSelfId = nonZeroUUID(selfId)
        let selfLocalId = normalizedSelfId.flatMap { sceneObjects[$0]?.localId }

        return entries.map { entry in
            let sourceId = nonZeroUUID(entry.sourceObjectId)
            let sceneObj = sourceId.flatMap { sceneObjects[$0] }
            let props = sourceId.flatMap { objectProperties[$0] }
            let isSourceAvatar =
                (sourceId != nil && sourceId == normalizedSelfId)
                    || (sceneObj?.isAvatar == true)
                    || (sourceId.flatMap { avatarNames[$0] } != nil && props == nil && sceneObj == nil)

            let trimmedPropName = props?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let resolvedSourceName: String
            if sourceId == nil {
                resolvedSourceName = unknownSourceLabel
            } else if !trimmedPropName.isEmpty {
                resolvedSourceName = trimmedPropName
            } else if let avatarPreferred = sourceId.flatMap({ avatarNames[$0]?.preferredName }) {
                resolvedSourceName = avatarPreferred
            } else {
                resolvedSourceName = unknownSourceLabel
            }
            let hasKnownSource = sourceId != nil && resolvedSourceName != unknownSourceLabel

            let resolvedOwnerId: UUID?
            if sourceId == nil {
                resolvedOwnerId = nil
            } else if isSourceAvatar {
                resolvedOwnerId = sourceId
            } else {
                resolvedOwnerId = nonZeroUUID(props?.ownerId)
                    ?? nonZeroUUID(sceneObj?.ownerId)
                    ?? sourceId.flatMap { nonZeroUUID(objectOwners[$0]) }
            }

            let isWornBySelf = selfLocalId != nil
                && sceneObj != nil
                && sceneObj?.parentId == selfLocalId
                && selfLocalId != 0
            let isOwnedBySelf = normalizedSelfId != nil && (
                sourceId == normalizedSelfId
                    || resolvedOwnerId == normalizedSelfId
                    || isWornBySelf
            )

            let ownerName: String?
            if resolvedOwnerId == nil || resolvedOwnerId == normalizedSelfId || isSourceAvatar {
                ownerName = nil
            } else {
                ownerName = resolvedOwnerId.flatMap { avatarNames[$0]?.preferredName }
            }

            let canRevokeOrBlacklist = sourceId != nil && sourceId != normalizedSelfId
            let isBlacklisted = sourceId.map { blacklistedIds.contains($0) } ?? false

            return AnimationExplorerRow(
                key: "\(entry.animationId.uuidString.lowercased())_\(entry.sequenceId)_\(entry.startedAtMs)",
                animationId: entry.animationId,
                sequenceId: entry.sequenceId,
                sourceObjectId: sourceId,
                sourceName: resolvedSourceName,
                hasKnownSource: hasKnownSource,
                ownerName: ownerName,
                isOwnedBySelf: isOwnedBySelf,
                isSourceAvatar: isSourceAvatar,
                priority: priorityLookup(entry.animationId),
                active: entry.active,
                startedAtMs: entry.startedAtMs,
                isPreviewing: activePreviewAnimId == entry.animationId,
                isBlacklisted: isBlacklisted,
                canRevokeOrBlacklist: canRevokeOrBlacklist
            )
        }
    }

    /// Filters rows by selected tab and the Hide owned toggle.
    public static func filterRows(
        _ rows: [AnimationExplorerRow],
        tab: AnimationExplorerTab,
        hideOwned: Bool
    ) -> [AnimationExplorerRow] {
        rows.filter { row in
            let matchesTab: Bool
            switch tab {
            case .active:
                matchesTab = row.active
            case .recent:
                matchesTab = true
            }
            let matchesOwnership = !hideOwned || !row.isOwnedBySelf
            return matchesTab && matchesOwnership
        }
    }

    // Mirror cycle 898 / session 1740: parallel
    // missing-animation fetch, Android
    // AnimationExplorerLogic.fetchMissingAnimations
    // (PR #2970, read live @7fc2aa68). Fan out every
    // request before awaiting, await concurrently,
    // onDecoded incrementally per success, per-item
    // errors isolated, cancellation propagates
    // (caller cancellation cancels the fan-out).
    // Nil = Android null Deferred (no fetch issued),
    // throw = failed Result, true = Result.isSuccess.
    // Asset-fetch/drawer caller still owed, disclosed;
    // seam only, no caller claimed.

    /// Fans out `request` for every id in `missingIds` before
    /// awaiting any result, then awaits them concurrently,
    /// invoking `onDecoded` incrementally as each fetch
    /// succeeds. Nil results are skipped, per-item errors are
    /// isolated, and cancellation propagates to the caller.
    public static func fetchMissingAnimations(
        missingIds: [UUID],
        request: @Sendable @escaping (UUID) async throws -> Bool?,
        onDecoded: @Sendable @escaping () -> Void
    ) async throws {
        guard !missingIds.isEmpty else { return }
        // Fan out first: every request is issued before any
        // result is awaited, matching Android's mapNotNull
        // over Deferreds ahead of coroutineScope.
        let pending = missingIds.map { animId in
            Task { try await request(animId) }
        }
        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for task in pending {
                    group.addTask {
                        do {
                            if try await task.value == true {
                                onDecoded()
                            }
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            // Per-item failure isolated: one bad
                            // animation never blocks the others.
                        }
                    }
                }
                try await group.waitForAll()
            }
        } onCancel: {
            for task in pending { task.cancel() }
        }
        try Task.checkCancellation()
    }

    /// Formats a compact relative age label such as `"Just now"`, `"2m ago"`,
    /// `"1h ago"`, `"3d ago"`, or `"—"`.
    public static func formatRelativeAge(startedAtMs: Int64, nowMs: Int64) -> String {
        guard startedAtMs > 0 else { return "—" }
        let deltaSec = max(0, (nowMs - startedAtMs) / 1_000)
        if deltaSec < 60 {
            return "Just now"
        }
        if deltaSec < 3_600 {
            return "\(deltaSec / 60)m ago"
        }
        if deltaSec < 86_400 {
            return "\(deltaSec / 3_600)h ago"
        }
        return "\(deltaSec / 86_400)d ago"
    }
}
