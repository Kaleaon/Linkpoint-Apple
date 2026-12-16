// WorldToolsBridgeModels.swift — Pure-Swift runtime capability flags,
// object metadata, area-search filtering, and parcel administration DTOs
// shared across LinkpointCore stores, SessionBridge, and SwiftUI surfaces.

import Foundation

/// Runtime capability flags probed on the active `linkpoint_base` bridge
/// so older XCFramework builds fall back cleanly to honest read-only or
/// pending states while newer builds enable live protocol execution.
public struct LinkpointBaseCapabilities: Equatable, Sendable {
    // Slice 1: Objects, Area Search, and Inventory Commerce
    public var objectProperties: Bool
    public var taskInventory: Bool
    public var buyObject: Bool
    public var deleteObject: Bool
    public var notecardWrite: Bool

    // Slice 2: Parcel Administration
    public var groupPowers: Bool
    public var parcelAdminMeta: Bool
    public var updateParcelProperties: Bool
    public var updateParcelAccessList: Bool
    public var returnParcelObjects: Bool

    // Slice 3: Moderation and Mute Lists
    public var muteListSync: Bool
    public var localAssetDerender: Bool

    // Slice 4: Creator Tools (EEP & Materials)
    public var eepGridApply: Bool
    public var eepAssetUpload: Bool
    public var objectImageWrite: Bool
    public var modifyMaterialParams: Bool

    public init(
        objectProperties: Bool = false,
        taskInventory: Bool = false,
        buyObject: Bool = false,
        deleteObject: Bool = false,
        notecardWrite: Bool = false,
        groupPowers: Bool = false,
        parcelAdminMeta: Bool = false,
        updateParcelProperties: Bool = false,
        updateParcelAccessList: Bool = false,
        returnParcelObjects: Bool = false,
        muteListSync: Bool = false,
        // Fail-closed like every other capability: derender is
        // only live when the bridge probe explicitly reports it,
        // so `.none` really means no capabilities.
        localAssetDerender: Bool = false,
        eepGridApply: Bool = false,
        eepAssetUpload: Bool = false,
        objectImageWrite: Bool = false,
        modifyMaterialParams: Bool = false
    ) {
        self.objectProperties = objectProperties
        self.taskInventory = taskInventory
        self.buyObject = buyObject
        self.deleteObject = deleteObject
        self.notecardWrite = notecardWrite
        self.groupPowers = groupPowers
        self.parcelAdminMeta = parcelAdminMeta
        self.updateParcelProperties = updateParcelProperties
        self.updateParcelAccessList = updateParcelAccessList
        self.returnParcelObjects = returnParcelObjects
        self.muteListSync = muteListSync
        self.localAssetDerender = localAssetDerender
        self.eepGridApply = eepGridApply
        self.eepAssetUpload = eepAssetUpload
        self.objectImageWrite = objectImageWrite
        self.modifyMaterialParams = modifyMaterialParams
    }

    public static let none = LinkpointBaseCapabilities()

    public static let allLive = LinkpointBaseCapabilities(
        objectProperties: true,
        taskInventory: true,
        buyObject: true,
        deleteObject: true,
        notecardWrite: true,
        groupPowers: true,
        parcelAdminMeta: true,
        updateParcelProperties: true,
        updateParcelAccessList: true,
        returnParcelObjects: true,
        muteListSync: true,
        localAssetDerender: true,
        eepGridApply: true,
        eepAssetUpload: true,
        objectImageWrite: true,
        modifyMaterialParams: true
    )

    public var supportsSlice1Unpack: Bool {
        taskInventory && deleteObject
    }

    public var supportsSlice2AnyParcelMutation: Bool {
        updateParcelProperties || updateParcelAccessList || returnParcelObjects
    }

    public var supportsCreatorMaterialCommits: Bool {
        objectImageWrite || modifyMaterialParams
    }

