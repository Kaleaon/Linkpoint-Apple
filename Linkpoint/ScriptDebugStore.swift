// ScriptDebugStore.swift — Pure-Swift models and @MainActor @Observable store
// for the tabbed Script Debug Console (`CHAT_TYPE_DEBUG_MSG` + optional
// `llOwnerSay`) and Script Info (`LandResources` / `AttachmentResources`).

import Foundation
import Observation

/// Integer region coordinates for a scripted object emitting debug output.
public struct ScriptDebugCoordinates: Equatable, Hashable, Sendable {
    public let x: Int
    public let y: Int
    public let z: Int

    public init(x: Int, y: Int, z: Int) {
        self.x = x
        self.y = y
        self.z = z
    }

    public init(positionX: Float, positionY: Float, positionZ: Float) {
        self.x = Int(positionX.rounded())
        self.y = Int(positionY.rounded())
        self.z = Int(positionZ.rounded())
    }

    /// Formats region coordinates while respecting RLVa `@showloc=n` location hiding.
    public func formatted(hideLocation: Bool) -> String {
        if hideLocation {
            return "(hidden)"
        }
        return "(\(x), \(y), \(z))"
    }
}

/// One captured runtime LSL script debug or `llOwnerSay` entry.
public struct ScriptDebugEntry: Identifiable, Equatable, Sendable {
    public let id: Int64
    public let objectId: UUID
    public let ownerId: UUID?
    public let objectName: String
    public let message: String
    public let timestampMs: Int64
    public let coordinates: ScriptDebugCoordinates?
    public let isOwnerSay: Bool

    public init(
        id: Int64,
        objectId: UUID,
        ownerId: UUID? = nil,
        objectName: String,
        message: String,
        timestampMs: Int64,
        coordinates: ScriptDebugCoordinates? = nil,
        isOwnerSay: Bool = false
    ) {
        self.id = id
        self.objectId = objectId
        self.ownerId = ownerId
        self.objectName = objectName
        self.message = message
        self.timestampMs = timestampMs
        self.coordinates = coordinates
        self.isOwnerSay = isOwnerSay
    }
}

/// Aggregated per-object tab metadata for the Script Debug Console.
public struct ScriptDebugObjectTab: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let objectName: String
    public let coordinates: ScriptDebugCoordinates?
    public let entryCount: Int
    public let latestTimestampMs: Int64

    public init(
        id: UUID,
        objectName: String,
        coordinates: ScriptDebugCoordinates?,
        entryCount: Int,
        latestTimestampMs: Int64
    ) {
        self.id = id
        self.objectName = objectName
        self.coordinates = coordinates
        self.entryCount = entryCount
        self.latestTimestampMs = latestTimestampMs
    }

    /// Formats the tab label with region coordinates, redacting coordinates under RLVa `@showloc=n`.
    public func displayTitle(hideLocation: Bool) -> String {
        let baseName = objectName.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = baseName.isEmpty ? id.uuidString : baseName
        guard let coordinates else { return label }
        return "\(label) \(coordinates.formatted(hideLocation: hideLocation))"
    }
}

/// Per-object script memory and URL usage returned by `LandResources` or `AttachmentResources`.
public struct ScriptResourceObjectItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let memoryBytes: Int
    public let urlCount: Int
    public let location: String?

    public init(
        id: UUID,
        name: String,
        memoryBytes: Int,
        urlCount: Int,
        location: String? = nil
    ) {
        self.id = id
        self.name = name
        self.memoryBytes = max(0, memoryBytes)
        self.urlCount = max(0, urlCount)
        self.location = location
    }
}

/// Script memory and URL resource totals for either the current parcel or worn attachments.
public struct ScriptResourceBudget: Equatable, Sendable {
    public let available: Bool
    public let usedMemoryBytes: Int
    public let availableMemoryBytes: Int
    public let usedUrls: Int
    public let availableUrls: Int
    public let objects: [ScriptResourceObjectItem]

    public init(
        available: Bool,
        usedMemoryBytes: Int = 0,
        availableMemoryBytes: Int = 0,
        usedUrls: Int = 0,
        availableUrls: Int = 0,
        objects: [ScriptResourceObjectItem] = []
    ) {
        self.available = available
        self.usedMemoryBytes = max(0, usedMemoryBytes)
        self.availableMemoryBytes = max(0, availableMemoryBytes)
        self.usedUrls = max(0, usedUrls)
        self.availableUrls = max(0, availableUrls)
        self.objects = objects
    }

    public static let unavailable = ScriptResourceBudget(available: false)

