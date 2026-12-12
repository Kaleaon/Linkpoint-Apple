// InventoryRecordSkipPolicy.swift — Mirror cycle 432 (iOS leg, STAGED).
//
// Contract mirror of Android commit
// 4c662201f22ef8ec7eb7eeae84860309bdd7b9d6 "fix(inventory): skip
// ID-less inventory records instead of failing the fetch"
// (parent d51a1c1951203e99bb7db9a1a4cc79b89e9739df, 3 files,
// +101/-17: core ViewerSession + SessionRobustnessTest, shell
// ViewerHost), expressed in iOS parameters: touch / single-window /
// safe-area shell, strict app lifecycle and background limits,
// sandbox/entitlements. Pure policy only — iOS has no live
// FetchInventoryDescendents2 LLSD parser to wire into yet (see
// INVENTORY-RECORD-SKIP-IOS.md). UNVERIFIED-ON-APPLE (no Xcode
// here; Apple proof pending).
//
// Semantics pinned from the Android diff, not invented:
//  - One malformed FetchInventoryDescendents2 record (item / child
//    folder / folder without an ID, or under the wrong parent)
//    previously threw IOException out of the whole folder load
//    (the 2.0.36 fatal, fingerprint 5f65089e). Bad records are now
//    skipped and counted; good items/folders still land.
//  - A folder record that is not a map, or whose "folder_id" is
//    not a UUID, is skipped whole (its categories/items are not
//    processed). Missing / non-list "categories" or "items" now
//    reads as empty instead of throwing "incomplete listing" and
//    does NOT count as a skipped record.
//  - A child folder ("categories" entry) that is not a map or
//    whose "category_id" is not a UUID is skipped; a missing /
//    non-UUID "parent_id" defaults to the containing folder, and
//    a present parent different from the containing folder is
//    skipped (wrong parent).
//  - An item that is not a map or whose "item_id" is not a UUID
//    is skipped; parent defaulting / wrong-parent rules match
//    child folders. Surviving items sort by lowercased name.
//  - After the loop, if any record was skipped, one telemetry
//    event fires — category "inventory", code
//    "INVENTORY_RECORD_SKIPPED", message "Skipped N malformed
//    inventory record(s) without a usable ID/parent" — BEFORE the
//    requested-folder check, so it fires even if that then throws.
//  - Only a response missing the requested folder entirely stays
//    an error: "Inventory service did not return the requested
//    folder." A requested folder present with every item skipped
//    is success with an empty item list. A response with no
//    folder list at all (pre-existing, unchanged) errors with
//    "Inventory service returned no folder list."
//  - Shell: the active-error bug-report title is code+category
//    only, "[<code>] <category>" (matching
//    ErrorRecoveryComponents); the old ": <message prefix, 72
//    chars>" suffix split one failure into two fingerprints.
//    Message and details ("attempts=...; details=...") unchanged.
//
// Android gaps mirrored as-is, flagged not fixed (see doc):
// duplicate folder records overwrite that folder's item list
// while child-folder updates append; a skipped record's reason
// (no ID vs wrong parent vs non-map) is not distinguished in
// telemetry; non-UUID string IDs count as ID-less; missing /
// non-list categories/items silently read as empty (can clear /
// prune on merge); the zero UUID is NOT rejected as a folder /
// category / item ID (a zero parent_id is a wrong-parent skip);
// no dedupe (duplicate items both kept; duplicate categories
// last-wins only at store merge).
//
// Caller contract (Android store semantics, wiring-time): still
// fatal before this policy — no FetchInventoryDescendents2 cap,
// HTTP error, non-map response, absent "folders". If evaluate
// returns an errorMessage (requested folder absent, including
// because its own record was skipped) the caller must throw /
// surface it BEFORE any store update — sibling folders parsed
// in the same response do NOT land. On success, merge replaces
// each returned folder's item list, marks it loaded, and prunes
// known children the response did not return (so a skipped
// known child is removed). Partial-field defaults are unchanged
// from before this commit; a missing / zero asset ID yields a
// null asset ID and the item is kept. Telemetry is one call,
// no UI notice, silent if no telemetry manager is wired.

import Foundation

public enum InventoryRecordSkipPolicy {
    // MARK: - Pinned strings (from the Android diff)

    public static let telemetryCategory = "inventory"
    public static let telemetryCode = "INVENTORY_RECORD_SKIPPED"
    public static let noFolderListMessage =
        "Inventory service returned no folder list."
    public static let requestedFolderMissingMessage =
        "Inventory service did not return the requested folder."

    public static func telemetryMessage(skippedRecords: Int) -> String {
        "Skipped \(skippedRecords) malformed inventory record(s) " +
            "without a usable ID/parent"
    }

    /// Bug-report title: code+category only, never the message.
    public static func bugReportTitle(code: String,
                                      category: String) -> String {
        "[\(code)] \(category)"
    }

