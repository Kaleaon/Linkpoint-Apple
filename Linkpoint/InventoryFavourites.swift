// Linkpoint for iOS — inventory favourites + filter tabs
// (mirror cycle 140, pc be19cf5b slice 3).
//
// The pc's Inventory.kt slice (local twin c257520, tree
// ac5a4e02): `PcInventoryFilterTab` (ALL / FAVOURITES /
// TEXTURES / OBJECTS / WEARABLES / MEDIA / SCRIPTS / OTHER),
// `inventoryItemMatchesTab`, `filterInventoryTreeByTab` (pure
// tree transform — folders survive only on a kept item's path),
// and `PcInventoryFavourites` (per-install id set, one id per
// line, fail-open load, atomic save). The panel wires a
// JToggleButton tab row above the tree, a "★ Favourite" button,
// a "★ " prefix on starred rows, and the tab filter composed
// after the text filter.
//
// The pc asset-type numbers are mirrored verbatim (pc
// `inventoryAssetTypeLabel`: 0 Texture, 1 Sound, 2 Calling
// card, 3 Landmark, 5 Clothing, 6 Object, 7 Notecard, 10
// Script, 13 Body part, 20 Animation, 21 Gesture, 24 Link,
// 25 Folder link, 49 Mesh, 56 Settings, 57 Material):
// TEXTURES = 0/57, OBJECTS = 6/49, WEARABLES = 5/13, MEDIA =
// 1/20/21, SCRIPTS = 10, OTHER = everything else. The
// official viewer's LLAssetType governs the numbers; the pc
// slice is the target that pins them here (57 = Material,
// AT_MATERIAL in the current viewer).
//
// iOS parameters honoured here (never a copy of the pc Swing
// panel):
// - Touch-first, single-window phone/tablet: the tab row is a
//   horizontally scrolling pill row (the 8 tabs never fit a
//   phone width side by side), not a ButtonGroup; 44 pt touch
//   floor; Dynamic Type via system fonts.
// - Persistence is per-account UserDefaults (the
//   AnimeshPreferences pattern — one key per grid + avatar
//   name), not the pc's user.dir text file: a phone has no
//   stable user.dir, and a favourites set is per-account
//   viewer state, like the animesh prefs. The v1 serialised
//   format is kept byte-identical to the pc's
//   (`# linkpoint-inventory-favourites v1` + one UUID per
//   line, sorted) so the format — and the parse — is shared
//   and vector-testable; only the store differs.
// - The filter is the flat-snapshot translation of the pc's
//   tree transform: the iOS workspace has no tree —
//   `InventoryActionLogic.resolveVisibleEntries` returns one
//   folder's children (or the global search). A folder
//   survives a non-ALL tab only when its subtree contains a
//   kept item (the pc's "folders survive only on a kept
//   item's path", spelled with the snapshot's
//   `subtreeFolderIds`); items are kept by
//   `inventoryItemMatchesTab` (+ the favourites set for the
//   FAVOURITES tab). The text search still composes first —
//   the tab filter applies to the already text-filtered
//   entries, exactly as the pc composes
//   `filterInventoryTreeByTab(filterInventoryTree(tree,
//   query), tab, favourites)`.
// - The selected tab is in-memory view state only (the pc
//   keeps it in a panel field too — never persisted).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import Foundation

// MARK: - Filter tabs (pc PcInventoryFilterTab, verbatim)

/// Inventory filter tabs (pc `PcInventoryFilterTab`):
/// ALL is today's behaviour; FAVOURITES keeps only starred
/// items (and the folders on their path); the type tabs keep
/// one asset family. Labels are the pc's, verbatim — including
/// the "★ " prefix on FAVOURITES and the "Sound & Anim" media
/// label.
enum InventoryFilterTab: String, CaseIterable, Identifiable {
    case all = "All"
    case favourites = "★ Favourites"
    case textures = "Textures"
    case objects = "Objects"
    case wearables = "Wearables"
    case media = "Sound & Anim"
    case scripts = "Scripts"
    case other = "Other"

    var id: String { rawValue }

    /// The pc label, verbatim.
    var label: String { rawValue }
}

/// True when [item] belongs to [tab]'s family (ALL always
/// true; FAVOURITES is handled by [filterVisibleEntries] —
/// the pc's `inventoryItemMatchesTab` returns true for both
/// ALL and FAVOURITES and lets the caller apply the set).
func inventoryItemMatchesTab(_ item: InventoryItemInfo, tab: InventoryFilterTab) -> Bool {
    switch tab {
    case .all, .favourites:
        return true
    case .textures:
        return item.assetType == 0 || item.assetType == 57
    case .objects:
        return item.assetType == 6 || item.assetType == 49
    case .wearables:
        return item.assetType == 5 || item.assetType == 13
    case .media:
        return item.assetType == 1 || item.assetType == 20 || item.assetType == 21
    case .scripts:
        return item.assetType == 10
    case .other:
        return ![0, 57, 6, 49, 5, 13, 1, 20, 21, 10].contains(item.assetType)
    }
}

