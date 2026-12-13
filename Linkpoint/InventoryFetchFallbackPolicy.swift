// Mirror cycle 495 (iOS): Android PR #159 AIS -> UDP inventory
// fallback + circuit breaker + FetchInventoryDescendents,
// translated to iOS parameters: touch single-window inventory
// sheet (no new surface), safe areas unchanged, strict
// lifecycle/background limits — all timing here is injected
// monotonic seconds, so a suspended app cannot stretch a
// cooldown, a probe lease, or a freshness TTL past its bound
// when it resumes; nothing in this policy holds a background
// task or retries on its own. iOS sandbox/entitlements are
// untouched (no new capability, no file access).
//
// Bounded chunk: the pure contract — fallback decision per AIS
// failure kind, circuit breaker (threshold / cooldown /
// single half-open probe with a lease), in-flight dedupe,
// success TTL, generation-guarded idempotent replay, owner +
// sort-order pass-through into every UDP batch, and >255
// folder batching with no silent truncation. Live AIS cap /
// UDP circuit execution is linkpoint-base (U-67), not
// duplicated in this shell; this policy only decides and
// plans, the base executes.
//
// Android defects recorded, NOT copied:
//  - No TTL: a completed fetch was replayable forever. Here a
//    success is fresh for `freshnessTtlSeconds` only.
//  - Non-idempotent replay: a stale completion could clear or
//    re-drive a newer request. Here every begin() issues a
//    generation ticket; completions with a stale generation
//    are ignored, and re-asking for the fallback plan under
//    the same ticket returns the same batches without
//    re-recording the breaker failure.
//  - No dedupe: identical concurrent fetches each hit AIS.
//    Here they join the one in-flight request.
//  - Owner/sort hardcoded: here both ride the request into
//    the identity key and into every UDP batch verbatim.
//  - take(255) truncation: folders past 255 silently vanished.
//    Here they batch 255-per-message until exhausted.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

/// One inventory descendents fetch, as the shell asks for it.
/// `sortOrder` is the wire sort value, passed through verbatim
/// (this policy never invents or rewrites sort semantics).
struct InventoryFetchRequest: Equatable {
    var folderIds: [String]
    var ownerId: String
    var sortOrder: Int32
    var fetchFolders: Bool = true
    var fetchItems: Bool = true

    /// Trimmed, empties dropped, case-insensitive duplicates
    /// removed keeping first occurrence and order.
    var normalizedFolderIds: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in folderIds {
            let id = raw.trimmingCharacters(in: .whitespaces)
            if id.isEmpty { continue }
            if seen.insert(id.lowercased()).inserted { out.append(id) }
        }
        return out
    }

    /// Dedupe/TTL identity: owner, sort, flags, and the folder
    /// set (order-insensitive). A different owner or sort is a
    /// different request and never joins or reuses another's.
    var identityKey: String {
        let folders = normalizedFolderIds.map { $0.lowercased() }
            .sorted().joined(separator: ",")
        return [ownerId.lowercased(), String(sortOrder),
                fetchFolders ? "1" : "0", fetchItems ? "1" : "0",
                folders].joined(separator: "|")
    }
}

/// How an AIS fetch failed, classified by the base executor.
enum AisFetchFailure: Equatable {
    /// No AIS capability was seeded for this session.
    case notConfigured
    case transport
    case timeout
    case malformedResponse
    case cancelled
    case http(status: Int)
}

/// One UDP FetchInventoryDescendents message worth of folders,
/// with the request's owner and sort order carried verbatim.
struct UdpInventoryFetchBatch: Equatable {
    var ownerId: String
    var sortOrder: Int32
    var folderIds: [String]
    var fetchFolders: Bool
    var fetchItems: Bool
}

enum InventoryFetchRoute: Equatable {
    case ais
    case udpFallback([UdpInventoryFetchBatch])
    /// An identical request is already running; join it.
    case joinInFlight
    /// An identical request succeeded within the TTL.
    case freshCached
    case emptyRequest
}