    /// Probes runtime selectors against a `ViewerSession` / `GroupInfo` pair.
    /// Extracted as a pure-Swift helper so both `SessionBridge` and unit tests
    /// verify the exact same selector table without crashing on older builds.
    public static func probe(
        sessionRespondsTo: (String) -> Bool,
        groupInfoRespondsTo: (String) -> Bool,
        localAssetDerender: Bool = true
    ) -> LinkpointBaseCapabilities {
        func hasAny(_ selectors: [String]) -> Bool {
            selectors.contains(where: sessionRespondsTo)
        }
        return LinkpointBaseCapabilities(
            objectProperties: hasAny([
                "inspectObjectLocalId:",
                "requestObjectPropertiesLocalId:",
                "objectProperties",
            ]),
            taskInventory: hasAny([
                "requestTaskInventoryLocalId:",
                "moveTaskInventoryToFolderLocalId:itemId:folderId:",
                "taskInventoryForTaskId:",
                "taskInventories",
            ]),
            buyObject: hasAny([
                "buyObjectAsyncLocalId:saleType:salePrice:categoryId:completionHandler:",
                "buyObjectLocalId:saleType:salePrice:",
            ]),
            deleteObject: hasAny([
                "deleteObjectLocalId:force:",
            ]),
            notecardWrite: hasAny([
                "createNotecardAsyncFolderId:name:bodyText:description:completionHandler:",
                "saveNotecardTextItemId:bodyText:completionHandler:",
            ]),
            groupPowers: groupInfoRespondsTo("powers") || groupInfoRespondsTo("groupPowers"),
            parcelAdminMeta: hasAny([
                "isGodlike",
                "estateOwnerId",
            ]),
            updateParcelProperties: hasAny([
                "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:",
                "updateParcelPropertiesParcelId:name:description:musicUrl:mediaUrl:flags:",
            ]),
            updateParcelAccessList: hasAny([
                "updateParcelAccessListLocalId:isBanList:entries:",
                "updateParcelAccessListParcelId:flags:entries:",
            ]),
            returnParcelObjects: hasAny([
                "returnParcelObjectsLocalId:returnType:",
                "returnParcelObjectsParcelId:returnType:",
            ]),
            muteListSync: hasAny([
                "requestMuteList",
                "addMuteEntryId:name:type:",
                "muteList",
            ]),
            localAssetDerender: localAssetDerender,
            eepGridApply: hasAny([
                "applyEnvironmentToGridParcelLocalId:envLlsdXml:completionHandler:",
            ]),
            eepAssetUpload: hasAny([
                "uploadSettingsAssetName:description:folderId:data:nextOwnerMask:completionHandler:",
                "uploadNewFileAgentInventoryName:description:assetType:inventoryType:folderId:data:expectedUploadCost:nextOwnerMask:completionHandler:",
            ]),
            objectImageWrite: hasAny([
                "sendObjectImageLocalId:textureEntryBytes:mediaUrl:",
            ]),
            modifyMaterialParams: hasAny([
                "commitPbrMaterialBatchObjectId:sides:baseMaterialId:overrideGltfJson:completionHandler:",
                "flushMaterialUpdatesWithCompletionHandler:",
            ])
        )
    }
}

/// Pure-Swift metadata projection for an inspected or searched in-world object.
public struct WorldObjectMetadata: Equatable, Identifiable, Sendable {
    public let localId: Int64
    public let fullId: UUID?
    public let name: String
    public let descriptionText: String
    public let creatorId: UUID?
    public let creatorName: String?
    public let ownerId: UUID?
    public let ownerName: String?
    public let groupId: UUID?
    public let saleType: Int
    public let salePrice: Int
    public let isAvatar: Bool
    public let isAnimeshRoot: Bool
    public let parentId: Int64

    public var id: Int64 { localId }

    public init(
        localId: Int64,
        fullId: UUID? = nil,
        name: String = "",
        descriptionText: String = "",
        creatorId: UUID? = nil,
        creatorName: String? = nil,
        ownerId: UUID? = nil,
        ownerName: String? = nil,
        groupId: UUID? = nil,
        saleType: Int = 0,
        salePrice: Int = 0,
        isAvatar: Bool = false,
        isAnimeshRoot: Bool = false,
        parentId: Int64 = 0
    ) {
        self.localId = localId
        self.fullId = fullId
        self.name = name
        self.descriptionText = descriptionText
        self.creatorId = creatorId
        self.creatorName = creatorName
        self.ownerId = ownerId
        self.ownerName = ownerName
        self.groupId = groupId
        self.saleType = saleType
        self.salePrice = max(0, salePrice)
        self.isAvatar = isAvatar
        self.isAnimeshRoot = isAnimeshRoot
        self.parentId = parentId
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Object \(localId)" : trimmed
    }

