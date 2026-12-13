// Mirror cycle 500 (iOS): Android PR #291 "Batch
// FetchInventoryDescendents2 requests with level-order BFS"
// (merge 5bdff57c, head db416028, base d92d55df, 13f +796/-217),
// translated to iOS parameters: touch single-window inventory /
// outfit sheets (no new surface), safe areas unchanged, strict
// lifecycle/background limits — chunks run sequentially, the
// single-folder fallback is bounded, cancellation propagates
// and is never converted into a retry, and nothing here holds
// a background task or retries on its own after suspension.
// iOS sandbox/entitlements untouched (no new capability).
//
// Bounded chunk: the pure contract — 12-folder deduped chunking
// of FetchInventoryDescendents2 with the exact LLSD entry shape
// (folder_id / owner_id / fetch_folders / fetch_items /
// sort_order 1), require-all vs best-effort verdicts, bounded
// per-folder fallback when a simulator returns a subset,
// ensure-loaded gating (already-loaded / connected / 3s caps
// wait / capability), level-order BFS #RLV hydration waves that
// pack the known skeleton densely then discover newly revealed
// subfolders wave by wave, outfit-screen COF+My-Outfits single
// batch (load vs refresh), and wear-outfit batching with
// best-effort COF. Live ViewerSession / LLSD / HTTP execution
// is linkpoint-base (U-67), not duplicated in this shell; this
// policy only plans and judges, the base executes.
//
// Credited prior iOS work, not duplicated: cycle 495
// InventoryFetchFallbackPolicy (AIS->UDP fallback, breaker,
// dedupe/TTL — a different transport), cycle 480
// AisBatchCofSyncPolicy (50-link AIS batches, COF serial queue),
// cycle 456 RlvaSharedFolderPolicy (visible shared subfolders
// the BFS walks), cycle 483 InventoryParentBatchSortPolicy
// (live merge of fetched folders), cycle 499
// InventoryRecentGivePolicy (unloaded-folder count).
//
// Android defects recorded, NOT copied:
//  - Extra/unrequested folders in a response were marked loaded
//    and recorded as known. Here only requested-and-returned
//    folders count; extras are reported and ignored.
//  - COF id == My Outfits id was queued twice. Here deduped.
//  - Best-effort batch silently dropped omitted folders. Here
//    the verdict names them.
//  - Missing-folder error carried no ids. Here structured.
//  - wearOutfitFolder need-COF-only path let ensureCofLoaded
//    throw uncaught. Here every path resolves to a verdict.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed.

import Foundation

/// One LLSD `folders` entry of a FetchInventoryDescendents2
/// POST, exactly as Android encodes it (sort_order 1).
struct InventoryFolderFetchEntry: Equatable {
    var folderId: String
    var ownerId: String
    var fetchFolders: Bool = true
    var fetchItems: Bool = true
    var sortOrder: Int = 1
}

enum InventoryBatchMode: Equatable {
    case requireAll
    case bestEffort
}

enum InventoryBatchVerdict: Equatable {
    case complete(returned: [String])
    case retrySingles([String])
    case failedMissing([String])
    case bestEffortMissing(returned: [String], missing: [String])
}

enum InventoryEnsureDecision: Equatable {
    case alreadyLoaded
    case fetch([String])
    case notConnected
    case waitForCapabilities(seconds: Double)
    case capabilityMissing
}

enum InventoryWearPlan: Equatable {
    case none
    case outfitOnly(String)
    case cofOnly(String)
    case batch([String])
}

enum InventoryWearFailureResolution: Equatable {
    case continueBestEffort
    case retryOutfitOnly(String)
}

enum InventoryBatchFetchPolicy {
    static let batchSize = 12
    static let capability = "FetchInventoryDescendents2"
    static let capsWaitSeconds: Double = 3
    static let missingFolderMessage =
        "Inventory service did not return the requested folder."
    static let outfitLoadErrorKey = "inventory.outfit_folders.load_error"
    static let outfitRefreshErrorKey =
        "inventory.outfit_folders.refresh_error"
    static let wearOutfitErrorKey = "inventory.outfit.load_error"

    static func normalized(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in ids {
            let id = raw.trimmingCharacters(in: .whitespaces)
            if id.isEmpty { continue }
            if seen.insert(id.lowercased()).inserted { out.append(id) }
        }
        return out
    }

    static func chunks(_ folderIds: [String]) -> [[String]] {
        let ids = normalized(folderIds)
        if ids.isEmpty { return [] }
        return stride(from: 0, to: ids.count, by: batchSize).map {
            Array(ids[$0..<min($0 + batchSize, ids.count)])
        }
    }

    static func entries(_ chunk: [String],
                        ownerId: String) -> [InventoryFolderFetchEntry] {
        normalized(chunk).map {
            InventoryFolderFetchEntry(folderId: $0, ownerId: ownerId)
        }
    }

    static func maxRequests(_ folderIds: [String]) -> Int {
        chunks(folderIds).reduce(0) {
            $0 + 1 + ($1.count > 1 ? $1.count : 0)
        }
    }

    static func verdict(requested: [String], returnedIds: [String],
                        mode: InventoryBatchMode,
                        isRetrySingle: Bool = false)
        -> InventoryBatchVerdict {
        let req = normalized(requested)
        let returned = Set(normalized(returnedIds).map { $0.lowercased() })
        let got = req.filter { returned.contains($0.lowercased()) }
        let missing = req.filter { !returned.contains($0.lowercased()) }
        if missing.isEmpty { return .complete(returned: got) }
        switch mode {
        case .bestEffort:
            return .bestEffortMissing(returned: got, missing: missing)
        case .requireAll:
            if req.count == 1 || isRetrySingle {
                return .failedMissing(missing)
            }
            return .retrySingles(missing)
        }
    }

