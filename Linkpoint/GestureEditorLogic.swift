// Linkpoint for Apple — Pure-Swift gesture manager & editor state/validation logic.
//
// Foundation-only models and helpers compiled into `LinkpointCore` (SwiftPM)
// as well as the Xcode app targets so step mutations, dirty tracking, Library
// read-only checks, modify-permission guards, and Active/Inventory sectioning
// are unit-tested without UIKit or `linkpoint_base`.

import Foundation

/// Why an existing gesture opens in read-only mode in the editor.
enum GestureReadOnlyReason: Equatable, Hashable, Sendable {
    case libraryItem
    case noModifyPermission
}

/// Identifies whether the gesture editor is creating a new gesture or editing
/// an existing inventory item.
enum GestureEditorTarget: Identifiable, Equatable, Sendable {
    case create(folderId: UUID)
    case edit(item: InventoryItemInfo)

    var id: String {
        switch self {
        case .create(let folderId):
            return "create_\(folderId.uuidString)"
        case .edit(let item):
            return "edit_\(item.id.uuidString)"
        }
    }
}

/// Identifiable wrapper around `GestureStepKind` for stable SwiftUI list editing
/// and reordering.
struct EditableGestureStep: Identifiable, Equatable, Sendable {
    let id: UUID
    var step: GestureStepKind

    init(id: UUID = UUID(), step: GestureStepKind) {
        self.id = id
        self.step = step
    }
}

/// Mutable draft state for the gesture editor, preserving non-UI `key`, `mask`,
/// and `version` fields from the loaded `GestureAsset`.
struct GestureEditorDraft: Equatable, Sendable {
    var name: String
    var description: String
    var trigger: String
    var replaceWith: String
    var steps: [EditableGestureStep]
    var activateOnSave: Bool
    var key: Int
    var mask: Int
    var version: Int

    init(
        name: String = GestureEditorLogic.defaultNewGestureName,
        description: String = "",
        trigger: String = "",
        replaceWith: String = "",
        steps: [EditableGestureStep] = [],
        activateOnSave: Bool = false,
        key: Int = 0,
        mask: Int = 0,
        version: Int = GestureAssetCodec.version
    ) {
        self.name = name
        self.description = description
        self.trigger = trigger
        self.replaceWith = replaceWith
        self.steps = steps
        self.activateOnSave = activateOnSave
        self.key = key
        self.mask = mask
        self.version = version
    }

    init(
        name: String,
        description: String = "",
        asset: GestureAsset,
        activateOnSave: Bool
    ) {
        self.name = name
        self.description = description
        self.trigger = asset.trigger
        self.replaceWith = asset.replaceWith
        self.steps = asset.steps.prefix(GestureAssetCodec.maxSteps).map {
            EditableGestureStep(id: $0.id, step: $0.kind)
        }
        self.activateOnSave = activateOnSave
        self.key = asset.key
        self.mask = asset.mask
        self.version = GestureAsset.currentVersion
    }

    /// True when the draft can accept another step without exceeding the
    /// Second Life 64-step limit.
    var canAddStep: Bool {
        steps.count < GestureAssetCodec.maxSteps
    }

    /// Appends a step if below `GestureAssetCodec.maxSteps`. Returns `true` if added.
    @discardableResult
    mutating func appendStep(_ step: GestureStepKind) -> Bool {
        guard canAddStep else { return false }
        steps.append(EditableGestureStep(step: step))
        return true
    }

    /// Inserts a step at `index` (clamped to `0 ... steps.count`) if below
    /// `GestureAssetCodec.maxSteps`. Returns `true` if inserted.
    @discardableResult
    mutating func insertStep(_ step: GestureStepKind, at index: Int) -> Bool {
        guard canAddStep else { return false }
        let clamped = min(max(index, 0), steps.count)
        steps.insert(EditableGestureStep(step: step), at: clamped)
        return true
    }