/// Generation guard: only the ticket issued by the latest
/// begin() for a key may complete or fail that request.
struct InventoryFetchTicket: Equatable {
    var key: String
    var generation: Int
}

enum AisAdmission: Equatable {
    case allowed
    /// Half-open: this one request probes AIS recovery.
    case probe
    case denied(retryAfterSeconds: Double)
}

/// Consecutive-failure breaker with cooldown and a single
/// leased half-open probe. All times are injected monotonic
/// seconds; the lease means a probe stranded by suspension
/// or process death cannot wedge the breaker half-open.
struct AisCircuitBreaker: Equatable {
    var failureThreshold: Int = 3
    var cooldownSeconds: Double = 60
    var probeLeaseSeconds: Double = 30

    private(set) var consecutiveFailures: Int = 0
    private(set) var openUntil: Double?
    private(set) var probeDeadline: Double?

    var isOpen: Bool { openUntil != nil }

    mutating func admit(now: Double) -> AisAdmission {
        guard let until = openUntil else { return .allowed }
        if now < until {
            return .denied(retryAfterSeconds: until - now)
        }
        if let deadline = probeDeadline, now < deadline {
            return .denied(retryAfterSeconds: deadline - now)
        }
        probeDeadline = now + probeLeaseSeconds
        return .probe
    }

    mutating func recordSuccess() {
        consecutiveFailures = 0
        openUntil = nil
        probeDeadline = nil
    }

    /// Returns true when this failure opened (or re-opened)
    /// the breaker. A failed probe re-opens immediately.
    @discardableResult
    mutating func recordFailure(now: Double) -> Bool {
        consecutiveFailures += 1
        let wasProbe = probeDeadline != nil
        if wasProbe || consecutiveFailures >= max(1, failureThreshold) {
            openUntil = now + cooldownSeconds
            probeDeadline = nil
            return true
        }
        return false
    }
}

enum InventoryFetchFallbackPolicy {
    /// FolderData blocks per UDP message; larger requests
    /// batch, never truncate.
    static let maxFoldersPerUdpBatch = 255
    /// How long a success suppresses an identical re-fetch.
    static let freshnessTtlSeconds: Double = 30

    /// UDP can only help when AIS itself is unavailable.
    /// Auth/client errors and cancellation must surface, not
    /// be masked by a fallback that would fail the same way.
    static func shouldFallback(_ failure: AisFetchFailure) -> Bool {
        switch failure {
        case .notConfigured, .transport, .timeout, .malformedResponse:
            return true
        case .cancelled:
            return false
        case .http(let status):
            return status == 404 || status == 405 || status == 410
                || status == 501 || status >= 500
        }
    }

    /// Only fallback-worthy failures count against AIS health;
    /// an auth rejection says nothing about AIS availability.
    static func countsTowardBreaker(_ failure: AisFetchFailure) -> Bool {
        shouldFallback(failure)
    }

    /// Every normalized folder, in request order, chunked at
    /// `maxFoldersPerUdpBatch`; owner/sort/flags verbatim.
    static func udpBatches(
        _ request: InventoryFetchRequest
    ) -> [UdpInventoryFetchBatch] {
        let folders = request.normalizedFolderIds
        if folders.isEmpty { return [] }
        return stride(from: 0, to: folders.count,
                      by: maxFoldersPerUdpBatch).map { start in
            UdpInventoryFetchBatch(
                ownerId: request.ownerId,
                sortOrder: request.sortOrder,
                folderIds: Array(folders[start ..< min(
                    start + maxFoldersPerUdpBatch, folders.count
                )]),
                fetchFolders: request.fetchFolders,
                fetchItems: request.fetchItems
            )
        }
    }
}

/// Stateful coordinator: breaker + in-flight dedupe + TTL +
/// replay guard. One per session; the base executor drives
/// AIS/UDP and reports outcomes back under the ticket.
struct InventoryFetchCoordinator: Equatable {
    var breaker = AisCircuitBreaker()
    var freshnessTtlSeconds: Double =
        InventoryFetchFallbackPolicy.freshnessTtlSeconds

