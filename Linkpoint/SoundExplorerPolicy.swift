// Linkpoint — pure-Swift Sound Explorer policy: bounded sound history buffer,
// repeat deduplication, filter predicates, and pause-log snapshot selection.
//
// Kept free of UIKit / AVFoundation / SwiftUI imports so `LinkpointCore`
// compiles and tests cleanly under `swift test`.

import Foundation

/// Source category for a tracked in-world sound entry.
enum SoundExplorerSourceKind: String, CaseIterable, Equatable, Sendable {
    case avatar
    case object
}

/// Playback mode for a tracked in-world sound entry.
enum SoundExplorerPlaybackKind: String, CaseIterable, Equatable, Sendable {
    case triggered
    case looping
    case attached
}

/// One active or recently stopped in-world sound entry tracked by `InWorldAudioEngine`.
struct SoundExplorerEntry: Identifiable, Equatable, Sendable {
    let id: String
    let soundId: UUID
    let objectId: UUID
    let ownerId: UUID?
    var ownerName: String?
    var objectName: String?
    var position: BinauralHrtfMixerPolicy.Vec3?
    let channel: InWorldAudioChannel
    let sourceKind: SoundExplorerSourceKind
    let playbackKind: SoundExplorerPlaybackKind
    var isPlaying: Bool
    var repeatCount: Int
    let startedAtMs: Int64
    var lastTriggeredAtMs: Int64
    var stoppedAtMs: Int64?
    var activeChannelId: Int?

    var hasValidPosition: Bool {
        position?.isFinite == true
    }