    /// Replaces the step with matching `id`. Returns `true` if found and updated.
    @discardableResult
    mutating func updateStep(id: UUID, with step: GestureStepKind) -> Bool {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return false }
        steps[index].step = step
        return true
    }

    /// Removes the step with matching `id`. Returns the removed step, if any.
    @discardableResult
    mutating func removeStep(id: UUID) -> EditableGestureStep? {
        guard let index = steps.firstIndex(where: { $0.id == id }) else { return nil }
        return steps.remove(at: index)
    }

    /// Removes steps at the given offsets.
    mutating func removeSteps(atOffsets offsets: IndexSet) {
        for index in offsets.sorted(by: >) where steps.indices.contains(index) {
            steps.remove(at: index)
        }
    }

    /// Reorders steps matching SwiftUI `List.onMove` semantics.
    mutating func moveSteps(fromOffsets source: IndexSet, toOffset destination: Int) {
        let validSource = source.filter { steps.indices.contains($0) }.sorted()
        guard !validSource.isEmpty else { return }
        let moving = validSource.map { steps[$0] }
        let removedBeforeDestination = validSource.count(where: { $0 < destination })
        for index in validSource.reversed() {
            steps.remove(at: index)
        }
        let targetIndex = min(max(destination - removedBeforeDestination, 0), steps.count)
        steps.insert(contentsOf: moving, at: targetIndex)
    }

    /// Moves a single step up by one position. Returns `true` if moved.
    @discardableResult
    mutating func moveStepUp(id: UUID) -> Bool {
        guard let index = steps.firstIndex(where: { $0.id == id }), index > 0 else {
            return false
        }
        steps.swapAt(index, index - 1)
        return true
    }

    /// Moves a single step down by one position. Returns `true` if moved.
    @discardableResult
    mutating func moveStepDown(id: UUID) -> Bool {
        guard let index = steps.firstIndex(where: { $0.id == id }), index + 1 < steps.count else {
            return false
        }
        steps.swapAt(index, index + 1)
        return true
    }

    /// Converts the draft into a `GestureAsset` preserving `key` and `mask`.
    func toGestureAsset() -> GestureAsset {
        GestureAsset(
            key: key,
            mask: mask,
            trigger: GestureAssetCodec.sanitizeSingleLine(trigger).trimmingCharacters(in: .whitespacesAndNewlines),
            replaceWith: GestureAssetCodec.sanitizeSingleLine(replaceWith).trimmingCharacters(in: .whitespacesAndNewlines),
            steps: steps.prefix(GestureAssetCodec.maxSteps).map { GestureStep(id: $0.id, kind: $0.step) }
        )
    }

    /// Compares semantic content (ignoring transient `EditableGestureStep.id`s).
    func hasSameContent(as other: GestureEditorDraft) -> Bool {
        name == other.name
            && description == other.description
            && trigger == other.trigger
            && replaceWith == other.replaceWith
            && activateOnSave == other.activateOnSave
            && key == other.key
            && mask == other.mask
            && steps.map(\.step) == other.steps.map(\.step)
    }
}

/// One row displayed in the Gestures sheet (Active or Inventory section).
struct GestureListEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let item: InventoryItemInfo?
    let isActive: Bool
    let trigger: String?
    let replaceWith: String?
}

/// Partitioned Active and Inventory gesture rows for `GesturesSheet.swift`.
struct GestureSectionedList: Equatable, Sendable {
    let active: [GestureListEntry]
    let inventory: [GestureListEntry]
}

/// Pure-Swift validation, permission, folder resolution, and list projection
/// helpers for the Gesture Manager and Gesture Editor.
enum GestureEditorLogic {
    static let defaultNewGestureName = "New Gesture"
    static let maxNameLength = 63
    static let maxDescriptionLength = 127
    static let assetGestureType = 21