    /// Total memory budget (used + available) in bytes.
    public var totalMemoryBytes: Int {
        usedMemoryBytes + availableMemoryBytes
    }

    /// Total URL budget (used + available).
    public var totalUrls: Int {
        usedUrls + availableUrls
    }

    /// Formats a byte count in human-readable KB or MB units.
    public static func formatMemoryBytes(_ bytes: Int) -> String {
        let clamped = max(0, bytes)
        if clamped >= 1_048_576 {
            let mb = Double(clamped) / 1_048_576.0
            return String(format: "%.1f MB", mb)
        }
        let kb = Double(clamped) / 1024.0
        if clamped % 1024 == 0 {
            return "\(clamped / 1024) KB"
        }
        return String(format: "%.1f KB", kb)
    }
}

/// Snapshot of parcel and worn-attachment script resource usage.
public struct ScriptInfoSnapshot: Equatable, Sendable {
    public let parcelName: String?
    public let parcel: ScriptResourceBudget
    public let attachments: ScriptResourceBudget
    public let updatedAtMs: Int64
    public let errorMessage: String?

    public init(
        parcelName: String?,
        parcel: ScriptResourceBudget,
        attachments: ScriptResourceBudget,
        updatedAtMs: Int64,
        errorMessage: String? = nil
    ) {
        self.parcelName = parcelName
        self.parcel = parcel
        self.attachments = attachments
        self.updatedAtMs = updatedAtMs
        self.errorMessage = errorMessage
    }

    public static func unavailable(updatedAtMs: Int64 = 0, errorMessage: String? = nil) -> ScriptInfoSnapshot {
        ScriptInfoSnapshot(
            parcelName: nil,
            parcel: .unavailable,
            attachments: .unavailable,
            updatedAtMs: updatedAtMs,
            errorMessage: errorMessage
        )
    }
}

/// `@MainActor @Observable` store owning the bounded Script Debug Console ring buffer,
/// per-object tab state, `llOwnerSay` routing preference, and Script Info resource summaries.
@MainActor
@Observable
public final class ScriptDebugStore {
    public nonisolated static let defaultMaxEntries = 500
    public nonisolated static let routeOwnerSayDefaultsKey = "linkpoint.script_debug.route_owner_say"

    public let maxEntries: Int

    /// Retained debug + `llOwnerSay` entries in chronological order, capped at `maxEntries`.
    public private(set) var retainedEntries: [ScriptDebugEntry] = []

    /// Active tab selection (`nil` = All tab, non-nil = specific object UUID).
    public var selectedObjectId: UUID?

    /// Count of unread runtime `CHAT_TYPE_DEBUG_MSG` errors since the console was last viewed.
    public private(set) var unreadErrorCount: Int = 0

    /// True while the Script Debug Console view is currently visible on screen.
    public private(set) var isConsoleVisible: Bool = false

    /// When enabled, `llOwnerSay` messages are also shown in the Script Debug Console.
    public var routeOwnerSayToConsole: Bool {
        didSet {
            userDefaults?.set(routeOwnerSayToConsole, forKey: Self.routeOwnerSayDefaultsKey)
            reconcileSelectedObjectTab()
        }
    }

    /// Active `linkpoint_base` capabilities probed on the connected session.
    public private(set) var capabilities: LinkpointBaseCapabilities = .none

    /// Latest Script Info snapshot (`LandResources` + `AttachmentResources`).
    public private(set) var scriptInfo: ScriptInfoSnapshot?

    /// True while a Script Info refresh is in flight.
    public private(set) var isLoadingScriptInfo: Bool = false

    /// Non-nil when the last Script Info refresh failed or was unavailable.
    public private(set) var scriptInfoError: String?

    @ObservationIgnored public var onClearRemoteDebugLog: (() -> Void)?
    @ObservationIgnored public var onRefreshScriptInfo: (() async -> ScriptInfoSnapshot?)?

    @ObservationIgnored private let userDefaults: UserDefaults?
    @ObservationIgnored private var lastSeenEntryId: Int64 = 0
    @ObservationIgnored private var clearedBeforeEntryId: Int64 = 0
    @ObservationIgnored private var clearedObjectBeforeEntryId: [UUID: Int64] = [:]

    public init(
        maxEntries: Int = defaultMaxEntries,
        userDefaults: UserDefaults? = .standard
    ) {
        self.maxEntries = max(1, maxEntries)
        self.userDefaults = userDefaults
        self.routeOwnerSayToConsole = userDefaults?.bool(forKey: Self.routeOwnerSayDefaultsKey) ?? false
    }