    public var isForSale: Bool {
        // Only the three defined sale types (see saleTypeLabel)
        // are for sale; invalid values (4+, negative) fail closed
        // instead of reading for-sale with a "Not for Sale" label.
        (1 ... 3).contains(saleType)
    }

    public var saleTypeLabel: String {
        switch saleType {
        case 1: return "Original"
        case 2: return "Copy"
        case 3: return "Contents"
        default: return "Not for Sale"
        }
    }
}

/// Kind filter for Area Search.
public enum AreaSearchKindFilter: String, CaseIterable, Equatable, Sendable {
    case all = "All"
    case objects = "Objects"
    case avatars = "Avatars"
    case animesh = "Animesh"
}

/// Pure-Swift Area Search filter matching live object names, descriptions,
/// creators, owners, local IDs, UUIDs, and kinds.
public enum AreaSearchFilter {
    public static func matches(
        query: String,
        kind: AreaSearchKindFilter = .all,
        forSaleOnly: Bool = false,
        localId: Int64,
        fullId: String?,
        isAvatar: Bool,
        isAnimeshRoot: Bool,
        metadata: WorldObjectMetadata?
    ) -> Bool {
        switch kind {
        case .all:
            break
        case .objects:
            if isAvatar { return false }
        case .avatars:
            if !isAvatar { return false }
        case .animesh:
            if !isAnimeshRoot { return false }
        }

        if forSaleOnly && !(metadata?.isForSale ?? false) {
            return false
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }

        if String(localId).contains(trimmed) { return true }
        if let fullId, fullId.lowercased().contains(trimmed) { return true }
        // Kind words match only as whole tokens; reverse-substring
        // matching made "a" match every avatar and "obj" every
        // object. Other queries still substring-match metadata.
        if isAvatar && trimmed == "avatar" { return true }
        if isAnimeshRoot && trimmed == "animesh" { return true }
        if !isAvatar && trimmed == "object" { return true }

        if let metadata {
            if metadata.name.lowercased().contains(trimmed) { return true }
            if metadata.descriptionText.lowercased().contains(trimmed) { return true }
            if let creator = metadata.creatorName?.lowercased(), creator.contains(trimmed) { return true }
            if let creatorId = metadata.creatorId?.uuidString.lowercased(), creatorId.contains(trimmed) { return true }
            if let owner = metadata.ownerName?.lowercased(), owner.contains(trimmed) { return true }
            if let ownerId = metadata.ownerId?.uuidString.lowercased(), ownerId.contains(trimmed) { return true }
        }

        return false
    }
}

/// One entry in a parcel's Allow or Ban access list.
public struct ParcelAccessEntry: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let flags: Int

    public init(id: UUID, name: String = "", flags: Int = 0) {
        self.id = id
        self.name = name
        self.flags = flags
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? id.uuidString : trimmed
    }
}

/// Editable parcel property payload sent to `updateParcelProperties`.
public struct ParcelPropertyUpdateDraft: Equatable, Sendable {
    public var name: String
    public var descriptionText: String
    public var musicUrl: String
    public var mediaUrl: String
    public var flags: Int

    public init(
        name: String,
        descriptionText: String,
        musicUrl: String,
        mediaUrl: String,
        flags: Int
    ) {
        self.name = name
        self.descriptionText = descriptionText
        self.musicUrl = musicUrl
        self.mediaUrl = mediaUrl
        self.flags = flags
    }
}

/// Category of objects returned by `returnParcelObjects`.
public enum ParcelReturnKind: String, CaseIterable, Equatable, Sendable {
    case others
    case group
    case owner

    public var label: String {
        switch self {
        case .others: return "Return Others' Objects"
        case .group: return "Return Group Objects"
        case .owner: return "Return Owner's Objects"
        }
    }

    /// The `ParcelAdminAction` required by `ParcelAdminGatingPolicy.canPerform`.
    public var requiredAction: ParcelAdminAction {
        switch self {
        case .others: return .returnNonGroup
        case .group: return .returnGroupOwned
        case .owner: return .returnGroupSet
        }
    }
}