    private(set) var inFlightGenerations: [String: Int] = [:]
    private(set) var completedAt: [String: Double] = [:]
    private var aisInFlight: Set<String> = []
    private var fallbackIssued: Set<String> = []
    private var nextGeneration: Int = 0

    mutating func begin(
        _ request: InventoryFetchRequest, now: Double
    ) -> (route: InventoryFetchRoute, ticket: InventoryFetchTicket?) {
        if request.normalizedFolderIds.isEmpty {
            return (.emptyRequest, nil)
        }
        let key = request.identityKey
        pruneExpired(now: now)
        if completedAt[key] != nil {
            return (.freshCached, nil)
        }
        if inFlightGenerations[key] != nil {
            return (.joinInFlight, nil)
        }
        nextGeneration += 1
        let ticket = InventoryFetchTicket(key: key,
                                          generation: nextGeneration)
        inFlightGenerations[key] = ticket.generation
        switch breaker.admit(now: now) {
        case .allowed, .probe:
            aisInFlight.insert(key)
            return (.ais, ticket)
        case .denied:
            fallbackIssued.insert(key)
            return (.udpFallback(
                InventoryFetchFallbackPolicy.udpBatches(request)
            ), ticket)
        }
    }

    /// AIS failed under `ticket`: returns the UDP plan when
    /// fallback applies, nil when it does not (auth/client/
    /// cancelled — caller then calls `failed`) or when the
    /// ticket is stale. Idempotent per ticket: a repeat call
    /// returns the same plan without re-recording the failure.
    /// The ticket stays live so the UDP leg completes under it.
    mutating func aisFailed(
        _ ticket: InventoryFetchTicket,
        request: InventoryFetchRequest,
        failure: AisFetchFailure,
        now: Double
    ) -> [UdpInventoryFetchBatch]? {
        guard inFlightGenerations[ticket.key] == ticket.generation
        else { return nil }
        if fallbackIssued.contains(ticket.key) {
            return InventoryFetchFallbackPolicy.udpBatches(request)
        }
        guard aisInFlight.contains(ticket.key) else { return nil }
        guard InventoryFetchFallbackPolicy.shouldFallback(failure)
        else { return nil }
        if InventoryFetchFallbackPolicy.countsTowardBreaker(failure) {
            breaker.recordFailure(now: now)
        }
        aisInFlight.remove(ticket.key)
        fallbackIssued.insert(ticket.key)
        return InventoryFetchFallbackPolicy.udpBatches(request)
    }

    /// Success under `ticket` starts the freshness TTL. A UDP
    /// success does not reset the AIS breaker — only an AIS
    /// success proves AIS recovered. Stale tickets are ignored.
    @discardableResult
    mutating func succeeded(_ ticket: InventoryFetchTicket,
                            now: Double) -> Bool {
        guard inFlightGenerations[ticket.key] == ticket.generation
        else { return false }
        if aisInFlight.contains(ticket.key) {
            breaker.recordSuccess()
        }
        clear(ticket.key)
        completedAt[ticket.key] = now
        return true
    }

    /// Terminal failure: clears in-flight state, caches
    /// nothing, so an explicit retry may begin immediately.
    @discardableResult
    mutating func failed(_ ticket: InventoryFetchTicket) -> Bool {
        guard inFlightGenerations[ticket.key] == ticket.generation
        else { return false }
        clear(ticket.key)
        return true
    }

    func isFresh(_ request: InventoryFetchRequest,
                 now: Double) -> Bool {
        guard let done = completedAt[request.identityKey]
        else { return false }
        return now - done < freshnessTtlSeconds
    }

    private mutating func clear(_ key: String) {
        inFlightGenerations[key] = nil
        aisInFlight.remove(key)
        fallbackIssued.remove(key)
    }

    private mutating func pruneExpired(now: Double) {
        completedAt = completedAt.filter {
            now - $0.value < freshnessTtlSeconds
        }
    }
}