    /// Entries visible under the current `routeOwnerSayToConsole` setting.
    public var visibleEntries: [ScriptDebugEntry] {
        if routeOwnerSayToConsole {
            return retainedEntries
        }
        return retainedEntries.filter { !$0.isOwnerSay }
    }

    /// Per-object tabs derived from `visibleEntries`, sorted by most recent activity.
    public var objectTabs: [ScriptDebugObjectTab] {
        var grouped: [UUID: (name: String, coords: ScriptDebugCoordinates?, count: Int, latestTs: Int64)] = [:]
        for entry in visibleEntries {
            if let existing = grouped[entry.objectId] {
                let updatedName = entry.objectName.isEmpty ? existing.name : entry.objectName
                let updatedCoords = entry.coordinates ?? existing.coords
                grouped[entry.objectId] = (
                    name: updatedName,
                    coords: updatedCoords,
                    count: existing.count + 1,
                    latestTs: max(existing.latestTs, entry.timestampMs)
                )
            } else {
                grouped[entry.objectId] = (
                    name: entry.objectName,
                    coords: entry.coordinates,
                    count: 1,
                    latestTs: entry.timestampMs
                )
            }
        }
        return grouped.map { id, info in
            ScriptDebugObjectTab(
                id: id,
                objectName: info.name,
                coordinates: info.coords,
                entryCount: info.count,
                latestTimestampMs: info.latestTs
            )
        }
        .sorted { lhs, rhs in
            if lhs.latestTimestampMs != rhs.latestTimestampMs {
                return lhs.latestTimestampMs > rhs.latestTimestampMs
            }
            return lhs.objectName.localizedCaseInsensitiveCompare(rhs.objectName) == .orderedAscending
        }
    }

    /// Entries for either the All tab (`objectId == nil`) or a specific object tab.
    public func entries(for objectId: UUID?) -> [ScriptDebugEntry] {
        guard let objectId else { return visibleEntries }
        return visibleEntries.filter { $0.objectId == objectId }
    }

    /// Updates probed bridge capabilities.
    public func updateCapabilities(_ capabilities: LinkpointBaseCapabilities) {
        self.capabilities = capabilities
    }

    /// Ingests incoming script debug entries, enforcing mute filtering, clear watermarks,
    /// deduplication by entry ID, and bounded ring-buffer capping.
    public func ingest(
        _ incoming: [ScriptDebugEntry],
        isMuted: (UUID?, String?) -> Bool = { _, _ in false }
    ) {
        let filtered = incoming.filter { entry in
            guard entry.id > clearedBeforeEntryId else { return false }
            if let objectClearedBefore = clearedObjectBeforeEntryId[entry.objectId],
               entry.id <= objectClearedBefore {
                return false
            }
            if isMuted(entry.objectId, entry.objectName) {
                return false
            }
            if let ownerId = entry.ownerId, isMuted(ownerId, nil) {
                return false
            }
            return true
        }

        var byId: [Int64: ScriptDebugEntry] = [:]
        byId.reserveCapacity(retainedEntries.count + filtered.count)
        for existing in retainedEntries {
            if !isMuted(existing.objectId, existing.objectName),
               !(existing.ownerId.map { isMuted($0, nil) } ?? false) {
                byId[existing.id] = existing
            }
        }

        var newlyArrivedErrors = 0
        var maxIncomingId = lastSeenEntryId
        for entry in filtered {
            byId[entry.id] = entry
            if entry.id > lastSeenEntryId {
                if !entry.isOwnerSay {
                    newlyArrivedErrors += 1
                }
                if entry.id > maxIncomingId {
                    maxIncomingId = entry.id
                }
            }
        }

        lastSeenEntryId = maxIncomingId
        let sorted = byId.values.sorted { lhs, rhs in
            if lhs.id != rhs.id {
                return lhs.id < rhs.id
            }
            return lhs.timestampMs < rhs.timestampMs
        }
        if sorted.count > maxEntries {
            retainedEntries = Array(sorted.suffix(maxEntries))
        } else {
            retainedEntries = sorted
        }

        if isConsoleVisible {
            unreadErrorCount = 0
        } else if newlyArrivedErrors > 0 {
            unreadErrorCount += newlyArrivedErrors
        }

        reconcileSelectedObjectTab()
    }

    /// Convenience overload filtering directly through `ResidentMuteStore`.
    func ingest(_ incoming: [ScriptDebugEntry], muteStore: ResidentMuteStore) {
        ingest(incoming) { id, name in
            muteStore.isMuted(agentId: id, name: name)
        }
    }