    var displayOwnerLabel: String {
        if let ownerName {
            let trimmed = ownerName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        if let ownerId {
            return String(ownerId.uuidString.prefix(8))
        }
        return ""
    }

    var displayObjectLabel: String {
        if let objectName {
            let trimmed = objectName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return String(objectId.uuidString.prefix(8))
    }
}

/// Filter and pause-log state matching Firestorm `floater_NACL_explore_sounds.xml`.
struct SoundExplorerFilter: Equatable, Sendable {
    var showAvatars: Bool = true
    var showObjects: Bool = true
    var showRepeatedAssets: Bool = true
    var pauseLog: Bool = false
}

/// Bounded ring-style history buffer for active and recently stopped in-world sounds.
///
/// Enforces a fixed entry cap (`defaultCapacity = 200`), evicting the oldest
/// stopped entry first (falling back to the oldest entry if all entries are
/// currently active) so memory stays bounded in dense regions.
struct SoundExplorerHistoryBuffer: Equatable, Sendable {
    static let defaultCapacity: Int = 200
    static let publishIntervalSeconds: TimeInterval = 0.25

    let capacity: Int
    private(set) var entries: [SoundExplorerEntry] = []
    private var nextSequence: UInt64 = 1

    init(capacity: Int = SoundExplorerHistoryBuffer.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    /// Records a newly started triggered or attached sound in bounded history.
    @discardableResult
    mutating func recordStart(
        soundId: UUID,
        objectId: UUID,
        ownerId: UUID?,
        ownerName: String?,
        objectName: String?,
        position: BinauralHrtfMixerPolicy.Vec3?,
        channel: InWorldAudioChannel,
        sourceKind: SoundExplorerSourceKind,
        playbackKind: SoundExplorerPlaybackKind,
        isPlaying: Bool,
        activeChannelId: Int?,
        atMs: Int64
    ) -> SoundExplorerEntry {
        let priorMaxRepeat = entries
            .filter { $0.soundId == soundId }
            .map(\.repeatCount)
            .max() ?? 0
        let repeatCount = priorMaxRepeat + 1
        let sequence = nextSequence
        nextSequence &+= 1
        let entryId = "sound-\(sequence)-\(soundId.uuidString.lowercased())"

        let normalizedOwnerName = Self.normalizedLabel(ownerName)
        let normalizedObjectName = Self.normalizedLabel(objectName)
        let validPosition = (position?.isFinite == true) ? position : nil

        let entry = SoundExplorerEntry(
            id: entryId,
            soundId: soundId,
            objectId: objectId,
            ownerId: ownerId,
            ownerName: normalizedOwnerName,
            objectName: normalizedObjectName,
            position: validPosition,
            channel: channel,
            sourceKind: sourceKind,
            playbackKind: playbackKind,
            isPlaying: isPlaying,
            repeatCount: repeatCount,
            startedAtMs: atMs,
            lastTriggeredAtMs: atMs,
            stoppedAtMs: isPlaying ? nil : atMs,
            activeChannelId: isPlaying ? activeChannelId : nil
        )

        evictIfNeeded()
        entries.append(entry)
        return entry
    }

    /// Marks the active entry bound to `channelId` as stopped.
    mutating func markStopped(channelId: Int, atMs: Int64) {
        for idx in entries.indices where entries[idx].activeChannelId == channelId {
            entries[idx].isPlaying = false
            entries[idx].activeChannelId = nil
            entries[idx].stoppedAtMs = atMs
        }
    }

    /// Marks all active entries whose `soundId` appears in `soundIds` as stopped.
    mutating func markStopped(soundIds: Set<UUID>, atMs: Int64) {
        guard !soundIds.isEmpty else { return }
        for idx in entries.indices where entries[idx].isPlaying && soundIds.contains(entries[idx].soundId) {
            entries[idx].isPlaying = false
            entries[idx].activeChannelId = nil
            entries[idx].stoppedAtMs = atMs
        }
    }

    /// Marks every currently playing entry as stopped (e.g. on engine reset).
    mutating func markAllStopped(atMs: Int64) {
        for idx in entries.indices where entries[idx].isPlaying {
            entries[idx].isPlaying = false
            entries[idx].activeChannelId = nil
            entries[idx].stoppedAtMs = atMs
        }
    }

    /// Removes all recorded history entries.
    mutating func clear() {
        entries.removeAll()
    }

    /// Returns a deterministically sorted snapshot: active sounds first,
    /// then newest `lastTriggeredAtMs` descending, tie-broken by `id`.
    var snapshot: [SoundExplorerEntry] {
        entries.sorted { lhs, rhs in
            if lhs.isPlaying != rhs.isPlaying {
                return lhs.isPlaying && !rhs.isPlaying
            }
            if lhs.lastTriggeredAtMs != rhs.lastTriggeredAtMs {
                return lhs.lastTriggeredAtMs > rhs.lastTriggeredAtMs
            }
            return lhs.id > rhs.id
        }
    }

    private mutating func evictIfNeeded() {
        while entries.count >= capacity {
            if let stoppedIndex = entries.firstIndex(where: { !$0.isPlaying }) {
                entries.remove(at: stoppedIndex)
            } else {
                entries.removeFirst()
            }
        }
    }

    private static func normalizedLabel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Pure-Swift filtering and pause-log selection policy for `SoundExplorerView`.
enum SoundExplorerPolicy {
    /// Filters sound entries according to avatar/object toggles and repeat deduplication.
    static func filter(
        entries: [SoundExplorerEntry],
        filter: SoundExplorerFilter
    ) -> [SoundExplorerEntry] {
        var seenSoundIds: Set<UUID> = []
        var result: [SoundExplorerEntry] = []
        result.reserveCapacity(entries.count)

        for entry in entries {
            switch entry.sourceKind {
            case .avatar:
                if !filter.showAvatars { continue }
            case .object:
                if !filter.showObjects { continue }
            }

            if !filter.showRepeatedAssets {
                if seenSoundIds.contains(entry.soundId) {
                    continue
                }
                seenSoundIds.insert(entry.soundId)
            }
            result.append(entry)
        }
        return result
    }

    /// Selects either the frozen pause-log snapshot or live entries and applies `filter`.
    static func displayedEntries(
        liveEntries: [SoundExplorerEntry],
        frozenEntries: [SoundExplorerEntry]?,
        filter: SoundExplorerFilter
    ) -> [SoundExplorerEntry] {
        let source = (filter.pauseLog ? frozenEntries : nil) ?? liveEntries
        return Self.filter(entries: source, filter: filter)
    }
}
