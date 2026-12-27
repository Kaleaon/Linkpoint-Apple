// Linkpoint for iOS — recipient-first inventory share picker policy.
//
// Mirror cycle 677 (Android PR #1178, InventorySharePickerSheet.kt):
// Android added a shared picker opened FROM a resident (1-to-1 IM,
// profile, friend detail) to choose an inventory item or folder to
// offer them. iOS already had the inventory-first direction (give
// sheet + bulk share recipient picker in InventoryView); this is the
// recipient-first direction, expressed in iOS parameters: a SwiftUI
// sheet in the single window, 48pt touch rows, safe areas, and
// VoiceOver-readable blocked reasons (never colour alone).
//
// Pure Foundation value logic over InventorySnapshot so SwiftPM
// tests cover it without UIKit. The sheet view lives in
// InventorySharePickerSheetView.swift (app target only).

import Foundation
import Observation

/// Why a candidate cannot be offered, in Android
/// `shareValidationError` order. The message is the sheet text.
enum InventorySharePickerBlockedReason: Equatable {
    case libraryItem
    case libraryFolder
    case systemFolder
    case trashItem
    case trashFolder
    case currentOutfitItem
    case currentOutfitFolder
    case link
    case notTransferable
    case folderContainsLink
    case folderContainsNonTransferable

    var message: String {
        switch self {
        case .libraryItem:
            return "Library items cannot be shared directly. Copy the item to your inventory first."
        case .libraryFolder:
            return "Library folders cannot be shared directly."
        case .systemFolder:
            return "System folders cannot be shared."
        case .trashItem:
            return "Move this item out of Trash before sharing it."
        case .trashFolder:
            return "Move this folder out of Trash before sharing it."
        case .currentOutfitItem:
            return "Items in Current Outfit cannot be shared directly."
        case .currentOutfitFolder:
            return "Current Outfit folders cannot be shared."
        case .link:
            return "Inventory links cannot be shared directly."
        case .notTransferable:
            return "This item is not transferable."
        case .folderContainsLink:
            return "Folders containing inventory links cannot be shared directly."
        case .folderContainsNonTransferable:
            return "Folders containing non-transferable items cannot be shared."
        }
    }
}

/// Validation result for one picker candidate (Android
/// `InventoryShareCandidateEvaluation`).
struct InventoryShareCandidateEvaluation: Equatable {
    let canShare: Bool
    let requiresNoCopyConfirm: Bool
    let hasUnloadedSubtree: Bool
    let blockedReason: InventorySharePickerBlockedReason?
}

enum InventorySharePickerPolicy {
    /// True when the picker may offer inventory to `recipientId`:
    /// connected, a real (non-zero) recipient, and not yourself
    /// (Android `canOpenForRecipient`).
    static func canOpenForRecipient(
        isConnected: Bool,
        selfId: UUID?,
        recipientId: UUID
    ) -> Bool {
        isConnected
            && recipientId != InventorySnapshot.zeroUUID
            && recipientId != selfId
    }