    /// Marks the Script Debug Console as visible or hidden, clearing unread badge when opened.
    public func setConsoleVisible(_ visible: Bool) {
        isConsoleVisible = visible
        if visible {
            unreadErrorCount = 0
        }
    }

    /// Marks all current debug errors as read.
    public func markConsoleRead() {
        unreadErrorCount = 0
    }

    /// Focuses a specific object's tab (used by `LSLEditorSheetView` shortcut).
    /// Matches by `id` first, falling back to case-insensitive `fallbackName` if needed.
    public func focusObject(id: UUID?, fallbackName: String? = nil) {
        if let id {
            selectedObjectId = id
            return
        }
        if let fallbackName = fallbackName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !fallbackName.isEmpty,
           let matched = objectTabs.first(where: {
               $0.objectName.localizedCaseInsensitiveCompare(fallbackName) == .orderedSame
           }) {
            selectedObjectId = matched.id
            return
        }
        selectedObjectId = nil
    }

    /// Clears either all entries (`objectId == nil`) or entries for a single object tab.
    public func clear(objectId: UUID? = nil) {
        if let objectId {
            let maxObjectId = retainedEntries
                .filter { $0.objectId == objectId }
                .map(\.id)
                .max() ?? lastSeenEntryId
            clearedObjectBeforeEntryId[objectId] = max(
                clearedObjectBeforeEntryId[objectId] ?? 0,
                maxObjectId
            )
            retainedEntries.removeAll { $0.objectId == objectId }
            if selectedObjectId == objectId {
                selectedObjectId = nil
            }
        } else {
            let maxId = max(lastSeenEntryId, retainedEntries.map(\.id).max() ?? 0)
            clearedBeforeEntryId = max(clearedBeforeEntryId, maxId)
            clearedObjectBeforeEntryId.removeAll()
            retainedEntries.removeAll()
            unreadErrorCount = 0
            selectedObjectId = nil
            onClearRemoteDebugLog?()
        }
    }

    /// Formats visible entries for clipboard copy/export, redacting region coordinates
    /// when RLVa `hideLocation` is active (`@showloc=n`).
    public func exportText(for objectId: UUID?, hideLocation: Bool) -> String {
        let rows = entries(for: objectId)
        guard !rows.isEmpty else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return rows.map { entry in
            let timestamp = formatter.string(
                from: Date(timeIntervalSince1970: Double(entry.timestampMs) / 1000.0)
            )
            let coordPart = entry.coordinates.map { " \($0.formatted(hideLocation: hideLocation))" } ?? ""
            let tag = entry.isOwnerSay ? "[llOwnerSay] " : ""
            return "[\(timestamp)] \(entry.objectName)\(coordPart): \(tag)\(entry.message)"
        }
        .joined(separator: "\n")
    }

    /// Refreshes parcel and worn-attachment script resource usage via `LandResources` /
    /// `AttachmentResources`, surfacing an honest unavailable state when unsupported.
    public func refreshScriptInfo(nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) async {
        guard capabilities.scriptResourceInfo else {
            isLoadingScriptInfo = false
            scriptInfo = .unavailable(updatedAtMs: nowMs)
            scriptInfoError = nil
            return
        }
        guard let fetcher = onRefreshScriptInfo else {
            isLoadingScriptInfo = false
            scriptInfo = .unavailable(updatedAtMs: nowMs)
            scriptInfoError = nil
            return
        }
        isLoadingScriptInfo = true
        scriptInfoError = nil
        let result = await fetcher()
        isLoadingScriptInfo = false
        if let result {
            scriptInfo = result
            scriptInfoError = result.errorMessage
        } else {
            scriptInfo = .unavailable(updatedAtMs: nowMs)
            scriptInfoError = nil
        }
    }

    /// Resets per-session debug logs and Script Info state on disconnect while keeping preferences.
    public func resetForDisconnect() {
        retainedEntries.removeAll()
        selectedObjectId = nil
        unreadErrorCount = 0
        lastSeenEntryId = 0
        clearedBeforeEntryId = 0
        clearedObjectBeforeEntryId.removeAll()
        capabilities = .none
        scriptInfo = nil
        isLoadingScriptInfo = false
        scriptInfoError = nil
    }

    private func reconcileSelectedObjectTab() {
        guard let selectedObjectId else { return }
        // Keep focused tab if it has visible entries; otherwise leave it intact
        // when explicitly focused from LSLEditorSheetView until the user switches tabs.
        if !visibleEntries.isEmpty,
           !visibleEntries.contains(where: { $0.objectId == selectedObjectId }),
           retainedEntries.isEmpty {
            self.selectedObjectId = nil
        }
    }
}
