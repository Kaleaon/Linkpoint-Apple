// Mirror cycle 480 (iOS): Android PR #259 merge d92d55df
// "Batch AISv3 link creation and bounded-parallel COF sync"
// (9f +1130/-213, PAT-read), translated to iOS parameters: touch
// single-window outfit sheet (no new surface; 44pt floor credited),
// safe areas unchanged, strict lifecycle — a backgrounded outfit
// switch must not strand duplicate COF work: one plan, one COF
// serial queue (credited AgentWearablesCofSyncPolicy), cancellation
// propagates, never a second background delete pass.
//
// Bounded chunk: the pure contract — AisLinkRequest + 50-link
// chunking (one POST /category/{folderId} per chunk, LLSD links
// array fields), _embedded.links matching (JSON array / UUID-keyed
// map, LLSD entries supplied by the base parser), bounded-parallel
// AIS deletes (default 6) with strictly sequential UDP fallback,
// createLinks fallback, concurrent outfit+COF folder fetch plan,
// COF stale/pending planning and batch-result validation, category
// version merge, round-trip accounting. Live AisClient /
// InventoryRepository / ViewerSession verbs are linkpoint-base
// (U-67), not duplicated in this shell.
//
// Credited prior iOS work, not duplicated: AgentWearablesCofSync
// (COF serial queue, stale-entry selection), AgentWearablesFoundation
// (AT_LINK 24 / AT_LINK_FOLDER 25, base-outfit folder link),
// WearableLinkFetch (50-batch fetch), InventoryTabsSharing bounds,
// SsaShapeSaveBake (cycle 479 COF-adjacent save). No batch
// createLinks/deleteItems contract existed.
//
// Android defects recorded, NOT copied:
//  - PR body claims detachInventoryItem(syncCof=false) dedup; the
//    merge diff contains no such change — not mirrored as fact.
//  - Positional fallback can assign a link id to the wrong request
//    when the server returns a subset without target ids; kept
//    only when counts match, else unmatched stay nil (refresh).
//  - UUID-keyed JSON map iteration order is unspecified; keys are
//    sorted here so matching is deterministic.
//  - deleteItems AIS failure mid-batch (non-405/501) has no partial
//    result; plan keeps per-id slots so base can report partials.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

struct AisLinkRequest: Equatable, Sendable {
    var targetId: String
    var assetType: Int = 24 // AT_LINK
    var invType: Int = 18
    var name: String
    var description: String = ""
}

struct AisParsedLinkEntry: Equatable, Sendable {
    var linkId: String
    var targetId: String?
}

enum AisBatchCofSyncPolicy {
    static let maxLinksPerBatch = 50
    static let defaultDeleteConcurrency = 6
    static let assetLink = 24
    static let assetLinkFolder = 25
    static let contentTypeLlsdXml = "application/llsd+xml"
    static let nullUuid = "00000000-0000-0000-0000-000000000000"

    // MARK: Chunking / payload

    /// Android requires maxLinksPerBatch > 0; invalid input clamps
    /// to 1 rather than trapping a shell on a base-supplied value.
    static func chunks(_ links: [AisLinkRequest],
                       maxPerBatch: Int = maxLinksPerBatch) -> [[AisLinkRequest]] {
        if links.isEmpty { return [] }
        let size = max(1, maxPerBatch)
        return stride(from: 0, to: links.count, by: size).map {
            Array(links[$0 ..< min($0 + size, links.count)])
        }
    }

    /// LLSD `links` array element fields, in wire order:
    /// linked_id / type / inv_type / name / desc.
    static func payloadFields(_ req: AisLinkRequest) -> [(String, String)] {
        [("linked_id", req.targetId), ("type", String(req.assetType)),
         ("inv_type", String(req.invType)), ("name", req.name),
         ("desc", req.description)]
    }

    static func categoryPath(folderId: String) -> String {
        "/category/\(folderId)"
    }

    // MARK: Response matching

    static func isValidLinkId(_ candidate: String?, folderId: String,
                              targetId: String) -> Bool {
        guard let candidate, !candidate.isEmpty else { return false }
        return candidate.caseInsensitiveCompare(folderId) != .orderedSame
            && candidate.caseInsensitiveCompare(targetId) != .orderedSame
    }