    /// Visible entries for the picker: blank query browses the
    /// direct children/items of `currentFolderId`; a non-blank
    /// query searches all loaded folders (excluding root) and
    /// items by name or description. Both sorted by lowercase
    /// name with an id tie-break (Android `filterEntries`; the
    /// tie-break keeps iOS order stable across snapshot re-reads,
    /// where Android's stable sort keeps insertion order).
    static func filterEntries(
        state: InventorySnapshot,
        currentFolderId: UUID,
        query: String
    ) -> InventoryVisibleEntries {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return InventoryVisibleEntries(
                isGlobalSearch: false,
                folders: state.children(of: currentFolderId),
                items: (state.items[currentFolderId] ?? []).sorted(by: nameOrder)
            )
        }
        let needle = trimmed.lowercased()
        let folders = state.folders.values
            .filter { $0.id != state.rootId && $0.name.lowercased().contains(needle) }
            .sorted(by: nameOrder)
        var seen = Set<UUID>()
        var items: [InventoryItemInfo] = []
        for folderItems in state.items.values {
            for item in folderItems where (item.name.lowercased().contains(needle) || item.description.lowercased().contains(needle)) && seen.insert(item.id).inserted {
                items.append(item)
            }
        }
        return InventoryVisibleEntries(
            isGlobalSearch: true,
            folders: folders,
            items: items.sorted(by: nameOrder)
        )
    }

    /// Whether `item` may be offered (Android `evaluateItem` +
    /// `shareValidationError` item order: Library, Current
    /// Outfit, Trash, link, transfer permission).
    static func evaluateItem(
        state: InventorySnapshot,
        item: InventoryItemInfo
    ) -> InventoryShareCandidateEvaluation {
        let blocked: InventorySharePickerBlockedReason?
        if isLibraryFolder(state: state, folderId: item.parentId) {
            blocked = .libraryItem
        } else if state.isItemInCurrentOutfit(item) {
            blocked = .currentOutfitItem
        } else if state.isItemInTrash(item) {
            blocked = .trashItem
        } else if item.isLink {
            blocked = .link
        } else if !item.canOwnerTransfer {
            blocked = .notTransferable
        } else {
            blocked = nil
        }
        let canShare = blocked == nil
        return InventoryShareCandidateEvaluation(
            canShare: canShare,
            requiresNoCopyConfirm: canShare && !item.canOwnerCopy,
            hasUnloadedSubtree: false,
            blockedReason: blocked
        )
    }

    /// Whether `folder` may be offered (Android `evaluateFolder`:
    /// Library, system/protected, Trash, Current Outfit, then a
    /// subtree scan — any link or non-transferable descendant
    /// blocks, a no-copy descendant requires confirmation, and an
    /// unloaded descendant must be fetched and re-evaluated
    /// before the offer is dispatched).
    static func evaluateFolder(
        state: InventorySnapshot,
        folder: InventoryFolderInfo
    ) -> InventoryShareCandidateEvaluation {
        let blocked: InventorySharePickerBlockedReason?
        if isLibraryFolder(state: state, folderId: folder.id) {
            blocked = .libraryFolder
        } else if state.isProtectedFolder(folder.id)
            || folder.id == state.rootId
            || folder.typeDefault == 16 {
            blocked = .systemFolder
        } else if folder.typeDefault == 14 || state.isFolderInTrash(folder.id) {
            blocked = .trashFolder
        } else if state.isCurrentOutfitFolder(folder.id) {
            blocked = .currentOutfitFolder
        } else {
            blocked = nil
        }
        if let blocked {
            return InventoryShareCandidateEvaluation(
                canShare: false,
                requiresNoCopyConfirm: false,
                hasUnloadedSubtree: false,
                blockedReason: blocked
            )
        }
        var hasNoCopy = false
        var hasUnloaded = false
        for folderId in state.subtreeFolderIds(folder.id) {
            if !state.loaded.contains(folderId) {
                hasUnloaded = true
            }
            for item in state.items[folderId] ?? [] {
                if item.isLink {
                    return InventoryShareCandidateEvaluation(
                        canShare: false,
                        requiresNoCopyConfirm: false,
                        hasUnloadedSubtree: false,
                        blockedReason: .folderContainsLink
                    )
                }
                if !item.canOwnerTransfer {
                    return InventoryShareCandidateEvaluation(
                        canShare: false,
                        requiresNoCopyConfirm: false,
                        hasUnloadedSubtree: false,
                        blockedReason: .folderContainsNonTransferable
                    )
                }
                if !item.canOwnerCopy {
                    hasNoCopy = true
                }
            }
        }
        return InventoryShareCandidateEvaluation(
            canShare: true,
            requiresNoCopyConfirm: hasNoCopy,
            hasUnloadedSubtree: hasUnloaded,
            blockedReason: nil
        )
    }

    /// The iOS snapshot carries no `libraryRootId` (Android's
    /// `InventoryState` does): the Library tree is the one whose
    /// ancestor chain ends at a parentless folder that is not
    /// the inventory root. Cycle-safe; an unknown folder is not
    /// Library.
    static func isLibraryFolder(state: InventorySnapshot, folderId: UUID) -> Bool {
        var current: UUID? = folderId
        var visited = Set<UUID>()
        while let id = current, visited.insert(id).inserted {
            guard let folder = state.folders[id] else { return false }
            guard let parentId = folder.parentId else {
                return id != state.rootId
            }
            current = parentId
        }
        return false
    }

    private static func nameOrder(
        _ lhs: InventoryItemInfo,
        _ rhs: InventoryItemInfo
    ) -> Bool {
        let left = lhs.name.lowercased()
        let right = rhs.name.lowercased()
        if left != right { return left < right }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func nameOrder(
        _ lhs: InventoryFolderInfo,
        _ rhs: InventoryFolderInfo
    ) -> Bool {
        let left = lhs.name.lowercased()
        let right = rhs.name.lowercased()
        if left != right { return left < right }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

// MARK: - Session 2047: inventory picker fetch state

// Android dbf052c3 extracted a shared fetch-state holder for
// inventory pickers (single- and multi-folder): loading flag,
// localized error copy mapped through toUserFacingError with
// inventory_share_picker_folder_load_failed as the default
// fallback, and a monotonic retry nonce, always propagating
// cancellation. iOS had no counterpart (search 0); the error
// classifier already exists (LocalizedMessage.swift), so this
// is the state holder plus the error-banner verdict, in iOS
// parameters: a main-actor reference type the sheet owns for
// its scope (switching personal/Library root or asset type
// makes a fresh holder, as Android remember(keys) does), and
// catalog keys instead of resolved strings -- the host
// resolves errorMessageKey through the catalog (fallback
// key landed in Localizable.xcstrings, mirror cycle 1134)
// and renders the banner with a 44pt retry control. The
// holder is @Observable (Android mutableStateOf) so the
// SwiftUI sheet re-renders on loading/error changes. Raw error text (capability URLs,
// status codes, host names) never reaches the state: only the
// classified key is stored.

/// What the picker error banner shows, when it shows.
struct InventoryPickerFetchErrorBanner: Equatable {
    let messageKey: String
    let showsRetry: Bool
}

@MainActor
@Observable
final class InventoryPickerFetchState {
    /// Android default fallback
    /// `R.string.inventory_share_picker_folder_load_failed`.
    static let defaultFallbackKey =
        "inventory_share_picker_folder_load_failed"

    private(set) var isLoading = false
    private(set) var errorMessageKey: String?
    private(set) var retryNonce = 0
    private var handledRetryNonce = 0

    /// Whether a picker host should fetch a folder:
    /// a consumed manual refresh always refetches,
    /// otherwise only folders not yet loaded fetch.
    /// Mirror cycle 1140 (asset-picker host).
    static func shouldFetchFolder(
        manualRefresh: Bool,
        alreadyLoaded: Bool
    ) -> Bool {
        manualRefresh || !alreadyLoaded
    }

    /// True when `retry()` has fired since the previous call;
    /// marks the current nonce handled. Android
    /// `consumeManualRefresh()`.
    func consumeManualRefresh() -> Bool {
        let isManual = retryNonce != handledRetryNonce
        handledRetryNonce = retryNonce
        return isManual
    }

    /// Clears any active error and requests a fresh fetch.
    func retry() {
        errorMessageKey = nil
        retryNonce += 1
    }

    /// Clears any active error without touching loading or
    /// the retry nonce.
    func clearError() {
        errorMessageKey = nil
    }

    /// Resets loading and error (for example when RLVa locks
    /// inventory); the retry nonce survives, as on Android.
    func clearAll() {
        isLoading = false
        errorMessageKey = nil
    }

    /// Android `InventoryPickerFetchErrorBanner`: the banner
    /// shows only with an active error, while visible, and
    /// never while a fetch is loading. A nil retry handler
    /// hides the retry control.
    func errorBanner(
        visible: Bool = true,
        hasRetryHandler: Bool = true
    ) -> InventoryPickerFetchErrorBanner? {
        guard visible, !isLoading, let errorMessageKey else {
            return nil
        }
        return InventoryPickerFetchErrorBanner(
            messageKey: errorMessageKey,
            showsRetry: hasRetryHandler
        )
    }

    /// Runs `block` tracking loading and error state. True on
    /// normal completion; false when a non-cancellation error
    /// is caught and mapped to its user-facing catalog key;
    /// cancellation (`CancellationError`, or `URLError`
    /// `.cancelled` in iOS parameters) always propagates and
    /// surfaces no error. Loading resets on every path.
    func runFetch(
        fallbackKey: String = InventoryPickerFetchState
            .defaultFallbackKey,
        block: () async throws -> Void
    ) async throws -> Bool {
        isLoading = true
        errorMessageKey = nil
        do {
            try await block()
            isLoading = false
            return true
        } catch let error as CancellationError {
            isLoading = false
            throw error
        } catch let error as URLError
            where error.code == .cancelled {
            isLoading = false
            throw error
        } catch let error as URLError {
            errorMessageKey = UserFacingErrorClassifier
                .messageKey(
                    urlErrorCode: error.code,
                    fallbackKey: fallbackKey
                ) ?? fallbackKey
            isLoading = false
            return false
        } catch {
            errorMessageKey = error.userFacingMessageKey(
                fallbackKey: fallbackKey
            )
            isLoading = false
            return false
        }
    }
}