    static func extraReturned(requested: [String],
                              returnedIds: [String]) -> [String] {
        let req = Set(normalized(requested).map { $0.lowercased() })
        return normalized(returnedIds).filter {
            !req.contains($0.lowercased())
        }
    }

    static func recordKnownIds(requested: [String],
                               returnedIds: [String],
                               childCategoryIds: [String],
                               itemIds: [String]) -> [String] {
        let req = Set(normalized(requested).map { $0.lowercased() })
        let got = normalized(returnedIds).filter {
            req.contains($0.lowercased())
        }
        return normalized(got + childCategoryIds + itemIds)
    }

    static func ensureDecision(folderIds: [String],
                               loaded: Set<String>,
                               connected: Bool,
                               capabilityPresent: Bool,
                               capabilitiesPending: Bool)
        -> InventoryEnsureDecision {
        let loadedKeys = Set(loaded.map { $0.lowercased() })
        let unloaded = normalized(folderIds).filter {
            !loadedKeys.contains($0.lowercased())
        }
        if unloaded.isEmpty { return .alreadyLoaded }
        if !connected { return .notConnected }
        if !capabilityPresent && capabilitiesPending {
            return .waitForCapabilities(seconds: capsWaitSeconds)
        }
        if !capabilityPresent { return .capabilityMissing }
        return .fetch(unloaded)
    }

    static func outfitScreenFolderIds(cofId: String?,
                                      myOutfitsId: String?,
                                      loaded: Set<String>?) -> [String] {
        var ids: [String] = []
        let loadedKeys = loaded.map { Set($0.map { $0.lowercased() }) }
        for candidate in [cofId, myOutfitsId] {
            guard let id = candidate else { continue }
            if let keys = loadedKeys, keys.contains(id.lowercased()) {
                continue
            }
            ids.append(id)
        }
        return normalized(ids)
    }

    static func outfitScreenErrorKey(refresh: Bool) -> String {
        refresh ? outfitRefreshErrorKey : outfitLoadErrorKey
    }

    static func wearPlan(folderId: String, cofId: String?,
                         loaded: Set<String>) -> InventoryWearPlan {
        let keys = Set(loaded.map { $0.lowercased() })
        let needOutfit = !keys.contains(folderId.lowercased())
        let needCof = cofId.map {
            $0.lowercased() != folderId.lowercased()
                && !keys.contains($0.lowercased())
        } ?? false
        switch (needOutfit, needCof) {
        case (true, true): return .batch([folderId, cofId!])
        case (true, false): return .outfitOnly(folderId)
        case (false, true): return .cofOnly(cofId!)
        case (false, false): return .none
        }
    }

    static func resolveWearBatchFailure(folderId: String,
                                        loadedAfter: Set<String>)
        -> InventoryWearFailureResolution {
        let keys = Set(loadedAfter.map { $0.lowercased() })
        if keys.contains(folderId.lowercased()) {
            return .continueBestEffort
        }
        return .retryOutfitOnly(folderId)
    }

    static func shouldPropagateCancellation(_ isCancellation: Bool) -> Bool {
        isCancellation
    }
}

struct InventoryBfsWave: Equatable {
    var folderIds: [String]
    var unloadedIds: [String]
    var batches: [[String]]
}

struct InventoryBfsHydrationPlanner: Equatable {
    let rootId: String
    let includeDescendants: Bool
    private(set) var discovered: Set<String> = []
    private(set) var expanded: Set<String> = []
    private(set) var frontier: [String]
    private var pendingWave: [String] = []

    init(rootId: String, includeDescendants: Bool) {
        self.rootId = rootId
        self.includeDescendants = includeDescendants
        self.frontier = [rootId]
        self.discovered = [rootId.lowercased()]
    }

    mutating func nextWave(children: [String: [String]],
                           loaded: Set<String>) -> InventoryBfsWave? {
        if frontier.isEmpty { return nil }
        var wave: [String] = []
        if !includeDescendants {
            if expanded.insert(rootId.lowercased()).inserted {
                wave = [rootId]
            }
        } else {
            var queue = frontier
            while !queue.isEmpty {
                let id = queue.removeFirst()
                if !expanded.insert(id.lowercased()).inserted { continue }
                wave.append(id)
                for child in children[id] ?? [] {
                    if discovered.insert(child.lowercased()).inserted {
                        queue.append(child)
                    }
                }
            }
        }
        pendingWave = wave
        let loadedKeys = Set(loaded.map { $0.lowercased() })
        let unloaded = wave.filter { !loadedKeys.contains($0.lowercased()) }
        return InventoryBfsWave(
            folderIds: wave, unloadedIds: unloaded,
            batches: InventoryBatchFetchPolicy.chunks(unloaded))
    }

    mutating func finishWave(childrenAfterFetch: [String: [String]]) {
        var next: [String] = []
        if includeDescendants {
            for id in pendingWave {
                for child in childrenAfterFetch[id] ?? [] {
                    if discovered.insert(child.lowercased()).inserted {
                        next.append(child)
                    }
                }
            }
        }
        pendingWave = []
        frontier = next
    }
}