    /// Pass 1 match by target_id/linked_id (case-insensitive);
    /// pass 2 positional only when counts match (see header defect).
    /// Never falls back to the request target id.
    static func matchLinkIds(folderId: String,
                             requests: [AisLinkRequest],
                             parsed: [AisParsedLinkEntry],
                             singleFallbackId: String? = nil) -> [String?] {
        if requests.isEmpty { return [] }
        if parsed.isEmpty {
            if requests.count == 1, let singleFallbackId,
               isValidLinkId(singleFallbackId, folderId: folderId,
                             targetId: requests[0].targetId) {
                return [singleFallbackId]
            }
            return Array(repeating: nil, count: requests.count)
        }
        var used = Array(repeating: false, count: parsed.count)
        var matched: [String?] = Array(repeating: nil, count: requests.count)
        for i in requests.indices {
            if let idx = parsed.indices.first(where: {
                !used[$0] && parsed[$0].targetId?.caseInsensitiveCompare(
                    requests[i].targetId
                ) == .orderedSame
            }) {
                used[idx] = true
                if isValidLinkId(parsed[idx].linkId, folderId: folderId,
                                 targetId: requests[i].targetId) {
                    matched[i] = parsed[idx].linkId
                }
            }
        }
        if parsed.count == requests.count {
            for i in requests.indices where matched[i] == nil {
                let idx = (i < parsed.count && !used[i]) ? i
                    : parsed.indices.first(where: { !used[$0] })
                if let idx {
                    used[idx] = true
                    if isValidLinkId(parsed[idx].linkId, folderId: folderId,
                                     targetId: requests[i].targetId) {
                        matched[i] = parsed[idx].linkId
                    }
                }
            }
        }
        return matched
    }

