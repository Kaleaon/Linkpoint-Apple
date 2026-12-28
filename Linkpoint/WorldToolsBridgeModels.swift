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
    public var taskInventoryRead: Bool
    public var taskInventoryCopy: Bool
    public var taskInventoryRemove: Bool
    public var taskInventoryInsert: Bool
    public var scriptControl: Bool
    public var scriptCompile: Bool
    public var buyObject: Bool
    public var deleteObject: Bool
    public var takeObject: Bool
    public var takeObjectCopy: Bool
    public var notecardWrite: Bool

    // Slice 2: Parcel Administration & Land Commerce
    public var groupPowers: Bool
    public var parcelAdminMeta: Bool
    public var updateParcelProperties: Bool
    public var updateParcelAccessList: Bool
    public var returnParcelObjects: Bool
    public var parcelObjectOwners: Bool
    public var returnParcelObjectsByOwner: Bool
    public var fetchEstateCovenant: Bool
    public var buyParcel: Bool
    public var deedParcel: Bool
    public var abandonParcel: Bool
    public var sellParcel: Bool

    // Slice 3: Moderation and Mute Lists
    public var muteListSync: Bool
    public var localAssetDerender: Bool
    public var userReport: Bool

    // Slice 4: Creator Tools (EEP & Materials)
    public var eepGridApply: Bool
    public var eepAssetUpload: Bool
    public var objectImageWrite: Bool
    public var modifyMaterialParams: Bool

    // Slice 5: Build Studio Prim Verbs
    public var primCreate: Bool
    public var primTransform: Bool
    public var primShape: Bool
    public var primFlags: Bool
    public var primLink: Bool
    public var primDuplicate: Bool
    public var primDeRez: Bool

    // Directory & Inspector Teleports
    public var directoryParcelTeleport: Bool

    // Live Notification & Script Permission Protocols
    public var liveLoadUrl: Bool
    public var liveScriptQuestion: Bool
    public var revokeScriptPermissions: Bool
    public var forceScriptControlRelease: Bool
    public var scriptDebugStream: Bool
    public var scriptResourceInfo: Bool

    // Group Notices
    public var sendGroupNotice: Bool
    public var requestGroupNotices: Bool
    public var setGroupAcceptNotices: Bool

    // Group Info & Administration (Members, Roles, Titles, Invites, Bans)
    public var groupMembers: Bool
    public var groupRoles: Bool
    public var groupTitles: Bool
    public var groupInvites: Bool
    public var groupEject: Bool
    public var groupBans: Bool
    public var groupRoleMutations: Bool
    public var groupInfoUpdate: Bool
    public var groupLandParcels: Bool
    public var groupLandContribution: Bool
    public var groupAccounting: Bool

    // Region & Estate Administration (RegionInfo, EstateOwnerMessage, LandStat)
    public var requestRegionInfo: Bool
    public var estateOwnerMessage: Bool
    public var landStatTopObjects: Bool

    // Pathfinding Capabilities (fail-closed; enabled only when advertised & validated)
    public var retrieveNavMeshSrc: Bool
    public var navMeshGenerationStatus: Bool
    public var regionObjects: Bool
    public var objectNavMeshProperties: Bool
    public var terrainNavMeshProperties: Bool
    public var characterProperties: Bool
    public var agentState: Bool

    public init(
        objectProperties: Bool = false,
        taskInventory: Bool = false,
        taskInventoryRead: Bool = false,
        taskInventoryCopy: Bool = false,
        taskInventoryRemove: Bool = false,
        taskInventoryInsert: Bool = false,
        scriptControl: Bool = false,
        scriptCompile: Bool = false,
        buyObject: Bool = false,
        deleteObject: Bool = false,
        takeObject: Bool = false,
        takeObjectCopy: Bool = false,
        notecardWrite: Bool = false,
        groupPowers: Bool = false,
        parcelAdminMeta: Bool = false,
        updateParcelProperties: Bool = false,
        updateParcelAccessList: Bool = false,
        returnParcelObjects: Bool = false,
        parcelObjectOwners: Bool = false,
        returnParcelObjectsByOwner: Bool = false,
        fetchEstateCovenant: Bool = false,
        buyParcel: Bool = false,
        deedParcel: Bool = false,
        abandonParcel: Bool = false,
        sellParcel: Bool = false,
        muteListSync: Bool = false,
        // Fail-closed like every other capability: derender is
        // only live when the bridge probe explicitly reports it,
        // so `.none` really means no capabilities.
        localAssetDerender: Bool = false,
        userReport: Bool = false,
        eepGridApply: Bool = false,
        eepAssetUpload: Bool = false,
        objectImageWrite: Bool = false,
        modifyMaterialParams: Bool = false,
        primCreate: Bool = false,
        primTransform: Bool = false,
        primShape: Bool = false,
        primFlags: Bool = false,
        primLink: Bool = false,
        primDuplicate: Bool = false,
        primDeRez: Bool = false,
        directoryParcelTeleport: Bool = false,
        liveLoadUrl: Bool = false,
        liveScriptQuestion: Bool = false,
        revokeScriptPermissions: Bool = false,
        forceScriptControlRelease: Bool = false,
        scriptDebugStream: Bool = false,
        scriptResourceInfo: Bool = false,
        sendGroupNotice: Bool = false,
        requestGroupNotices: Bool = false,
        setGroupAcceptNotices: Bool = false,
        groupMembers: Bool = false,
        groupRoles: Bool = false,
        groupTitles: Bool = false,
        groupInvites: Bool = false,
        groupEject: Bool = false,
        groupBans: Bool = false,
        groupRoleMutations: Bool = false,
        groupInfoUpdate: Bool = false,
        groupLandParcels: Bool = false,
        groupLandContribution: Bool = false,
        groupAccounting: Bool = false,
        requestRegionInfo: Bool = false,
        estateOwnerMessage: Bool = false,
        landStatTopObjects: Bool = false,
        retrieveNavMeshSrc: Bool = false,
        navMeshGenerationStatus: Bool = false,
        regionObjects: Bool = false,
        objectNavMeshProperties: Bool = false,
        terrainNavMeshProperties: Bool = false,
        characterProperties: Bool = false,
        agentState: Bool = false
    ) {
        self.objectProperties = objectProperties
        self.taskInventory = taskInventory
        self.taskInventoryRead = taskInventoryRead
        self.taskInventoryCopy = taskInventoryCopy
        self.taskInventoryRemove = taskInventoryRemove
        self.taskInventoryInsert = taskInventoryInsert
        self.scriptControl = scriptControl
        self.scriptCompile = scriptCompile
        self.buyObject = buyObject
        self.deleteObject = deleteObject
        self.takeObject = takeObject
        self.takeObjectCopy = takeObjectCopy
        self.notecardWrite = notecardWrite
        self.groupPowers = groupPowers
        self.parcelAdminMeta = parcelAdminMeta
        self.updateParcelProperties = updateParcelProperties
        self.updateParcelAccessList = updateParcelAccessList
        self.returnParcelObjects = returnParcelObjects
        self.parcelObjectOwners = parcelObjectOwners
        self.returnParcelObjectsByOwner = returnParcelObjectsByOwner
        self.fetchEstateCovenant = fetchEstateCovenant
        self.buyParcel = buyParcel
        self.deedParcel = deedParcel
        self.abandonParcel = abandonParcel
        self.sellParcel = sellParcel
        self.muteListSync = muteListSync
        self.localAssetDerender = localAssetDerender
        self.userReport = userReport
        self.eepGridApply = eepGridApply
        self.eepAssetUpload = eepAssetUpload
        self.objectImageWrite = objectImageWrite
        self.modifyMaterialParams = modifyMaterialParams
        self.primCreate = primCreate
        self.primTransform = primTransform
        self.primShape = primShape
        self.primFlags = primFlags
        self.primLink = primLink
        self.primDuplicate = primDuplicate
        self.primDeRez = primDeRez
        self.directoryParcelTeleport = directoryParcelTeleport
        self.liveLoadUrl = liveLoadUrl
        self.liveScriptQuestion = liveScriptQuestion
        self.revokeScriptPermissions = revokeScriptPermissions
        self.forceScriptControlRelease = forceScriptControlRelease
        self.scriptDebugStream = scriptDebugStream
        self.scriptResourceInfo = scriptResourceInfo
        self.sendGroupNotice = sendGroupNotice
        self.requestGroupNotices = requestGroupNotices
        self.setGroupAcceptNotices = setGroupAcceptNotices
        self.groupMembers = groupMembers
        self.groupRoles = groupRoles
        self.groupTitles = groupTitles
        self.groupInvites = groupInvites
        self.groupEject = groupEject
        self.groupBans = groupBans
        self.groupRoleMutations = groupRoleMutations
        self.groupInfoUpdate = groupInfoUpdate
        self.groupLandParcels = groupLandParcels
        self.groupLandContribution = groupLandContribution
        self.groupAccounting = groupAccounting
        self.requestRegionInfo = requestRegionInfo
        self.estateOwnerMessage = estateOwnerMessage
        self.landStatTopObjects = landStatTopObjects
        self.retrieveNavMeshSrc = retrieveNavMeshSrc
        self.navMeshGenerationStatus = navMeshGenerationStatus
        self.regionObjects = regionObjects
        self.objectNavMeshProperties = objectNavMeshProperties
        self.terrainNavMeshProperties = terrainNavMeshProperties
        self.characterProperties = characterProperties
        self.agentState = agentState
    }

    public static let none = LinkpointBaseCapabilities()

    public static let allLive = LinkpointBaseCapabilities(
        objectProperties: true,
        taskInventory: true,
        taskInventoryRead: true,
        taskInventoryCopy: true,
        taskInventoryRemove: true,
        taskInventoryInsert: true,
        scriptControl: true,
        scriptCompile: true,
        buyObject: true,
        deleteObject: true,
        takeObject: true,
        takeObjectCopy: true,
        notecardWrite: true,
        groupPowers: true,
        parcelAdminMeta: true,
        updateParcelProperties: true,
        updateParcelAccessList: true,
        returnParcelObjects: true,
        parcelObjectOwners: true,
        returnParcelObjectsByOwner: true,
        fetchEstateCovenant: true,
        buyParcel: true,
        deedParcel: true,
        abandonParcel: true,
        sellParcel: true,
        muteListSync: true,
        localAssetDerender: true,
        userReport: true,
        eepGridApply: true,
        eepAssetUpload: true,
        objectImageWrite: true,
        modifyMaterialParams: true,
        primCreate: true,
        primTransform: true,
        primShape: true,
        primFlags: true,
        primLink: true,
        primDuplicate: true,
        primDeRez: true,
        directoryParcelTeleport: true,
        liveLoadUrl: true,
        liveScriptQuestion: true,
        revokeScriptPermissions: true,
        forceScriptControlRelease: true,
        scriptDebugStream: true,
        scriptResourceInfo: true,
        sendGroupNotice: true,
        requestGroupNotices: true,
        setGroupAcceptNotices: true,
        groupMembers: true,
        groupRoles: true,
        groupTitles: true,
        groupInvites: true,
        groupEject: true,
        groupBans: true,
        groupRoleMutations: true,
        groupInfoUpdate: true,
        groupLandParcels: true,
        groupLandContribution: true,
        groupAccounting: true,
        requestRegionInfo: true,
        estateOwnerMessage: true,
        landStatTopObjects: true,
        retrieveNavMeshSrc: true,
        navMeshGenerationStatus: true,
        regionObjects: true,
        objectNavMeshProperties: true,
        terrainNavMeshProperties: true,
        characterProperties: true,
        agentState: true
    )

    public static let loadUrlEventSelectors: [String] = [
        "offers",
        "loadUrlEvents",
        "loadURLs",
        "webLinkRequests",
        "gotoUrlEvents",
    ]

    public static let scriptQuestionEventSelectors: [String] = [
        "offers",
        "scriptQuestions",
        "scriptPermissionRequests",
        "scriptQuestionEvents",
    ]

    public static let simulatorAlertEventSelectors: [String] = [
        "alertMessages",
        "alertEvents",
        "simulatorAlerts",
        "agentAlerts",
        "systemAlerts",
    ]

    public static let scriptAnswerYesSelectors: [String] = [
        "acceptOfferOffer:",
        "declineOfferOffer:",
        "answerScriptQuestionTaskId:itemId:questions:",
        "sendScriptAnswerYesTaskId:itemId:questions:",
        "respondToScriptQuestionTaskId:itemId:questions:",
        "answerScriptPermissionTaskId:itemId:questions:",
    ]

    public static let revokeScriptPermissionsSelectors: [String] = [
        "revokePermissions",
        "revokeScriptPermissionsTaskId:permissions:",
        "revokePermissionsTaskId:permissions:",
        "sendRevokePermissionsTaskId:permissions:",
    ]

    public static let forceScriptControlReleaseSelectors: [String] = [
        "forceScriptControlRelease",
        "sendForceScriptControlRelease",
        "releaseScriptControls",
    ]

    public static let scriptDebugStreamSelectors: [String] = [
        "scriptDebugMessages",
        "scriptDebugStream",
    ]

    public static let scriptResourceInfoSelectors: [String] = [
        "requestScriptResourceSummaryParcelId:completionHandler:",
        "requestScriptResourceSummaryWithCompletionHandler:",
        "fetchScriptResourceSummaryParcelId:completionHandler:",
    ]

    public var supportsSlice1Unpack: Bool {
        taskInventory && deleteObject
    }

    public var supportsAnyLandTransfer: Bool {
        buyParcel || deedParcel || abandonParcel || sellParcel
    }

    public var supportsSlice2AnyParcelMutation: Bool {
        updateParcelProperties || updateParcelAccessList || returnParcelObjects
            || returnParcelObjectsByOwner
            || buyParcel || deedParcel || abandonParcel || sellParcel
    }

    public var supportsRegionEstateAny: Bool {
        requestRegionInfo || estateOwnerMessage || landStatTopObjects || fetchEstateCovenant
    }

    public var supportsPathfindingAny: Bool {
        retrieveNavMeshSrc
            || navMeshGenerationStatus
            || regionObjects
            || objectNavMeshProperties
            || terrainNavMeshProperties
            || characterProperties
            || agentState
    }

    public var supportsPathfindingRebake: Bool {
        navMeshGenerationStatus
    }

    /// Returns a copy of these capabilities with pathfinding capability flags
    /// derived fail-closed from validated session capability URLs.
    public func withPathfindingCapabilities(
        _ capabilities: [String: String],
        policy: EndpointSecurityPolicy
    ) -> LinkpointBaseCapabilities {
        let filtered = PathfindingLlsdCodec.filteredPathfindingCapabilities(
            from: capabilities,
            policy: policy
        )
        var copy = self
        copy.retrieveNavMeshSrc = filtered[PathfindingCapabilityKey.retrieveNavMeshSrc] != nil
        copy.navMeshGenerationStatus = filtered[PathfindingCapabilityKey.navMeshGenerationStatus] != nil
        copy.regionObjects = filtered[PathfindingCapabilityKey.regionObjects] != nil
        copy.objectNavMeshProperties = filtered[PathfindingCapabilityKey.objectNavMeshProperties] != nil
        copy.terrainNavMeshProperties = filtered[PathfindingCapabilityKey.terrainNavMeshProperties] != nil
        copy.characterProperties = filtered[PathfindingCapabilityKey.characterProperties] != nil
        copy.agentState = filtered[PathfindingCapabilityKey.agentState] != nil
        return copy
    }

    public static let parcelObjectOwnersTimeoutSelectors: [String] = [
        "requestParcelObjectOwnersLocalId:timeoutMs:completionHandler:",
        "requestParcelObjectOwnersParcelId:timeoutMs:completionHandler:",
    ]

    public static let parcelObjectOwnersSimpleSelectors: [String] = [
        "requestParcelObjectOwnersLocalId:completionHandler:",
        "requestParcelObjectOwnersParcelId:completionHandler:",
    ]

    public static let parcelObjectOwnersSelectors: [String] =
        parcelObjectOwnersTimeoutSelectors + parcelObjectOwnersSimpleSelectors

    public static let returnParcelObjectsByOwnerWithTypeSelectors: [String] = [
        "returnParcelObjectsLocalId:returnType:ownerIds:",
        "returnParcelObjectsParcelId:returnType:ownerIds:",
    ]

    public static let returnParcelObjectsOwnerListOnlySelectors: [String] = [
        "returnParcelObjectsLocalId:ownerIds:",
        "returnParcelObjectsParcelId:ownerIds:",
    ]

    public static let returnParcelObjectsByOwnerSelectors: [String] =
        returnParcelObjectsByOwnerWithTypeSelectors + returnParcelObjectsOwnerListOnlySelectors

    public var supportsCreatorMaterialCommits: Bool {
        objectImageWrite || modifyMaterialParams
    }

    public var supportsPrimBuildVerbs: Bool {
        primCreate || primTransform || primShape || primFlags || primLink || primDuplicate || primDeRez
    }

    public var supportsLiveNotificationProtocols: Bool {
        liveLoadUrl && liveScriptQuestion
    }

    /// Objective-C selectors probed on `ViewerSession` for Second Life `UserReport` submission.
    public static let userReportSelectors: [String] = [
        "sendUserReportCategory:abuserId:objectId:positionX:positionY:positionZ:summary:details:screenshotId:completionHandler:",
        "sendUserReportCategory:abuserId:objectId:regionName:positionX:positionY:positionZ:summary:details:screenshotId:completionHandler:",
        "submitUserReportCategory:abuserId:objectId:summary:details:screenshotId:completionHandler:",
        "sendUserReportCategory:abuserId:objectId:summary:details:screenshotId:",
        "userReportCategory:abuserId:objectId:summary:details:screenshotId:",
    ]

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
        let taskInventoryRead = hasAny([
            "requestTaskInventoryLocalId:",
            "taskInventoryForTaskId:",
            "taskInventories",
        ])
        let taskInventoryCopy = hasAny([
            "moveTaskInventoryToFolderLocalId:itemId:folderId:",
            "copyTaskInventoryLocalId:itemId:folderId:",
        ])
        let taskInventoryRemove = hasAny([
            "removeTaskInventoryItemLocalId:itemId:",
            "removeTaskInventoryLocalId:itemId:",
            "removeTaskInventoryItemAsyncLocalId:itemId:completionHandler:",
        ])
        let taskInventoryInsert = hasAny([
            "updateTaskInventoryLocalId:itemId:",
            "insertTaskInventoryItemLocalId:itemId:",
            "copyInventoryToTaskLocalId:itemId:",
            "rezScriptLocalId:name:source:running:mono:",
            "rezScriptAsyncLocalId:name:source:running:mono:completionHandler:",
        ])
        let scriptControl = hasAny([
            "setScriptRunningLocalId:itemId:running:",
            "setScriptRunningTaskId:itemId:running:",
            "resetScriptLocalId:itemId:",
            "resetScriptTaskId:itemId:",
            "requestScriptRunningLocalId:itemId:",
        ])
        let scriptCompile = hasAny([
            "updateScriptTaskLocalId:itemId:source:running:mono:completionHandler:",
            "updateScriptAgentItemId:source:mono:completionHandler:",
            "saveScriptTaskLocalId:itemId:source:running:mono:completionHandler:",
            "saveScriptAgentItemId:source:mono:completionHandler:",
        ])
        return LinkpointBaseCapabilities(
            objectProperties: LinkpointBaseCapabilityProbe.supportsObjectProperties(respondsToSelector: sessionRespondsTo),
            taskInventory: taskInventoryRead || taskInventoryCopy || taskInventoryRemove || taskInventoryInsert,
            taskInventoryRead: taskInventoryRead,
            taskInventoryCopy: taskInventoryCopy,
            taskInventoryRemove: taskInventoryRemove,
            taskInventoryInsert: taskInventoryInsert,
            scriptControl: scriptControl,
            scriptCompile: scriptCompile,
            buyObject: hasAny([
                "buyObjectAsyncLocalId:saleType:salePrice:categoryId:completionHandler:",
                "buyObjectLocalId:saleType:salePrice:",
            ]),
            deleteObject: hasAny([
                "deleteObjectLocalId:force:",
            ]),
            takeObject: hasAny([
                "takeObjectLocalId:",
                "deRezObjectLocalId:destination:",
            ]),
            takeObjectCopy: hasAny([
                "takeObjectCopyLocalId:",
                "deRezObjectLocalId:destination:",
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
                "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:salePrice:authBuyerId:obscureMusic:obscureMedia:",
                "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:",
                "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:salePrice:authBuyerId:",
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
            parcelObjectOwners: hasAny(Self.parcelObjectOwnersSelectors),
            returnParcelObjectsByOwner: hasAny(Self.returnParcelObjectsByOwnerSelectors),
            fetchEstateCovenant: hasAny([
                "requestEstateCovenant",
                "requestEstateCovenantWithCompletionHandler:",
                "requestEstateCovenantTimeoutMs:completionHandler:",
            ]),
            buyParcel: hasAny([
                "buyParcelLocalId:forGroup:groupId:removeContribution:parcelArea:parcelPrice:",
                "buyParcelLocalId:groupId:forGroup:parcelArea:parcelPrice:",
                "buyParcelLocalId:forGroup:groupId:parcelArea:parcelPrice:completionHandler:",
            ]),
            deedParcel: hasAny([
                "deedParcelToGroupLocalId:groupId:contributeWithDeed:",
                "deedParcelLocalId:groupId:contributeWithDeed:",
                "deedParcelToGroupLocalId:groupId:",
            ]),
            abandonParcel: hasAny([
                "abandonParcelLocalId:",
                "releaseParcelLocalId:",
                "abandonLandLocalId:",
            ]),
            sellParcel: hasAny([
                "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:salePrice:authBuyerId:obscureMusic:obscureMedia:",
                "updateParcelPropertiesLocalId:name:description:musicUrl:mediaUrl:flags:salePrice:authBuyerId:",
            ]),
            muteListSync: hasAny([
                "requestMuteList",
                "addMuteEntryId:name:type:",
                "muteList",
            ]),
            localAssetDerender: localAssetDerender,
            userReport: hasAny(Self.userReportSelectors),
            eepGridApply: hasAny([
                "applyEnvironmentToGridParcelLocalId:envLlsdXml:completionHandler:",
            ]),
            eepAssetUpload: hasAny([
                "uploadSettingsAssetName:description:folderId:data:nextOwnerMask:completionHandler:",
                "uploadNewFileAgentInventoryName:description:assetType:inventoryType:folderId:data:expectedUploadCost:nextOwnerMask:completionHandler:",
            ]),
            objectImageWrite: hasAny([
                "sendObjectImageLocalId:textureEntry:",
                "sendObjectImageLocalId:textureEntryBytes:mediaUrl:",
            ]),
            modifyMaterialParams: hasAny([
                "commitPbrMaterialBatchObjectId:sides:baseMaterialId:overrideGltfJson:completionHandler:",
                "flushMaterialUpdatesWithCompletionHandler:",
            ]),
            primCreate: hasAny([
                "createPrimPcode:material:pathCurve:profileCurve:pathBegin:pathEnd:pathScaleX:pathScaleY:profileBegin:profileEnd:profileHollow:rayEndX:rayEndY:rayEndZ:scaleX:scaleY:scaleZ:rotationX:rotationY:rotationZ:",
            ]),
            primTransform: hasAny([
                "updateObjectTransformLocalId:typeMask:posX:posY:posZ:rotX:rotY:rotZ:scaleX:scaleY:scaleZ:",
            ]),
            primShape: hasAny([
                "updateObjectShapeLocalId:pathCurve:profileCurve:pathBegin:pathEnd:pathScaleX:pathScaleY:pathShearX:pathShearY:pathTwist:pathTwistBegin:pathRadiusOffset:pathTaperX:pathTaperY:pathRevolutions:pathSkew:profileBegin:profileEnd:profileHollow:",
            ]),
            primFlags: hasAny([
                "updateObjectFlagsLocalId:usePhysics:isTemporary:isPhantom:castsShadows:",
            ]),
            primLink: hasAny([
                "linkObjectsLocalIds:",
                "delinkObjectsLocalIds:",
            ]),
            primDuplicate: hasAny([
                "duplicateObjectsLocalIds:offsetX:offsetY:offsetZ:duplicateFlags:",
            ]),
            primDeRez: hasAny([
                "deRezObjectsLocalIds:destination:destinationFolderId:",
            ]),
            directoryParcelTeleport: hasAny([
                "requestParcelInfoParcelId:completionHandler:",
                "requestEventInfoEventId:completionHandler:",
            ]),
            liveLoadUrl: hasAny(loadUrlEventSelectors),
            liveScriptQuestion: hasAny(scriptQuestionEventSelectors) && hasAny(scriptAnswerYesSelectors),
            revokeScriptPermissions: hasAny(revokeScriptPermissionsSelectors),
            forceScriptControlRelease: hasAny(forceScriptControlReleaseSelectors),
            scriptDebugStream: hasAny(scriptDebugStreamSelectors),
            scriptResourceInfo: hasAny(scriptResourceInfoSelectors),
            sendGroupNotice: hasAny([
                "sendGroupNoticeGroupId:subject:body:attachmentItemId:",
            ]),
            requestGroupNotices: hasAny([
                "requestGroupNoticesGroupId:",
            ]),
            setGroupAcceptNotices: hasAny([
                "setGroupAcceptNoticesGroupId:acceptNotices:listInProfile:",
            ]),
            groupMembers: hasAny([
                "requestGroupMembersGroupId:completionHandler:",
                "requestGroupMembersGroupId:",
                "requestGroupMemberDataGroupId:",
                "requestGroupMembersAsyncGroupId:timeoutMs:completionHandler:",
            ]),
            groupRoles: hasAny([
                "requestGroupRolesGroupId:",
                "requestGroupRolesAsyncGroupId:timeoutMs:completionHandler:",
            ]),
            groupTitles: hasAny([
                "requestGroupTitlesGroupId:",
                "setGroupTitleRoleGroupId:roleId:",
                "setGroupTitleGroupId:roleId:",
                "updateGroupTitleGroupId:roleId:",
            ]),
            groupInvites: hasAny([
                "inviteToGroupGroupId:inviteeId:roleId:",
                "inviteGroupMembersGroupId:roleId:agentIds:",
                "sendGroupInvitesGroupId:roleId:agentIds:",
                "inviteToGroupGroupId:roleId:agentIds:",
            ]),
            groupEject: hasAny([
                "ejectGroupMemberGroupId:memberId:",
                "ejectGroupMembersGroupId:agentIds:",
                "ejectGroupMemberGroupId:agentId:",
            ]),
            groupBans: hasAny([
                "requestGroupBansGroupId:",
                "addGroupBansGroupId:agentIds:",
                "removeGroupBansGroupId:agentIds:",
                "updateGroupBansGroupId:action:agentIds:",
            ]),
            groupRoleMutations: hasAny([
                "setGroupRoleMembershipGroupId:roleId:memberId:add:",
                "updateGroupMemberRolesGroupId:agentId:addRoleIds:removeRoleIds:",
                "createGroupRoleGroupId:name:title:description:powers:",
                "updateGroupRoleGroupId:roleId:name:title:description:powers:",
                "deleteGroupRoleGroupId:roleId:",
            ]),
            groupInfoUpdate: hasAny([
                "updateGroupInfoGroupId:charter:showInList:insigniaId:membershipFee:openEnrollment:allowPublish:maturePublish:",
            ]),
            groupLandParcels: hasAny([
                "requestGroupOwnedParcelsGroupId:timeoutMs:completionHandler:",
                "requestGroupOwnedParcelsGroupId:completionHandler:",
            ]),
            groupLandContribution: hasAny([
                "setGroupContributionGroupId:contribution:",
            ]),
            groupAccounting: hasAny([
                "requestGroupAccountSummaryGroupId:intervalDays:currentInterval:timeoutMs:completionHandler:",
                "requestGroupAccountDetailsGroupId:intervalDays:currentInterval:timeoutMs:completionHandler:",
                "requestGroupAccountTransactionsGroupId:intervalDays:currentInterval:timeoutMs:completionHandler:",
            ]),
            requestRegionInfo: hasAny([
                "requestRegionInfoTimeoutMs:completionHandler:",
                "requestRegionInfo",
            ]),
            estateOwnerMessage: hasAny([
                "sendEstateOwnerMessageMethod:invoice:params:",
            ]),
            landStatTopObjects: hasAny([
                "requestLandStatReportType:filter:timeoutMs:completionHandler:",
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
    public let baseMask: Int64
    public let ownerMask: Int64
    public let groupMask: Int64
    public let everyoneMask: Int64
    public let nextOwnerMask: Int64
    public let clickAction: Int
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
        baseMask: Int64 = 0,
        ownerMask: Int64 = 0,
        groupMask: Int64 = 0,
        everyoneMask: Int64 = 0,
        nextOwnerMask: Int64 = 0,
        clickAction: Int = 0,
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
        self.baseMask = baseMask
        self.ownerMask = ownerMask
        self.groupMask = groupMask
        self.everyoneMask = everyoneMask
        self.nextOwnerMask = nextOwnerMask
        self.clickAction = clickAction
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

    public var labelKey: L10nKey {
        switch self {
        case .all: return L10n.Shell.Typed.EnumLabel.areaSearchAll
        case .objects: return L10n.Shell.Typed.EnumLabel.areaSearchObjects
        case .avatars: return L10n.Shell.Typed.EnumLabel.areaSearchAvatars
        case .animesh: return L10n.Shell.Typed.EnumLabel.areaSearchAnimesh
        }
    }
}

/// Permission mask filter for Area Search (Copy, Modify, Transfer).
public struct AreaSearchPermissionFilter: Equatable, Hashable, Sendable {
    public static let none = AreaSearchPermissionFilter()

    public static let permTransfer: Int64 = 0x0000_2000
    public static let permModify: Int64 = 0x0000_4000
    public static let permCopy: Int64 = 0x0000_8000

    public var requireCopy: Bool
    public var requireModify: Bool
    public var requireTransfer: Bool

    public init(
        requireCopy: Bool = false,
        requireModify: Bool = false,
        requireTransfer: Bool = false
    ) {
        self.requireCopy = requireCopy
        self.requireModify = requireModify
        self.requireTransfer = requireTransfer
    }

    public var isActive: Bool {
        requireCopy || requireModify || requireTransfer
    }

    /// Evaluates whether `metadata` satisfies all requested permission flags
    /// using `ownerMask` (falling back to `baseMask` when `ownerMask == 0`)
    /// unioned with `everyoneMask`.
    public func matches(metadata: WorldObjectMetadata?) -> Bool {
        guard isActive else { return true }
        guard let metadata else { return false }
        let effectiveMask: Int64 = (metadata.ownerMask != 0 ? metadata.ownerMask : metadata.baseMask)
            | metadata.everyoneMask
        if requireCopy && (effectiveMask & Self.permCopy) == 0 {
            return false
        }
        if requireModify && (effectiveMask & Self.permModify) == 0 {
            return false
        }
        if requireTransfer && (effectiveMask & Self.permTransfer) == 0 {
            return false
        }
        return true
    }
}

/// Sort order for Area Search results.
public enum AreaSearchSortOption: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case distance
    case name
    case price
    case owner

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .distance: return "Distance"
        case .name: return "Name"
        case .price: return "Price"
        case .owner: return "Owner"
        }
    }

    public var labelKey: L10nKey {
        switch self {
        case .distance: return L10n.Shell.Docked.areaSortDistance
        case .name: return L10n.Shell.Docked.areaSortName
        case .price: return L10n.Shell.Docked.areaSortPrice
        case .owner: return L10n.Shell.Docked.areaSortOwner
        }
    }
}

/// Lightweight sort projection for Area Search results so sorting logic can be
/// unit-tested in `LinkpointCore` independently of UI rows.
public struct AreaSearchSortEntry<Payload>: Sendable where Payload: Sendable {
    public let payload: Payload
    public let localId: Int64
    public let displayName: String
    public let distanceMetres: Double?
    public let isForSale: Bool
    public let salePrice: Int
    public let ownerName: String?

    public init(
        payload: Payload,
        localId: Int64,
        displayName: String,
        distanceMetres: Double?,
        isForSale: Bool,
        salePrice: Int,
        ownerName: String?
    ) {
        self.payload = payload
        self.localId = localId
        self.displayName = displayName
        self.distanceMetres = distanceMetres
        self.isForSale = isForSale
        self.salePrice = salePrice
        self.ownerName = ownerName
    }
}

/// Pure-Swift Area Search filter matching live object names, descriptions,
/// creators, owners, local IDs, UUIDs, kinds, permissions, and price bounds.
public enum AreaSearchFilter {
    public static func matches(
        query: String,
        kind: AreaSearchKindFilter = .all,
        forSaleOnly: Bool = false,
        permissions: AreaSearchPermissionFilter = .none,
        minPrice: Int? = nil,
        maxPrice: Int? = nil,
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

        if !permissions.matches(metadata: metadata) {
            return false
        }

        if minPrice != nil || maxPrice != nil {
            guard let metadata, metadata.isForSale else {
                return false
            }
            if let minPrice, metadata.salePrice < minPrice {
                return false
            }
            if let maxPrice, metadata.salePrice > maxPrice {
                return false
            }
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

    /// Sort Area Search entries deterministically by Distance, Name, Price, or Owner.
    public static func sort<Payload: Sendable>(
        _ entries: [AreaSearchSortEntry<Payload>],
        by option: AreaSearchSortOption
    ) -> [AreaSearchSortEntry<Payload>] {
        entries.sorted { lhs, rhs in
            switch option {
            case .distance:
                let ld = validDistance(lhs.distanceMetres) ?? .greatestFiniteMagnitude
                let rd = validDistance(rhs.distanceMetres) ?? .greatestFiniteMagnitude
                if ld != rd { return ld < rd }
                return compareByNameThenId(lhs, rhs)
            case .name:
                let cmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                let ld = validDistance(lhs.distanceMetres) ?? .greatestFiniteMagnitude
                let rd = validDistance(rhs.distanceMetres) ?? .greatestFiniteMagnitude
                if ld != rd { return ld < rd }
                return lhs.localId < rhs.localId
            case .price:
                if lhs.isForSale != rhs.isForSale { return lhs.isForSale }
                if lhs.isForSale && rhs.isForSale && lhs.salePrice != rhs.salePrice {
                    return lhs.salePrice < rhs.salePrice
                }
                return compareByNameThenId(lhs, rhs)
            case .owner:
                let lo = normalizedOwner(lhs.ownerName)
                let ro = normalizedOwner(rhs.ownerName)
                switch (lo, ro) {
                case (let l?, let r?):
                    let cmp = l.localizedCaseInsensitiveCompare(r)
                    if cmp != .orderedSame { return cmp == .orderedAscending }
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                case (nil, nil):
                    break
                }
                return compareByNameThenId(lhs, rhs)
            }
        }
    }

    private static func validDistance(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func normalizedOwner(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func compareByNameThenId<Payload: Sendable>(
        _ lhs: AreaSearchSortEntry<Payload>,
        _ rhs: AreaSearchSortEntry<Payload>
    ) -> Bool {
        let cmp = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
        if cmp != .orderedSame { return cmp == .orderedAscending }
        return lhs.localId < rhs.localId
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

public struct ParcelAccessListsPayload: Equatable, Sendable {
    public let allowed: [ParcelAccessEntry]
    public let banned: [ParcelAccessEntry]

    public init(allowed: [ParcelAccessEntry], banned: [ParcelAccessEntry]) {
        self.allowed = allowed
        self.banned = banned
    }
}

/// Editable parcel property payload sent to `updateParcelProperties`.
public struct ParcelPropertyUpdateDraft: Equatable, Sendable {
    public var name: String
    public var descriptionText: String
    public var musicUrl: String
    public var mediaUrl: String
    public var obscureMusic: Bool
    public var obscureMedia: Bool
    public var flags: UInt32
    public var salePrice: Int?
    public var authorizedBuyerId: UUID?
    public var updatesSaleInfo: Bool

    public init(
        name: String,
        descriptionText: String,
        musicUrl: String,
        mediaUrl: String,
        obscureMusic: Bool = false,
        obscureMedia: Bool = false,
        flags: UInt32,
        salePrice: Int? = nil,
        authorizedBuyerId: UUID? = nil,
        updatesSaleInfo: Bool = false
    ) {
        self.name = name
        self.descriptionText = descriptionText
        self.musicUrl = musicUrl
        self.mediaUrl = mediaUrl
        self.obscureMusic = obscureMusic
        self.obscureMedia = obscureMedia
        self.flags = flags
        self.salePrice = salePrice
        self.authorizedBuyerId = authorizedBuyerId
        self.updatesSaleInfo = updatesSaleInfo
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

// MARK: - Object Properties Capability Probe, Mapping & Batch Prefetch Policy

/// Objective-C selectors checked on `linkpoint_base.ViewerSession` when probing
/// runtime support for live object properties (`requestObjectProperties(ids:requestFlags:)`
/// and `propertiesStore`), keeping legacy selectors as fallbacks.
public enum LinkpointBaseCapabilityProbe {
    public static let objectPropertiesSelectors: [String] = [
        "requestObjectPropertiesIds:requestFlags:completionHandler:",
        "propertiesStore",
        "inspectObjectLocalId:",
        "requestObjectPropertiesLocalId:",
        "objectProperties",
    ]

    public static func supportsObjectProperties(
        respondsToSelector: (String) -> Bool
    ) -> Bool {
        objectPropertiesSelectors.contains(where: respondsToSelector)
    }
}

/// Pure-Swift projection of `linkpoint_base.ObjectProperties` fields so
/// mapping into `WorldObjectMetadata` and `ObjectPropertiesSnapshot` is
/// deterministic and unit-testable without importing `linkpoint_base`.
public struct RawObjectProperties: Equatable, Sendable {
    public let fullId: UUID?
    public let name: String
    public let descriptionText: String
    public let creatorId: UUID?
    public let ownerId: UUID?
    public let groupId: UUID?
    public let saleType: Int
    public let salePrice: Int
    public let baseMask: Int64
    public let ownerMask: Int64
    public let groupMask: Int64
    public let everyoneMask: Int64
    public let nextOwnerMask: Int64
    public let clickAction: Int

    public init(
        fullId: UUID? = nil,
        name: String = "",
        descriptionText: String = "",
        creatorId: UUID? = nil,
        ownerId: UUID? = nil,
        groupId: UUID? = nil,
        saleType: Int = 0,
        salePrice: Int = 0,
        baseMask: Int64 = 0,
        ownerMask: Int64 = 0,
        groupMask: Int64 = 0,
        everyoneMask: Int64 = 0,
        nextOwnerMask: Int64 = 0,
        clickAction: Int = 0
    ) {
        self.fullId = fullId
        self.name = name
        self.descriptionText = descriptionText
        self.creatorId = creatorId
        self.ownerId = ownerId
        self.groupId = groupId
        self.saleType = saleType
        self.salePrice = max(0, salePrice)
        self.baseMask = baseMask
        self.ownerMask = ownerMask
        self.groupMask = groupMask
        self.everyoneMask = everyoneMask
        self.nextOwnerMask = nextOwnerMask
        self.clickAction = clickAction
    }
}

/// Maps `RawObjectProperties` (from `ViewerSession.propertiesStore` or
/// `requestObjectProperties(ids:requestFlags:)`) into `WorldObjectMetadata`
/// and `ObjectPropertiesSnapshot`, never fabricating missing names or prices.
enum ObjectPropertiesMapper {
    static let nilUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    static func normalizedUUID(_ uuid: UUID?) -> UUID? {
        guard let uuid, uuid != nilUUID else { return nil }
        return uuid
    }

    static func normalizedText(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func worldMetadata(
        localId: Int64,
        raw: RawObjectProperties,
        isAvatar: Bool = false,
        isAnimeshRoot: Bool = false,
        parentId: Int64 = 0,
        knownAgentNames: [UUID: String] = [:]
    ) -> WorldObjectMetadata {
        let creatorId = normalizedUUID(raw.creatorId)
        let ownerId = normalizedUUID(raw.ownerId)
        let groupId = normalizedUUID(raw.groupId)
        let creatorName = creatorId.flatMap { normalizedText(knownAgentNames[$0]) }
        let ownerName = ownerId.flatMap { normalizedText(knownAgentNames[$0]) }
        return WorldObjectMetadata(
            localId: localId,
            fullId: normalizedUUID(raw.fullId),
            name: raw.name.trimmingCharacters(in: .whitespacesAndNewlines),
            descriptionText: raw.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines),
            creatorId: creatorId,
            creatorName: creatorName,
            ownerId: ownerId,
            ownerName: ownerName,
            groupId: groupId,
            saleType: raw.saleType,
            salePrice: max(0, raw.salePrice),
            baseMask: raw.baseMask,
            ownerMask: raw.ownerMask,
            groupMask: raw.groupMask,
            everyoneMask: raw.everyoneMask,
            nextOwnerMask: raw.nextOwnerMask,
            clickAction: raw.clickAction,
            isAvatar: isAvatar,
            isAnimeshRoot: isAnimeshRoot,
            parentId: parentId
        )
    }

    static func snapshot(
        from metadata: WorldObjectMetadata
    ) -> ObjectPropertiesSnapshot {
        ObjectPropertiesSnapshot(
            localId: metadata.localId,
            objectId: metadata.fullId,
            name: metadata.name,
            description: metadata.descriptionText,
            creatorId: metadata.creatorId,
            ownerId: metadata.ownerId,
            saleType: metadata.saleType,
            saleTypeLabel: metadata.saleTypeLabel,
            salePrice: metadata.salePrice,
            baseMask: metadata.baseMask,
            ownerMask: metadata.ownerMask,
            groupMask: metadata.groupMask,
            everyoneMask: metadata.everyoneMask,
            nextOwnerMask: metadata.nextOwnerMask,
            clickAction: metadata.clickAction
        )
    }
}

/// Pure-Swift permission-gating policy for in-world object Take and Take Copy
/// actions (`DeRezObject`, Low 291), matching Firestorm and Second Life rules:
/// - Take requires non-avatar, active session, live `takeObject` capability,
///   and `ownerId == selfId` (ignoring nil UUIDs).
/// - Take Copy requires non-avatar, active session, live `takeObjectCopy`
///   capability, and either owner effective copy (`ownerMask & baseMask & permCopy != 0`)
///   or Anyone Copy (`everyoneMask & permCopy != 0`).
public enum ObjectTakePolicy {
    public static let permCopy: Int64 = 0x0000_8000

    public struct Eligibility: Equatable, Sendable {
        public let canTake: Bool
        public let canTakeCopy: Bool

        public init(canTake: Bool, canTakeCopy: Bool) {
            self.canTake = canTake
            self.canTakeCopy = canTakeCopy
        }

        public static let none = Eligibility(canTake: false, canTakeCopy: false)
    }

    public static func evaluate(
        isAvatar: Bool,
        hasActiveSession: Bool,
        capabilities: LinkpointBaseCapabilities,
        selfId: UUID?,
        ownerId: UUID?,
        baseMask: Int64,
        ownerMask: Int64,
        everyoneMask: Int64
    ) -> Eligibility {
        guard !isAvatar, hasActiveSession else {
            return .none
        }
        let normalizedSelf = ObjectPropertiesMapper.normalizedUUID(selfId)
        let normalizedOwner = ObjectPropertiesMapper.normalizedUUID(ownerId)
        let isOwnedBySelf = normalizedSelf != nil && normalizedSelf == normalizedOwner

        let canTake = capabilities.takeObject && isOwnedBySelf
        let ownerCanCopy = isOwnedBySelf && ((ownerMask & baseMask & permCopy) != 0)
        let anyoneCanCopy = (everyoneMask & permCopy) != 0
        let canTakeCopy = capabilities.takeObjectCopy && (ownerCanCopy || anyoneCanCopy)

        return Eligibility(canTake: canTake, canTakeCopy: canTakeCopy)
    }
}

/// One candidate object queued for batched `requestObjectProperties(ids:requestFlags:)`.
struct ObjectPropertiesPrefetchCandidate: Equatable, Sendable {
    let localId: Int64
    let fullId: UUID
    let parentId: Int64

    var isRoot: Bool { parentId == 0 }
}

/// Pure-Swift batch selection, root-prim prioritization, deduplication, and
/// bounded chunking policy for `requestObjectProperties(ids:requestFlags:)`.
enum ObjectPropertiesPrefetchPolicy {
    static let defaultChunkSize = 20
    static let defaultMaxObjectsPerPass = 200
    static let defaultInterChunkDelayNanoseconds: UInt64 = 120_000_000

    static func selectCandidates(
        from objects: [TextModeObject],
        cachedByLocalId: [Int64: WorldObjectMetadata],
        alreadyRequestedIds: Set<UUID>,
        maxCount: Int = defaultMaxObjectsPerPass
    ) -> [ObjectPropertiesPrefetchCandidate] {
        guard maxCount > 0 else { return [] }
        var seen = alreadyRequestedIds
        var roots: [ObjectPropertiesPrefetchCandidate] = []
        var children: [ObjectPropertiesPrefetchCandidate] = []

        for obj in objects {
            guard !obj.isAvatar else { continue }
            guard let fullIdString = obj.fullId,
                  let uuid = ObjectPropertiesMapper.normalizedUUID(UUID(uuidString: fullIdString)) else {
                continue
            }
            if let cached = cachedByLocalId[obj.localId],
               ObjectPropertiesMapper.normalizedText(cached.name) != nil {
                continue
            }
            if ObjectPropertiesMapper.normalizedText(obj.name) != nil {
                continue
            }
            guard seen.insert(uuid).inserted else { continue }
            let candidate = ObjectPropertiesPrefetchCandidate(
                localId: obj.localId,
                fullId: uuid,
                parentId: obj.parentId
            )
            if candidate.isRoot {
                roots.append(candidate)
            } else {
                children.append(candidate)
            }
        }

        return Array((roots + children).prefix(maxCount))
    }

    static func chunked<T>(
        _ items: [T],
        chunkSize: Int = defaultChunkSize
    ) -> [[T]] {
        guard !items.isEmpty else { return [] }
        let boundedSize = max(1, chunkSize)
        var chunks: [[T]] = []
        chunks.reserveCapacity((items.count + boundedSize - 1) / boundedSize)
        var index = 0
        while index < items.count {
            let end = min(index + boundedSize, items.count)
            chunks.append(Array(items[index ..< end]))
            index = end
        }
        return chunks
    }
}
