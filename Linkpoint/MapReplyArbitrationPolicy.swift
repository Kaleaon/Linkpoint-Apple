// Linkpoint for iOS — MapBlockReply arbitration between a
// region-name search and a concurrent teleport lookup
// (mirror cycle 563).
//
// Translation of Android PR #579 ("Fix 4 broken main unit tests
// and stabilize flaky core inventory test", merge 38d0bdcf,
// head f8527879, base e00c5c5b, 6 files) — specifically its one
// substantive runtime contract, in ViewerSession's MapBlocks
// handler: while a region search is active, a MapBlockReply
// must not complete a concurrent teleport map-name waiter via
// the canonical sentinel or an empty reply. Previously only a
// reply that itself completed the search was suppressed, so an
// empty reply mid-search failed the teleport lookup. The rest
// of PR #579 is test stabilization plus Locale.ROOT diagnostic
// formatting; the #572 i18n fallback was therefore not needed.
//
// iOS parameters: single-window touch UI — the search sheet and
// a teleport lookup can be in flight together, and this policy
// is stateless, so strict lifecycle stays with the caller: on
// disconnect or backgrounding the caller drops both the search
// and the waiter, and nothing is queued or replayed here.
// Never macOS window/menu parameters.
//
// Credited prior work, not duplicated: cycle 433
// MapSearchTeleportPolicy (wire ids, tile/viewport math, the
// original shouldCompleteMapLookup without search arbitration,
// isBlockOnline). What PR #579 adds and iOS lacked is the
// search-active suppression below. Foundation-only so
// LinkpointCore compiles it and LinkpointTests unit-tests it
// under swift test; the base session's MapBlockReply dispatch
// consumes the decision (live wiring owed, G-563-1). No
// protocol behaviour is invented: MapBlockRequest/MapBlockReply
// stay in the base. UNVERIFIED-ON-APPLE (no Xcode); Appetize
// verdict owed (G-563-2).

import Foundation

/// One decoded MapBlockReply entry, reduced to the fields the
/// arbitration reads.
struct MapReplyBlock: Equatable {
    let x: Int
    let y: Int
    let name: String
    let access: Int

    /// The canonical end-of-reply sentinel: grid (0, 0) with a
    /// blank name. A named (0, 0) block is not a sentinel.
    var isCanonicalSentinel: Bool {
        x == 0 && y == 0
            && name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Search results keep only online blocks: non-blank name,
    /// access neither 254 (down) nor 255 (water) — the same
    /// rule as MapSearchTeleportPolicy.isBlockOnline.
    var isOnline: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && access != 254 && access != 255
    }
}

/// What a MapBlockReply does to a pending teleport map-name
/// waiter. Only the complete* cases may resolve it.
enum MapTeleportWaiterDecision: Equatable {
    case noWaiter
    case completeNoTarget
    case completeMatchedTarget
    case completeSentinel
    case completeEmptyAfterActiveWindow
    case waitSuppressedByActiveSearch
    case waitForReply

    var completesWaiter: Bool {
        switch self {
        case .completeNoTarget, .completeMatchedTarget,
             .completeSentinel, .completeEmptyAfterActiveWindow:
            return true
        case .noWaiter, .waitSuppressedByActiveSearch,
             .waitForReply:
            return false
        }
    }
}

/// The full arbitration of one MapBlockReply packet.
struct MapReplyArbitration: Equatable {
    /// A region search was active when the reply arrived —
    /// including when this very reply completes it.
    let searchWasActive: Bool
    /// The reply carried the canonical sentinel, so the search
    /// completes with its accumulated snapshot.
    let searchCompleted: Bool
    /// Online blocks from this reply matching the search query
    /// (case-insensitive substring), sentinel excluded, keyed
    /// by grid coordinate with the last copy winning.
    let accumulatedSearchBlocks: [MapReplyBlock]
    let teleportDecision: MapTeleportWaiterDecision
}

enum MapReplyArbitrationPolicy {
    /// Arbitrate one MapBlockReply.
    ///
    /// - Parameters:
    ///   - blocks: decoded reply entries, sentinel included.
    ///   - searchQuery: the active region search's query, or
    ///     nil when no search is in flight.
    ///   - teleportTarget: the teleport waiter's region name,
    ///     or nil for an untargeted waiter.
    ///   - hasTeleportWaiter: whether a teleport lookup waits.
    ///   - emptyReplyWindowExpired: true once the map-block
    ///     request active window (3 s, cycle 433) has passed,
    ///     so an empty reply may complete the waiter.
    static func arbitrate(
        blocks: [MapReplyBlock],
        searchQuery: String?,
        teleportTarget: String?,
        hasTeleportWaiter: Bool,
        emptyReplyWindowExpired: Bool
    ) -> MapReplyArbitration {
        let canonicalSentinel = blocks.contains {
            $0.isCanonicalSentinel
        }
        let searchWasActive = searchQuery != nil
        let searchCompleted = searchWasActive && canonicalSentinel
        let accumulated = searchQuery.map {
            accumulatedSearchBlocks(blocks: blocks, query: $0)
        } ?? []

        let decision: MapTeleportWaiterDecision
        if !hasTeleportWaiter {
            decision = .noWaiter
        } else if teleportTarget == nil {
            // Untargeted waiters complete on any reply, even
            // mid-search (Android: target == null).
            decision = .completeNoTarget
        } else if let target = teleportTarget,
                  blocks.contains(where: {
                      $0.name.caseInsensitiveCompare(target)
                          == .orderedSame
                  }) {
            // An exact (case-insensitive) target match completes
            // even while a search is active.
            decision = .completeMatchedTarget
        } else if searchWasActive
            && (canonicalSentinel
                || (blocks.isEmpty
                    && emptyReplyWindowExpired)) {
            // PR #579: sentinel/empty completion is suppressed
            // for the whole life of the search, not only on the
            // reply that completes it.
            decision = .waitSuppressedByActiveSearch
        } else if canonicalSentinel {
            decision = .completeSentinel
        } else if blocks.isEmpty && emptyReplyWindowExpired {
            decision = .completeEmptyAfterActiveWindow
        } else {
            decision = .waitForReply
        }

        return MapReplyArbitration(
            searchWasActive: searchWasActive,
            searchCompleted: searchCompleted,
            accumulatedSearchBlocks: accumulated,
            teleportDecision: decision
        )
    }

    /// Blocks a search accumulates from one reply: sentinel
    /// skipped, online only, name containing the query
    /// case-insensitively (an empty query matches every online
    /// block, as Kotlin's contains("") does), last copy per
    /// grid coordinate winning. The caller merges across
    /// replies and sorts the final snapshot.
    static func accumulatedSearchBlocks(
        blocks: [MapReplyBlock],
        query: String
    ) -> [MapReplyBlock] {
        var result: [MapReplyBlock] = []
        for block in blocks {
            if block.isCanonicalSentinel || !block.isOnline {
                continue
            }
            let matches = query.isEmpty
                || block.name.range(
                    of: query, options: .caseInsensitive
                ) != nil
            guard matches else { continue }
            if let index = result.firstIndex(where: {
                $0.x == block.x && $0.y == block.y
            }) {
                result[index] = block
            } else {
                result.append(block)
            }
        }
        return result
    }
}