/// The flat-snapshot translation of the pc's
/// `filterInventoryTreeByTab`: keep only items matching [tab]
/// (and, for FAVOURITES, only [favouriteIds]); folders survive
/// only when their subtree contains a kept item. ALL returns
/// [entries] unchanged.
func filterVisibleEntries(
    _ entries: InventoryVisibleEntries,
    state: InventorySnapshot,
    tab: InventoryFilterTab,
    favouriteIds: Set<UUID>
) -> InventoryVisibleEntries {
    if tab == .all { return entries }
    func keep(_ item: InventoryItemInfo) -> Bool {
        inventoryItemMatchesTab(item, tab: tab)
            && (tab != .favourites || favouriteIds.contains(item.id))
    }
    let keptItems = entries.items.filter { keep($0) }
    if entries.folders.isEmpty {
        return InventoryVisibleEntries(
            isGlobalSearch: entries.isGlobalSearch,
            folders: [],
            items: keptItems
        )
    }
    var foldersWithKeptItems = Set<UUID>()
    for (folderId, folderItems) in state.items {
        guard folderItems.contains(where: keep) else { continue }
        var current: UUID? = folderId
        while let cur = current, foldersWithKeptItems.insert(cur).inserted {
            current = state.folders[cur]?.parentId
        }
    }
    return InventoryVisibleEntries(
        isGlobalSearch: entries.isGlobalSearch,
        folders: entries.folders.filter { foldersWithKeptItems.contains($0.id) },
        items: keptItems
    )
}

// MARK: - Favourites (pc PcInventoryFavourites, verbatim format)

/// Inventory favourites (pc `PcInventoryFavourites`): a
/// per-account set of item ids, starred from the Inventory
/// workspace. The serialised format is the pc's, verbatim —
/// `# linkpoint-inventory-favourites v1` + one canonical UUID
/// per line, sorted — so the format is shared; only the store
/// differs (per-account UserDefaults here, a user.dir text
/// file on the pc). Favourites are a viewer convenience, not
/// grid state — a bridge-local set by design.
enum InventoryFavourites {
    static let header = "# linkpoint-inventory-favourites v1"

    static func serialize(_ ids: Set<UUID>) -> String {
        var out = header + "\n"
        for id in ids.map({ $0.uuidString }).sorted() {
            out += id + "\n"
        }
        return out
    }

    /// Fail-open parse: blank lines, `#` comment lines and
    /// unparseable lines are skipped, never fatal — a corrupt
    /// store means no favourites, never a broken workspace.
    static func parse(_ text: String?) -> Set<UUID> {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        var out = Set<UUID>()
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            if let id = UUID(uuidString: trimmed) {
                out.insert(id)
            }
        }
        return out
    }

    static func toggle(_ ids: Set<UUID>, itemId: UUID) -> Set<UUID> {
        if ids.contains(itemId) { return ids.subtracting([itemId]) }
        return ids.union([itemId])
    }
}

/// The per-account favourites store — the AnimeshPreferences
/// pattern (one UserDefaults key per grid + avatar name; no
/// password or token ever lives here). The stored value is the
/// v1 serialised string, so the format stays shared with the
/// pc and the parse stays fail-open.
enum InventoryFavouritesStore {
    private static let prefsDomain = "inventory.favourites"

    /// One key per account: the grid key and the avatar name the
    /// bridge logged in with.
    static func favouritesKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored favourites for an account, or empty
    /// when nothing was ever stored (or the store is corrupt —
    /// fail-open, never a broken workspace).
    static func load(gridKey: String, name: String, defaults: UserDefaults = .standard) -> Set<UUID> {
        InventoryFavourites.parse(
            AccountUserDefaults.loadString(
                domain: prefsDomain,
                gridKey: gridKey,
                name: name,
                defaults: defaults
            )
        )
    }

    /// Store these favourites for an account. Returns false
    /// unless the stored value reads back identical (the
    /// cycle-138 hardened-save precedent) — the caller never
    /// pretends the save landed.
    @discardableResult
    static func save(_ ids: Set<UUID>, gridKey: String, name: String, defaults: UserDefaults = .standard) -> Bool {
        let text = InventoryFavourites.serialize(ids)
        AccountUserDefaults.saveString(
            text,
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
        return AccountUserDefaults.loadString(
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        ) == text
    }
}