    // MARK: - Input records (LLSD shape, abstracted)

    /// One "categories" entry. `isMap == false` models a non-map
    /// LLSD value; a nil ID models a missing / non-UUID
    /// "category_id"; a nil parent models missing / non-UUID
    /// "parent_id" (defaults to the containing folder).
    public struct CategoryRecord: Equatable {
        public var isMap: Bool
        public var categoryID: UUID?
        public var parentID: UUID?
        public init(isMap: Bool = true, categoryID: UUID?,
                    parentID: UUID? = nil) {
            self.isMap = isMap
            self.categoryID = categoryID
            self.parentID = parentID
        }
    }

    /// One "items" entry; same modelling as CategoryRecord.
    /// `name` is carried only for the lowercased-name sort.
    public struct ItemRecord: Equatable {
        public var isMap: Bool
        public var itemID: UUID?
        public var parentID: UUID?
        public var name: String
        public init(isMap: Bool = true, itemID: UUID?,
                    parentID: UUID? = nil, name: String) {
            self.isMap = isMap
            self.itemID = itemID
            self.parentID = parentID
            self.name = name
        }
    }

    /// One top-level folder record. Nil `categories` / `items`
    /// models a missing or non-list value (reads as empty, not
    /// a skip). Nil `folderID` models missing / non-UUID
    /// "folder_id" (whole record skipped).
    public struct FolderRecord: Equatable {
        public var isMap: Bool
        public var folderID: UUID?
        public var categories: [CategoryRecord]?
        public var items: [ItemRecord]?
        public init(isMap: Bool = true, folderID: UUID?,
                    categories: [CategoryRecord]? = nil,
                    items: [ItemRecord]? = nil) {
            self.isMap = isMap
            self.folderID = folderID
            self.categories = categories
            self.items = items
        }
    }

    // MARK: - Outcome

    public struct Telemetry: Equatable {
        public var category: String
        public var code: String
        public var message: String
    }

    public struct Outcome: Equatable {
        /// Accepted child-folder IDs, in response order (appends
        /// across duplicate folder records, as on Android).
        public var folderUpdates: [UUID]
        /// Surviving items per folder, sorted by lowercased
        /// name; a duplicate folder record overwrites its entry.
        public var itemsByFolder: [UUID: [ItemRecord]]
        public var skippedRecords: Int
        /// Present iff skippedRecords > 0, even on error.
        public var telemetry: Telemetry?
        /// Non-nil when the fetch stays an error (no folder list,
        /// or requested folder absent from the survivors).
        public var errorMessage: String?

        public var isSuccess: Bool { errorMessage == nil }
    }

    // MARK: - Evaluation (mirrors ViewerSession fetch exactly)

    /// `folderRecords == nil` models a response with no folder
    /// list. Otherwise bad records are skipped, never thrown.
    public static func evaluate(
        folderRecords: [FolderRecord]?,
        requestedFolderID: UUID
    ) -> Outcome {
        guard let folderRecords else {
            return Outcome(folderUpdates: [], itemsByFolder: [:],
                           skippedRecords: 0, telemetry: nil,
                           errorMessage: noFolderListMessage)
        }
        var folderUpdates: [UUID] = []
        var itemsByFolder: [UUID: [ItemRecord]] = [:]
        var skippedRecords = 0
        for record in folderRecords {
            guard record.isMap, let folderID = record.folderID else {
                skippedRecords += 1
                continue
            }
            for category in record.categories ?? [] {
                guard category.isMap,
                      let categoryID = category.categoryID else {
                    skippedRecords += 1
                    continue
                }
                let categoryParentID = category.parentID ?? folderID
                guard categoryParentID == folderID else {
                    skippedRecords += 1
                    continue
                }
                folderUpdates.append(categoryID)
            }
            var surviving: [ItemRecord] = []
            for item in record.items ?? [] {
                guard item.isMap, item.itemID != nil else {
                    skippedRecords += 1
                    continue
                }
                let itemParentID = item.parentID ?? folderID
                guard itemParentID == folderID else {
                    skippedRecords += 1
                    continue
                }
                surviving.append(item)
            }
            itemsByFolder[folderID] = surviving.sorted {
                $0.name.lowercased() < $1.name.lowercased()
            }
        }
        let telemetry = skippedRecords > 0
            ? Telemetry(category: telemetryCategory,
                        code: telemetryCode,
                        message: telemetryMessage(
                            skippedRecords: skippedRecords
                        ))
            : nil
        let errorMessage = itemsByFolder[requestedFolderID] == nil
            ? requestedFolderMissingMessage : nil
        return Outcome(folderUpdates: folderUpdates,
                       itemsByFolder: itemsByFolder,
                       skippedRecords: skippedRecords,
                       telemetry: telemetry,
                       errorMessage: errorMessage)
    }
}
