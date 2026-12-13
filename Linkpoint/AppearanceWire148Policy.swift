// Linkpoint for iOS - appearance wire encoding / legacy bake
// sync (mirror cycle 488).
//
// Swift translation of Android PR #148, merge
// f512f59a0fde9764a4469a9d38d883051d80bdbd ("Fix appearance
// wire encoding, legacy bake sync, and AvatarAppearance
// decoding", 8 files +556/-69, read via PAT route): zero-coded
// AgentSetAppearance with WearableData, shared appearance
// builder + estimateAvatarSize, client AgentWearablesUpdate
// REMOVED (simulator-only Trusted; clients send
// AgentIsNowWearing), AgentCachedTextureResponse legacy bake
// handshake, AvatarAppearance decode hardening (remaining-byte
// guards + AttachmentBlock). Prior cycles credited, not
// duplicated: 423/422 (PR #59/#69 wearables foundation/COF -
// this cycle supersedes their client-send rule), 420 wearable
// resolution, AvatarTextureSlots/BoM resolver already in
// PredictiveTexturePreloader.swift, 487 shape editor.
// Android f9413493 is PR #177 (confirm/undo), NOT this target;
// queued separately by the coordinator.
// No Xcode here - UNVERIFIED-ON-APPLE, Appetize owed.
//
// iOS parameters: Swift/SwiftUI, touch, single-window phone/
// tablet, safe areas owned by shell, strict lifecycle. Pure
// value-type policy: no SwiftUI/UIKit/network. Shell/base own
// circuit, TextureEntry bytes, scene store; this pins the
// wire decisions those callers must make.

import Foundation

struct AppearanceAvatarSize: Equatable {
    var width: Double
    var depth: Double
    var height: Double
}

enum AppearanceWire148Policy {
    static let msgAgentSetAppearanceLow = 84
    static let msgAvatarAppearanceLow = 158
    static let msgAgentWearablesRequestLow = 381
    static let msgAgentWearablesUpdateLow = 382
    static let msgAgentIsNowWearingLow = 383
    static let msgAgentCachedTextureLow = 384
    static let msgAgentCachedTextureResponseLow = 385

    // AgentSetAppearance is Zerocoded on the wire (PR #148
    // Outgoing.zeroCoded -> PacketCodec.encodeZeroCoded).
    static let agentSetAppearanceZeroCoded = true
    static let agentSetAppearanceReliable = true

    // Client must NEVER send AgentWearablesUpdate (Trusted,
    // simulator-only; kept Android-side for test mocks only).
    // Transmitting worn wearables sends AgentIsNowWearing only;
    // the wearable serial still advances per transmit.
    static let clientSendsAgentWearablesUpdate = false
    static let transmitVerbs = ["AgentIsNowWearing"]
    static let serialAdvancesOnTransmit = true

    // EBakedTextureIndex 0...10 (AgentCachedTexture /
    // AgentSetAppearance.WearableData) -> TextureEntry face
    // slot. Cycle 489 reconciliation vs Android f9413493
    // AvatarTextureSlots (LLAvatarAppearanceDefines): head 8,
    // upper 9, lower 10, eyes 11, skirt 19, hair 20,
    // leftArm 40, leftLeg 41, aux1 42, aux2 43, aux3 44.
    // (Cycle 488 had skirt 12/hair 19/leftArm 20/.../aux3 24.)
    static let bakedIndexToSlotTable = [8, 9, 10, 11, 19, 20, 40, 41, 42, 43, 44]
    static func bakedIndexToSlot(_ bakedIndex: Int) -> Int? {
        guard bakedIndex >= 0, bakedIndex < bakedIndexToSlotTable.count else { return nil }
        return bakedIndexToSlotTable[bakedIndex]
    }