    /// Cleans a gesture name (single-line, trimmed, max 63 chars, fallback if blank).
    static func cleanedName(_ raw: String, fallback: String = defaultNewGestureName) -> String {
        let sanitized = GestureAssetCodec.sanitizeSingleLine(raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = sanitized.isEmpty ? fallback : sanitized
        return String(resolved.prefix(maxNameLength))
    }

    /// Cleans a gesture description (single-line, trimmed, max 127 chars).
    static func cleanedDescription(_ raw: String) -> String {
        String(
            GestureAssetCodec.sanitizeSingleLine(raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(maxDescriptionLength)
        )
    }

    /// Returns why `item` must open read-only, or `nil` if editable.
    /// Library read-only takes precedence over modify-permission checks.
    static func readOnlyReason(
        for item: InventoryItemInfo,
        in snapshot: InventorySnapshot
    ) -> GestureReadOnlyReason? {
        let resolved = snapshot.resolveLinkedItem(item)
        if snapshot.isLibraryItem(resolved) {
            return .libraryItem
        }
        if !resolved.canOwnerModify {
            return .noModifyPermission
        }
        return nil
    }

    /// True when `folderId` is a valid non-Library folder where a new gesture
    /// may be created.
    static func canCreateGesture(in folderId: UUID, snapshot: InventorySnapshot) -> Bool {
        !snapshot.isLibraryFolder(folderId)
    }

    /// Resolves the best personal (non-Library) target folder for creating a new
    /// gesture: prefers the personal Gestures system folder (`typeDefault == 21`),
    /// falling back to the personal inventory `rootId`.
    static func resolveTargetGestureFolderId(in snapshot: InventorySnapshot) -> UUID? {
        if let gesturesFolder = snapshot.personalSystemFolderId(assetGestureType) {
            return gesturesFolder
        }
        if let rootId = snapshot.rootId, !snapshot.isLibraryFolder(rootId) {
            return rootId
        }
        return nil
    }

    /// True when `draft` differs semantically from `initialDraft`.
    static func isDirty(draft: GestureEditorDraft, initialDraft: GestureEditorDraft) -> Bool {
        !draft.hasSameContent(as: initialDraft)
    }

    /// True when the Save action should be enabled.
    static func canSave(
        draft: GestureEditorDraft,
        initialDraft: GestureEditorDraft,
        isCreate: Bool,
        isSaving: Bool,
        isLoading: Bool,
        isReadOnly: Bool
    ) -> Bool {
        guard !isSaving, !isLoading, !isReadOnly else { return false }
        let trimmedName = GestureAssetCodec.sanitizeSingleLine(draft.name)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return false }
        if isCreate {
            return true
        }
        return isDirty(draft: draft, initialDraft: initialDraft)
    }

    /// Partitions loaded gesture items, active gesture IDs, and chat trigger
    /// metadata into sorted Active and Inventory lists.
    static func buildSectionedList(
        items: [InventoryItemInfo],
        activeGestureIds: Set<UUID>,
        triggers: [LocalChatGestureTrigger]
    ) -> GestureSectionedList {
        let triggerById: [UUID: LocalChatGestureTrigger] = Dictionary(
            triggers.map { ($0.itemId, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let gestureItems = items
            .filter { $0.assetType == assetGestureType }
            .sorted {
                ($0.name.lowercased(), $0.id.uuidString)
                    < ($1.name.lowercased(), $1.id.uuidString)
            }
        let itemById: [UUID: InventoryItemInfo] = Dictionary(
            gestureItems.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let inventoryEntries: [GestureListEntry] = gestureItems.map { item in
            let trig = triggerById[item.id]
            let trigText = trig?.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
            let replaceText = trig?.replaceWith.trimmingCharacters(in: .whitespacesAndNewlines)
            return GestureListEntry(
                id: item.id,
                name: item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Gesture \(item.id.uuidString.prefix(8))"
                    : item.name,
                item: item,
                isActive: activeGestureIds.contains(item.id),
                trigger: (trigText?.isEmpty == false) ? trigText : nil,
                replaceWith: (replaceText?.isEmpty == false) ? replaceText : nil
            )
        }

        let activeEntries: [GestureListEntry] = activeGestureIds.map { activeId in
            let item = itemById[activeId]
            let trig = triggerById[activeId]
            let trigText = trig?.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
            let replaceText = trig?.replaceWith.trimmingCharacters(in: .whitespacesAndNewlines)
            let itemName = item?.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName: String
            if let itemName, !itemName.isEmpty {
                resolvedName = itemName
            } else if let trigText, !trigText.isEmpty {
                resolvedName = trigText
            } else {
                resolvedName = "Gesture \(activeId.uuidString.prefix(8))"
            }
            return GestureListEntry(
                id: activeId,
                name: resolvedName,
                item: item,
                isActive: true,
                trigger: (trigText?.isEmpty == false) ? trigText : nil,
                replaceWith: (replaceText?.isEmpty == false) ? replaceText : nil
            )
        }.sorted {
            ($0.name.lowercased(), $0.id.uuidString)
                < ($1.name.lowercased(), $1.id.uuidString)
        }

        return GestureSectionedList(active: activeEntries, inventory: inventoryEntries)
    }
}