    /// JSON `_embedded.links`: array form, or UUID-keyed map form
    /// (key is the link id when item_id/id absent; keys sorted).
    static func parsedLinksFromJson(_ body: String) -> [AisParsedLinkEntry] {
        guard let data = body.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data))
              as? [String: Any],
              let embedded = root["_embedded"] as? [String: Any],
              let links = embedded["links"] else { return [] }
        func entry(_ obj: [String: Any], key: String?) -> AisParsedLinkEntry? {
            let linkId = (obj["item_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (obj["id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? key.flatMap { $0.isEmpty ? nil : $0 }
            guard let linkId else { return nil }
            let target = (obj["target_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (obj["linked_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return AisParsedLinkEntry(linkId: linkId, targetId: target)
        }
        if let array = links as? [[String: Any]] {
            return array.compactMap { entry($0, key: nil) }
        }
        if let map = links as? [String: Any] {
            return map.keys.sorted().compactMap { key in
                (map[key] as? [String: Any]).flatMap { entry($0, key: key) }
            }
        }
        return []
    }

    /// Single-link create failure carrying the HTTP status
    /// (Android AisHttpException).
    struct HttpError: Error, Equatable {
        var statusCode: Int
    }

    /// Single-link create: blank / target / folder id is an error
    /// carrying the HTTP status (Android AisHttpException).
    static func singleLinkOutcome(statusCode: Int, linkId: String?,
                                  folderId: String, targetId: String)
        -> Result<String, HttpError> {
        guard isValidLinkId(linkId, folderId: folderId, targetId: targetId),
              let linkId else {
            return .failure(HttpError(statusCode: statusCode))
        }
        return .success(linkId)
    }

    // MARK: Fallback / concurrency plans

    enum Transport: Equatable, Sendable { case ais, udpSequential }

    /// withFallback: AIS absent, or capability-unavailable 405/501,
    /// routes to strictly sequential UDP. Other statuses surface.
    static func transport(aisAvailable: Bool, aisStatus: Int?) -> Transport? {
        if !aisAvailable { return .udpSequential }
        guard let aisStatus else { return .ais }
        if aisStatus == 405 || aisStatus == 501 { return .udpSequential }
        return nil
    }

    /// AIS delete waves bounded by maxConcurrency (coerced >= 1,
    /// default 6); UDP waves are singletons in original order.
    /// Results keep input order regardless of completion order.
    static func deleteWaves(itemIds: [String], transport: Transport,
                            maxConcurrency: Int = defaultDeleteConcurrency)
        -> [[String]] {
        if itemIds.isEmpty { return [] }
        let width = transport == .ais ? max(1, maxConcurrency) : 1
        return stride(from: 0, to: itemIds.count, by: width).map {
            Array(itemIds[$0 ..< min($0 + width, itemIds.count)])
        }
    }

    /// Category versions merge by max per category, across chunks
    /// and across parallel deletes alike.
    static func mergeVersions(_ maps: [[String: Int]]) -> [String: Int] {
        var merged: [String: Int] = [:]
        for map in maps {
            for (cat, ver) in map {
                merged[cat] = max(merged[cat] ?? ver, ver)
            }
        }
        return merged
    }

    /// Outfit-switch round trips: was 2 + D + N + 1 serial; now
    /// 1 (concurrent fetch) + ceil(D/6) deletes + 1 batch create
    /// (per 50-link chunk). Empty sides cost nothing.
    static func roundTrips(deletes: Int, links: Int,
                           fetchNeeded: Bool = true) -> Int {
        let deleteTrips = deletes == 0 ? 0
            : (deletes + defaultDeleteConcurrency - 1) / defaultDeleteConcurrency
        let createTrips = links == 0 ? 0
            : (links + maxLinksPerBatch - 1) / maxLinksPerBatch
        return (fetchNeeded ? 1 : 0) + deleteTrips + createTrips
    }

    // MARK: Concurrent folder fetch

    enum FetchPlan: Equatable, Sendable {
        case none, outfitOnly, cofOnly, concurrent
    }

    static func fetchPlan(folderId: String, cofId: String?,
                          loaded: Set<String>) -> FetchPlan {
        let needOutfit = !loaded.contains(folderId)
        let needCof = cofId.map {
            $0 != folderId && !loaded.contains($0)
        } ?? false
        switch (needOutfit, needCof) {
        case (true, true): return .concurrent
        case (true, false): return .outfitOnly
        case (false, true): return .cofOnly
        case (false, false): return .none
        }
    }

    // MARK: COF planning

    struct CofEntry: Equatable {
        var id: String
        var assetType: Int
        var assetId: String?
    }

    /// Stale = replaced (id, or AT_LINK assetId) plus, when a base
    /// outfit folder is set, every AT_LINK_FOLDER entry; distinct,
    /// first-seen order, deleted in one bounded-parallel pass.
    static func staleLinkIds(existingCof: [CofEntry],
                             replacedItemIds: Set<String>,
                             hasBaseOutfitFolder: Bool) -> [String] {
        var seen = Set<String>()
        var stale: [String] = []
        for entry in existingCof {
            let replaced = !replacedItemIds.isEmpty
                && (replacedItemIds.contains(entry.id)
                    || (entry.assetType == assetLink
                        && entry.assetId.map { replacedItemIds.contains($0) } == true))
            let oldFolder = hasBaseOutfitFolder && entry.assetType == assetLinkFolder
            if (replaced || oldFolder) && seen.insert(entry.id).inserted {
                stale.append(entry.id)
            }
        }
        return stale
    }

    struct PendingItem: Equatable {
        var targetId: String
        var effectiveAssetType: Int
        var invType: Int
        var name: String
        var description: String
        var flags: Int
    }

    /// Pending links deduped against existing COF ids / AT_LINK
    /// assetIds and within the batch; wearable-ish effective types
    /// 5/13 link as invType 18, else the resolved invType. The
    /// base-outfit folder link (AT_LINK_FOLDER, invType 8, desc "")
    /// rides the same batch, last.
    static func pendingLinks(existingCof: [CofEntry],
                             items: [PendingItem],
                             baseOutfitFolder: (id: String, name: String)?)
        -> [AisLinkRequest] {
        var existing = Set<String>()
        for entry in existingCof {
            existing.insert(entry.id)
            if entry.assetType == assetLink, let assetId = entry.assetId {
                existing.insert(assetId)
            }
        }
        var pending: [AisLinkRequest] = []
        for item in items where existing.insert(item.targetId).inserted {
            let linkInvType = (item.effectiveAssetType == 5
                || item.effectiveAssetType == 13) ? 18 : item.invType
            pending.append(AisLinkRequest(
                targetId: item.targetId, assetType: assetLink,
                invType: linkInvType, name: item.name,
                description: item.description
            ))
        }
        if let baseOutfitFolder {
            pending.append(AisLinkRequest(
                targetId: baseOutfitFolder.id, assetType: assetLinkFolder,
                invType: 8, name: baseOutfitFolder.name, description: ""
            ))
        }
        return pending
    }

    enum BatchSlot: Equatable, Sendable {
        case created(linkId: String)
        case needsRefresh // empty / null / target / COF id returned
        case invalidUuid(String)
    }

    static func batchSlot(returnedId: String?, targetId: String,
                          cofId: String) -> BatchSlot {
        let trimmed = (returnedId ?? "").trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .needsRefresh }
        guard UUID(uuidString: trimmed) != nil else {
            return .invalidUuid(trimmed)
        }
        if trimmed.caseInsensitiveCompare(nullUuid) == .orderedSame
            || trimmed.caseInsensitiveCompare(targetId) == .orderedSame
            || trimmed.caseInsensitiveCompare(cofId) == .orderedSame {
            return .needsRefresh
        }
        return .created(linkId: trimmed)
    }

    /// Batch create error routing: cancellation propagates; a 2xx
    /// AisHttpException means "created, id unknown" -> refresh COF,
    /// not failure; anything else is the first-create error.
    enum BatchErrorRoute: Equatable, Sendable {
        case propagateCancellation, refreshOnly, failure
    }

    static func batchErrorRoute(isCancellation: Bool,
                                aisStatus: Int?) -> BatchErrorRoute {
        if isCancellation { return .propagateCancellation }
        if let aisStatus, (200 ... 299).contains(aisStatus) {
            return .refreshOnly
        }
        return .failure
    }
}