    // VisualParams.estimateAvatarSize: IDX_HEIGHT = 25
    // (param id 33); byte 0...255 -> height 1.10...2.40 m
    // (neutral ~0.50 -> 1.75 m); absent index -> default
    // (0.45, 0.60, 1.75). Width/depth never vary.
    static let idxHeight = 25
    static let defaultAvatarSize = AppearanceAvatarSize(width: 0.45, depth: 0.6, height: 1.75)
    static func estimateAvatarSize(visualParams: [UInt8]) -> AppearanceAvatarSize {
        guard idxHeight < visualParams.count else { return defaultAvatarSize }
        let normalized = Double(visualParams[idxHeight]) / 255.0
        return AppearanceAvatarSize(
            width: defaultAvatarSize.width,
            depth: defaultAvatarSize.depth,
            height: 1.10 + normalized * 1.30
        )
    }

    // WearableData for AgentSetAppearance: cached bake hashes
    // sorted by baked index, as (cacheId, textureIndex).
    static func wearableData(
        cacheHashes: [Int: UUID]
    ) -> [(cacheId: UUID, textureIndex: Int)] {
        cacheHashes.keys.sorted().map { (cacheId: cacheHashes[$0]!, textureIndex: $0) }
    }

    // AgentWearablesRequest is sent ONCE per login: only when
    // not yet synced from server AND not already sent (atomic
    // compare-and-set Android-side; reset on logout/clear).
    static func shouldSendWearablesRequest(
        syncedFromServer: Bool, alreadySent: Bool
    ) -> Bool {
        !syncedFromServer && !alreadySent
    }

    // Legacy bake handshake: AgentCachedTextureResponse
    // entries merge into the baked-texture cache only for
    // self (or NULL agent); NULL / unset (IMG_DEFAULT_AVATAR)
    // ids preserve the known texture instead of clearing it.
    static let nullId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    static let imgDefaultAvatar = UUID(uuidString: "c228d1cf-4b5d-4ba8-84f4-899a0796aa97")!
    static func isUnsetTexture(_ id: UUID) -> Bool {
        id == nullId || id == imgDefaultAvatar
    }

    static func mergeCachedTextures(
        existing: [Int: UUID],
        entries: [(textureIndex: Int, textureId: UUID)],
        agentMatchesSelfOrNull: Bool
    ) -> [Int: UUID] {
        guard agentMatchesSelfOrNull else { return existing }
        var merged = existing
        for entry in entries where !isUnsetTexture(entry.textureId) {
            merged[entry.textureIndex] = entry.textureId
        }
        return merged
    }

    // A response with no waiter triggers an initial
    // AgentSetAppearance (self/NULL agent, circuit present);
    // a waited response completes the waiter instead.
    static func cachedTextureResponseAction(
        hasWaiter: Bool, agentMatchesSelfOrNull: Bool, circuitPresent: Bool
    ) -> String {
        if hasWaiter { return "completeWaiter" }
        if agentMatchesSelfOrNull && circuitPresent { return "sendAgentSetAppearance" }
        return "ignore"
    }

    // AvatarAppearance (Low 158) decode hardening: every
    // variable block is remaining-byte guarded; a truncated
    // block stops that block, never the whole message.
    // VisualParam: count u8, then min(count, remaining) bytes.
    static func clampedParamCount(declared: Int, remaining: Int) -> Int {
        max(0, min(declared, remaining))
    }

    // AppearanceData 9 B/item, AppearanceHover 12 B/item,
    // AttachmentBlock 17 B/item (id 16 + point u8, parsed
    // into attachments - previously dropped).
    static let appearanceDataEntryBytes = 9
    static let appearanceHoverEntryBytes = 12
    static let attachmentEntryBytes = 17
    static func decodableEntryCount(
        declared: Int, remaining: Int, entryBytes: Int
    ) -> Int {
        guard entryBytes > 0 else { return 0 }
        return max(0, min(declared, remaining / entryBytes))
    }

    // AgentCachedTextureResponse entry: textureId 16 +
    // textureIndex u8 = 17 B minimum; hostName str1 is
    // optional (absent/unparseable -> "").
    static let cachedTextureEntryMinBytes = 17
}
