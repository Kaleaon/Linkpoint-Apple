// Linkpoint for iOS & macOS — 3D avatar name tag & in-world hover text billboard system.
//
// Pure-Swift settings, projection, culling/fade, back-to-front sorting, and bounded
// shelf-packed LRU atlas bookkeeping shared by `WorldRenderEngine`, `RenderingSettingsStore`,
// and `MetalHudOverlayRenderer`.

import Foundation
import simd

/// Display mode for floating 3D avatar name tags above residents in the viewport.
enum NameTagDisplayMode: String, CaseIterable, Codable, Equatable, Hashable, Identifiable {
    case off
    case othersOnly
    case all

    var id: String { rawValue }
}

/// Accent color tint applied to avatar name tags for friends.
enum FriendNameTagColor: String, CaseIterable, Codable, Equatable, Hashable, Identifiable {
    case gold
    case green
    case cyan
    case lavender

    var id: String { rawValue }

    var rgb: SIMD3<Float> {
        switch self {
        case .gold:
            return SIMD3<Float>(1.0, 0.84, 0.28)
        case .green:
            return SIMD3<Float>(0.36, 0.90, 0.52)
        case .cyan:
            return SIMD3<Float>(0.32, 0.86, 0.98)
        case .lavender:
            return SIMD3<Float>(0.76, 0.62, 1.0)
        }
    }
}

/// Persisted visibility and distance settings for 3D name tags and floating object hover text.
struct WorldBillboardLabelSettings: Codable, Equatable, Hashable {
    static let minMaxDistanceMeters: Float = 8.0
    static let maxMaxDistanceMeters: Float = 256.0
    static let defaultMaxDistanceMeters: Float = 64.0
    static let defaultSettings = WorldBillboardLabelSettings()

    var nameTagMode: NameTagDisplayMode = .othersOnly
    var showUsername: Bool = true
    var showDistance: Bool = true
    var friendColor: FriendNameTagColor = .gold
    var showHoverText: Bool = true
    var maxDistanceMeters: Float = WorldBillboardLabelSettings.defaultMaxDistanceMeters
    /// Mirror cycle 937: overhead chat-bubble prefs
    /// (Android Prefs show_chat_bubbles default true,
    /// show_object_chat_bubbles default false,
    /// chat_bubble_opacity 0.40...1.00 default 0.80,
    /// chat_bubble_fade_seconds 5/12/20 default 12).
    /// Saved values only; effective(...) applies the
    /// Privacy Shield / RLVa gates without mutating
    /// them. No utterance consumer exists on iOS yet.
    var showChatBubbles: Bool = true
    var showObjectChatBubbles: Bool = false
    var chatBubbleOpacity: Float = 0.80
    var chatBubbleFadeSeconds: Int = 12

    var isAnyLabelEnabled: Bool {
        nameTagMode != .off || showHoverText
            || showChatBubbles
    }

    func clamped() -> WorldBillboardLabelSettings {
        var copy = self
        copy.maxDistanceMeters = min(
            max(copy.maxDistanceMeters, Self.minMaxDistanceMeters),
            Self.maxMaxDistanceMeters
        )
        // Android MIN/MAX_CHAT_BUBBLE_OPACITY and
        // sanitizeChatBubbleFadeSeconds (5/12/20 else 12).
        copy.chatBubbleOpacity = min(
            max(copy.chatBubbleOpacity, 0.40), 1.00
        )
        if ![5, 12, 20].contains(copy.chatBubbleFadeSeconds) {
            copy.chatBubbleFadeSeconds = 12
        }
        return copy
    }

    /// Session 1788: Privacy Shield effective copy
    /// (Android PrivacyShieldState.effectiveShowHoverText
    /// / effectiveShowAvatarNameplates, with the saved
    /// name-tag mode as the saved nameplate pref). While
    /// the shield is active hover text and name tags are
    /// suppressed; the saved settings are never mutated,
    /// so turning the shield off restores them exactly.
    /// Session 1789: RLVa @shownames/@shownametags now
    /// feeds the same copy (Android nameplates = saved
    /// AND rlvaAllowsNames AND shield inactive; hover
    /// text has no RLVa term, so @shownames alone never
    /// hides hover text). Neither gate mutates the
    /// saved settings, and lifting one never un-hides
    /// what the other still hides.
    /// Mirror cycle 937: overhead bubbles join the
    /// same effective copy (Android
    /// effectiveShowChatBubbles = saved AND RLVa
    /// @recvchat allows receiving chat AND shield
    /// inactive). @shownames has NO bubble term and
    /// @recvchat has no name/hover term; each gate
    /// suppresses only its own surface, and lifting
    /// one never un-hides what another still hides.
    /// Object bubbles ride the master bubble gate
    /// (Android includeChatBubbles && showObject),
    /// so their saved pref is left untouched here.
    func effective(
        privacyShieldActive: Bool,
        rlvaHideNames: Bool = false,
        rlvaCanReceiveChat: Bool = true
    ) -> WorldBillboardLabelSettings {
        guard privacyShieldActive || rlvaHideNames
            || !rlvaCanReceiveChat
        else { return self }
        var copy = self
        if privacyShieldActive {
            copy.showHoverText = false
        }
        if privacyShieldActive || !rlvaCanReceiveChat {
            copy.showChatBubbles = false
        }
        if privacyShieldActive || rlvaHideNames {
            copy.nameTagMode = .off
        }
        return copy
    }
}

/// Mirror cycle 937: decode tolerance for settings
/// persisted before the chat-bubble fields existed.
/// Synthesized decoding would reject the old JSON
/// (missing keys) and RenderingSettingsStore would
/// silently reset every saved billboard pref to
/// defaults; missing keys now take the Android
/// defaults above. Encoding stays synthesized.
extension WorldBillboardLabelSettings {
    enum CodingKeys: String, CodingKey {
        case nameTagMode, showUsername, showDistance
        case friendColor, showHoverText, maxDistanceMeters
        case showChatBubbles, showObjectChatBubbles
        case chatBubbleOpacity, chatBubbleFadeSeconds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        let defaults = WorldBillboardLabelSettings()
        nameTagMode = try container.decodeIfPresent(
            NameTagDisplayMode.self, forKey: .nameTagMode
        )
            ?? defaults.nameTagMode
        showUsername = try container.decodeIfPresent(
            Bool.self, forKey: .showUsername
        )
            ?? defaults.showUsername
        showDistance = try container.decodeIfPresent(
            Bool.self, forKey: .showDistance
        )
            ?? defaults.showDistance
        friendColor = try container.decodeIfPresent(
            FriendNameTagColor.self, forKey: .friendColor
        )
            ?? defaults.friendColor
        showHoverText = try container.decodeIfPresent(
            Bool.self, forKey: .showHoverText
        )
            ?? defaults.showHoverText
        maxDistanceMeters = try container.decodeIfPresent(
            Float.self, forKey: .maxDistanceMeters
        )
            ?? defaults.maxDistanceMeters
        showChatBubbles = try container.decodeIfPresent(
            Bool.self, forKey: .showChatBubbles
        )
            ?? defaults.showChatBubbles
        showObjectChatBubbles = try container
            .decodeIfPresent(
                Bool.self, forKey: .showObjectChatBubbles
            )
            ?? defaults.showObjectChatBubbles
        chatBubbleOpacity = try container.decodeIfPresent(
            Float.self, forKey: .chatBubbleOpacity
        )
            ?? defaults.chatBubbleOpacity
        chatBubbleFadeSeconds = try container
            .decodeIfPresent(
                Int.self, forKey: .chatBubbleFadeSeconds
            )
            ?? defaults.chatBubbleFadeSeconds
    }
}

/// Kind of 3D in-world billboard label.
enum WorldBillboardLabelKind: Int, Equatable, Hashable {
    case avatarNameTag
    case hoverText
    /// Mirror cycle 937: overhead chat bubble
    /// (Android ProjectedWorldLabels chat-bubble
    /// labels); no iOS utterance consumer yet.
    case chatBubble
}

/// Quantized texture cache key so distance fade alpha changes reuse the cached rasterized glyph slab.
struct WorldBillboardTextureKey: Equatable, Hashable {
    var kind: WorldBillboardLabelKind
    var primaryText: String
    var secondaryText: String?
    var colorR8: UInt8
    var colorG8: UInt8
    var colorB8: UInt8
    var scaleBucket: Int
    var fontSizeBucket: Int

    init(
        kind: WorldBillboardLabelKind,
        primaryText: String,
        secondaryText: String?,
        color: SIMD3<Float>,
        contentScale: Float,
        baseFontPointSize: Float
    ) {
        self.kind = kind
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        colorR8 = UInt8(min(max((color.x * 255.0).rounded(), 0), 255))
        colorG8 = UInt8(min(max((color.y * 255.0).rounded(), 0), 255))
        colorB8 = UInt8(min(max((color.z * 255.0).rounded(), 0), 255))
        scaleBucket = max(Int((contentScale * 10.0).rounded()), 10)
        fontSizeBucket = max(Int((baseFontPointSize * 10.0).rounded()), 80)
    }
}

/// Formatted 3D billboard label ready for atlas lookup and GPU instancing.
struct WorldBillboardLabelDescriptor: Equatable, Hashable {
    var entityId: Int64
    var kind: WorldBillboardLabelKind
    var primaryText: String
    var secondaryText: String?
    var textColor: SIMD3<Float>
    var alpha: Float
    var hasBackdrop: Bool
    var cacheKey: WorldBillboardTextureKey
}

/// Camera-projected 3D billboard label in Metal NDC space (`x, y in [-1, 1]`, `depth in [0, 1]`).
struct ProjectedBillboardLabel: Equatable {
    var descriptor: WorldBillboardLabelDescriptor
    var ndcCenter: SIMD2<Float>
    var ndcDepth: Float
    var distanceMeters: Float
    var viewDepth: Float
}

/// Pure-Swift 3D anchor projection, distance culling/fade, and back-to-front sorting for
/// in-world avatar name tags and non-HUD `llSetText` floating text labels.
enum WorldBillboardLabelProjector {
    static let maxVisibleLabels = 128
    static let minCameraDistanceMeters: Float = 0.25
    static let fadeStartFraction: Float = 0.78
    static let frustumMarginNdc: Float = 1.35
    static let defaultAvatarLabelColor = SIMD3<Float>(0.96, 0.97, 1.0)
    // Session 1793: Android ProjectedWorldLabels
    // chat-bubble constants (whisper/normal/shout
    // culling ranges, head/object extra Z, fade
    // window cap).
    static let chatWhisperMaxDistanceMeters: Float = 10
    static let chatNormalMaxDistanceMeters: Float = 20
    static let chatShoutMaxDistanceMeters: Float = 100
    static let chatBubbleHeadExtraZ: Float = 0.22
    static let chatBubbleObjectExtraZ: Float = 0.45
    static let maxChatFadeWindowMs: Int64 = 2_000

    /// Android computeChatBubbleAlpha: opaque
    /// through the hold, linear fade over the
    /// final min(2s, duration/3) window.
    static func chatBubbleAlpha(
        ageMs: Int64,
        durationMs: Int64
    ) -> Float {
        if durationMs <= 0 || ageMs >= durationMs {
            return 0
        }
        if ageMs <= 0 { return 1 }
        let fadeWindowMs = min(
            maxChatFadeWindowMs,
            max(durationMs / 3, 1)
        )
        let remainingMs = durationMs - ageMs
        if remainingMs >= fadeWindowMs { return 1 }
        return min(max(
            Float(remainingMs) / Float(fadeWindowMs),
            0
        ), 1)
    }

    /// Android maxChatBubbleDistanceMeters:
    /// ChatType whisper 0 / shout 2, else normal,
    /// capped by the label max distance.
    static func maxChatBubbleDistanceMeters(
        chatType: Int,
        maxDistanceMeters: Float
    ) -> Float {
        let chatRange: Float
        switch chatType {
        case 0:
            chatRange = chatWhisperMaxDistanceMeters
        case 2:
            chatRange = chatShoutMaxDistanceMeters
        default:
            chatRange = chatNormalMaxDistanceMeters
        }
        return min(maxDistanceMeters, chatRange)
    }

    struct ActiveChatBubble: Equatable {
        var text: String
        var alpha: Float
        var chatType: Int
    }

    /// Android buildActiveChatBubble: newest two
    /// unexpired lines of the expected speaker
    /// kind, joined, alpha from the newest line.
    static func buildActiveChatBubble(
        utterances: [OverheadChatUtterance]?,
        expectObject: Bool,
        nowMs: Int64,
        durationMs: Int64
    ) -> ActiveChatBubble? {
        guard let utterances, !utterances.isEmpty,
              durationMs > 0 else { return nil }
        let active = utterances.filter { utterance in
            utterance.isObject == expectObject
                && chatBubbleAlpha(
                    ageMs: nowMs - utterance.timestampMs,
                    durationMs: durationMs
                ) > 0
        }
        guard !active.isEmpty else { return nil }
        let capped = Array(active.suffix(
            OverheadChatBuffer.maxUtterancesPerSpeaker
        ))
        let lines = capped.compactMap {
            OverheadChatBuffer.sanitizeLine($0.text)
        }
        guard let newest = capped.last,
              !lines.isEmpty else { return nil }
        let alpha = chatBubbleAlpha(
            ageMs: nowMs - newest.timestampMs,
            durationMs: durationMs
        )
        guard alpha > 0 else { return nil }
        return ActiveChatBubble(
            text: lines.joined(separator: "\n"),
            alpha: alpha,
            chatType: newest.chatType
        )
    }

    /// Fast O(N) check used to keep `MetalHudOverlayRenderer` paused when zero worn HUDs
    /// and zero eligible in-world labels exist in the current scene.
    static func hasEligibleLabels(
        prims: [WorldRenderPrim],
        settings: WorldBillboardLabelSettings,
        overheadChatUtterances: [UUID: [OverheadChatUtterance]] = [:],
        nowMs: Int64 = 0
    ) -> Bool {
        guard settings.isAnyLabelEnabled else { return false }
        // Session 1793: an active bubble keeps the
        // overlay awake even with name tags and
        // hover text off (Android includeChatBubbles
        // is an independent label term).
        if settings.showChatBubbles,
           !overheadChatUtterances.isEmpty {
            let durationMs = Int64(
                settings.clamped().chatBubbleFadeSeconds
            )
                * 1_000
            for prim in prims {
                if prim.isWaterPrim { continue }
                if !prim.isAvatar
                    && isHudAttachmentPoint(
                        prim.attachmentPoint
                    ) {
                    continue
                }
                if !prim.isAvatar
                    && !settings.showObjectChatBubbles {
                    continue
                }
                guard let fullId = prim.fullId,
                      buildActiveChatBubble(
                          utterances: overheadChatUtterances[fullId],
                          expectObject: !prim.isAvatar,
                          nowMs: nowMs,
                          durationMs: durationMs
                      ) != nil
                else { continue }
                return true
            }
        }
        for prim in prims {
            if prim.isWaterPrim { continue }
            if !prim.isAvatar && isHudAttachmentPoint(prim.attachmentPoint) { continue }
            if prim.isAvatar {
                if settings.nameTagMode == .all || (settings.nameTagMode == .othersOnly && !prim.isSelfAvatar) {
                    return true
                }
            } else if settings.showHoverText,
                      prim.hoverTextAlpha > 0.01,
                      let rawText = prim.hoverText,
                      !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !WaterPrim.isWaterMarker(rawText) {
                return true
            }
        }
        return false
    }

    /// Projects eligible in-world avatar name tags and non-HUD hover text prims into Metal NDC,
    /// applying distance culling, smooth fade-out near `maxDistanceMeters`, and back-to-front sorting.
    static func collectAndProject(
        prims: [WorldRenderPrim],
        pose: WorldEngineCameraPose,
        viewportSize: SIMD2<Float>,
        settings: WorldBillboardLabelSettings,
        overheadChatUtterances: [UUID: [OverheadChatUtterance]] = [:],
        nowMs: Int64 = 0,
        contentScale: Float = 2.0,
        baseFontPointSize: Float = 13.0
    ) -> [ProjectedBillboardLabel] {
        let clampedSettings = settings.clamped()
        guard clampedSettings.isAnyLabelEnabled,
              viewportSize.x > 0,
              viewportSize.y > 0 else {
            return []
        }

        let aspect = max(viewportSize.x / viewportSize.y, 0.1)
        let viewMat = WorldCameraMath.viewMatrix(pose: pose)
        let projMat = WorldCameraMath.perspectiveMatrix(
            fovDegrees: pose.fovDegrees,
            aspect: aspect
        )
        let viewProj = projMat * viewMat
        let maxDist = clampedSettings.maxDistanceMeters
        let fadeStart = maxDist * fadeStartFraction

        var results: [ProjectedBillboardLabel] = []
        results.reserveCapacity(min(prims.count, maxVisibleLabels))

        for prim in prims {
            if prim.isWaterPrim { continue }
            if !prim.isAvatar && isHudAttachmentPoint(prim.attachmentPoint) { continue }

            if prim.isAvatar {
                guard clampedSettings.nameTagMode != .off else { continue }
                if clampedSettings.nameTagMode == .othersOnly && prim.isSelfAvatar { continue }

                let headOffsetZ = max(abs(prim.scale.z) * 0.5, 0.85) + 0.32
                let anchor = prim.position + SIMD3<Float>(0, 0, headOffsetZ)
                let dist = simd_length(anchor - pose.eye)
                guard dist >= minCameraDistanceMeters, dist <= maxDist else { continue }

                guard let projected = projectAnchor(anchor, viewMat: viewMat, viewProj: viewProj) else {
                    continue
                }

                let fade = distanceFade(distance: dist, fadeStart: fadeStart, maxDistance: maxDist)
                guard fade > 0.01 else { continue }

                let primaryRaw = (prim.avatarDisplayName ?? prim.name)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let primaryText = primaryRaw.isEmpty ? "Resident #\(prim.localId)" : primaryRaw

                var secondaryParts: [String] = []
                if clampedSettings.showUsername,
                   let rawUsername = prim.avatarUsername?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawUsername.isEmpty,
                   rawUsername.caseInsensitiveCompare(primaryText) != .orderedSame {
                    secondaryParts.append(rawUsername)
                }
                if clampedSettings.showDistance {
                    secondaryParts.append("\(Int(dist.rounded())) m")
                }
                let secondaryText = secondaryParts.isEmpty ? nil : secondaryParts.joined(separator: " · ")

                let color = prim.isFriend ? clampedSettings.friendColor.rgb : defaultAvatarLabelColor
                let key = WorldBillboardTextureKey(
                    kind: .avatarNameTag,
                    primaryText: primaryText,
                    secondaryText: secondaryText,
                    color: color,
                    contentScale: contentScale,
                    baseFontPointSize: baseFontPointSize
                )
                let descriptor = WorldBillboardLabelDescriptor(
                    entityId: prim.localId,
                    kind: .avatarNameTag,
                    primaryText: primaryText,
                    secondaryText: secondaryText,
                    textColor: color,
                    alpha: fade,
                    hasBackdrop: true,
                    cacheKey: key
                )
                results.append(ProjectedBillboardLabel(
                    descriptor: descriptor,
                    ndcCenter: projected.ndcCenter,
                    ndcDepth: projected.ndcDepth,
                    distanceMeters: dist,
                    viewDepth: projected.viewDepth
                ))
            } else if clampedSettings.showHoverText,
                      prim.hoverTextAlpha > 0.01,
                      let rawText = prim.hoverText {
                let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, !WaterPrim.isWaterMarker(trimmed) else { continue }

                let topOffsetZ = max(abs(prim.scale.z) * 0.5, 0.15) + 0.22
                let anchor = prim.position + SIMD3<Float>(0, 0, topOffsetZ)
                let dist = simd_length(anchor - pose.eye)
                guard dist >= minCameraDistanceMeters, dist <= maxDist else { continue }

                guard let projected = projectAnchor(anchor, viewMat: viewMat, viewProj: viewProj) else {
                    continue
                }

                let fade = distanceFade(distance: dist, fadeStart: fadeStart, maxDistance: maxDist)
                let effectiveAlpha = min(max(prim.hoverTextAlpha, 0), 1) * fade
                guard effectiveAlpha > 0.01 else { continue }

                let color = SIMD3<Float>(
                    min(max(prim.hoverTextColor.x, 0), 1),
                    min(max(prim.hoverTextColor.y, 0), 1),
                    min(max(prim.hoverTextColor.z, 0), 1)
                )
                let key = WorldBillboardTextureKey(
                    kind: .hoverText,
                    primaryText: trimmed,
                    secondaryText: nil,
                    color: color,
                    contentScale: contentScale,
                    baseFontPointSize: baseFontPointSize
                )
                let descriptor = WorldBillboardLabelDescriptor(
                    entityId: prim.localId,
                    kind: .hoverText,
                    primaryText: trimmed,
                    secondaryText: nil,
                    textColor: color,
                    alpha: effectiveAlpha,
                    hasBackdrop: false,
                    cacheKey: key
                )
                results.append(ProjectedBillboardLabel(
                    descriptor: descriptor,
                    ndcCenter: projected.ndcCenter,
                    ndcDepth: projected.ndcDepth,
                    distanceMeters: dist,
                    viewDepth: projected.viewDepth
                ))
            }
        }

        // Session 1793: overhead chat bubbles
        // (Android ProjectedWorldLabels avatar +
        // object bubble passes). Effective settings
        // already fold the saved pref, Privacy
        // Shield, and RLVa @recvchat into
        // showChatBubbles; object bubbles also need
        // showObjectChatBubbles and never ride the
        // self prim. Alpha is the Android fade
        // curve times the saved bubble opacity; no
        // distance fade (range culling only).
        if clampedSettings.showChatBubbles,
           !overheadChatUtterances.isEmpty {
            let durationMs = Int64(
                clampedSettings.chatBubbleFadeSeconds
            )
                * 1_000
            for prim in prims {
                if prim.isWaterPrim { continue }
                if !prim.isAvatar
                    && isHudAttachmentPoint(
                        prim.attachmentPoint
                    ) {
                    continue
                }
                if !prim.isAvatar {
                    guard clampedSettings
                        .showObjectChatBubbles,
                        !prim.isSelfAvatar
                    else { continue }
                }
                guard let fullId = prim.fullId,
                      let bubble = buildActiveChatBubble(
                          utterances: overheadChatUtterances[fullId],
                          expectObject: !prim.isAvatar,
                          nowMs: nowMs,
                          durationMs: durationMs
                      )
                else { continue }
                let anchorZ: Float
                if prim.isAvatar {
                    anchorZ = prim.position.z
                        + max(abs(prim.scale.z) * 0.5, 0.85)
                        + 0.32 + chatBubbleHeadExtraZ
                } else {
                    anchorZ = prim.position.z
                        + min(max(
                            abs(prim.scale.z) * 0.5, 0.1
                        ), 4.0)
                        + chatBubbleObjectExtraZ
                }
                let anchor = SIMD3<Float>(
                    prim.position.x, prim.position.y,
                    anchorZ
                )
                let dist = simd_length(anchor - pose.eye)
                let maxChatDist =
                    maxChatBubbleDistanceMeters(
                        chatType: bubble.chatType,
                        maxDistanceMeters: maxDist
                    )
                guard dist >= minCameraDistanceMeters,
                      dist <= maxChatDist,
                      let projected = projectAnchor(
                          anchor, viewMat: viewMat,
                          viewProj: viewProj
                      )
                else { continue }
                let alpha = bubble.alpha
                    * clampedSettings.chatBubbleOpacity
                guard alpha > 0.01 else { continue }
                let key = WorldBillboardTextureKey(
                    kind: .chatBubble,
                    primaryText: bubble.text,
                    secondaryText: nil,
                    color: defaultAvatarLabelColor,
                    contentScale: contentScale,
                    baseFontPointSize: baseFontPointSize
                )
                let descriptor =
                    WorldBillboardLabelDescriptor(
                        entityId: prim.localId,
                        kind: .chatBubble,
                        primaryText: bubble.text,
                        secondaryText: nil,
                        textColor: defaultAvatarLabelColor,
                        alpha: alpha,
                        hasBackdrop: true,
                        cacheKey: key
                    )
                results.append(ProjectedBillboardLabel(
                    descriptor: descriptor,
                    ndcCenter: projected.ndcCenter,
                    ndcDepth: projected.ndcDepth,
                    distanceMeters: dist,
                    viewDepth: projected.viewDepth
                ))
            }
        }

        // Keep nearest labels if scene exceeds maxVisibleLabels, then sort back-to-front for alpha compositing.
        if results.count > maxVisibleLabels {
            results.sort { lhs, rhs in
                if lhs.viewDepth != rhs.viewDepth {
                    return lhs.viewDepth < rhs.viewDepth
                }
                return lhs.descriptor.entityId < rhs.descriptor.entityId
            }
            results.removeLast(results.count - maxVisibleLabels)
        }

        results.sort { lhs, rhs in
            if lhs.viewDepth != rhs.viewDepth {
                return lhs.viewDepth > rhs.viewDepth
            }
            return lhs.descriptor.entityId < rhs.descriptor.entityId
        }
        return results
    }

    private static func distanceFade(
        distance: Float,
        fadeStart: Float,
        maxDistance: Float
    ) -> Float {
        if distance <= fadeStart {
            return 1.0
        }
        let span = max(maxDistance - fadeStart, 0.001)
        return min(max(1.0 - (distance - fadeStart) / span, 0.0), 1.0)
    }

    private static func projectAnchor(
        _ worldPoint: SIMD3<Float>,
        viewMat: simd_float4x4,
        viewProj: simd_float4x4
    ) -> (ndcCenter: SIMD2<Float>, ndcDepth: Float, viewDepth: Float)? {
        let p4 = SIMD4<Float>(worldPoint.x, worldPoint.y, worldPoint.z, 1.0)
        let viewPos = viewMat * p4
        let viewDepth = -viewPos.z
        guard viewDepth > 0.05 else { return nil }

        let clip = viewProj * p4
        guard clip.w > 0.001 else { return nil }

        let invW = 1.0 / clip.w
        let ndcX = clip.x * invW
        let ndcY = clip.y * invW
        let ndcZ = clip.z * invW
        guard ndcZ >= 0.0, ndcZ <= 1.0,
              abs(ndcX) <= frustumMarginNdc,
              abs(ndcY) <= frustumMarginNdc else {
            return nil
        }
        return (SIMD2<Float>(ndcX, ndcY), ndcZ, viewDepth)
    }
}

/// Allocated rectangular region inside the bounded billboard texture atlas.
struct BillboardAtlasRegion: Equatable {
    var pixelX: Int
    var pixelY: Int
    var pixelWidth: Int
    var pixelHeight: Int
    var pointWidth: Float
    var pointHeight: Float
    var uvRect: SIMD4<Float>
}

/// Pure-Swift bounded shelf-packed LRU atlas allocator.
/// Guarantees fixed GPU texture dimensions and evicts stale entries cleanly when the entry
/// budget or shelf space is exhausted.
struct BillboardAtlasPacker<Key: Hashable> {
    struct AllocationResult: Equatable {
        var region: BillboardAtlasRegion
        var didResetAtlas: Bool
    }

    private struct Entry {
        var region: BillboardAtlasRegion
        var lastUsedTick: UInt64
    }

    private struct Shelf {
        var y: Int
        var height: Int
        var nextX: Int
    }

    let atlasWidth: Int
    let atlasHeight: Int
    let maxEntries: Int
    let padding: Int

    private var entries: [Key: Entry] = [:]
    private var shelves: [Shelf] = []
    private var nextShelfY: Int = 0
    private var tick: UInt64 = 0

    init(
        atlasWidth: Int = 2048,
        atlasHeight: Int = 2048,
        maxEntries: Int = 192,
        padding: Int = 2
    ) {
        self.atlasWidth = max(atlasWidth, 64)
        self.atlasHeight = max(atlasHeight, 64)
        self.maxEntries = max(maxEntries, 1)
        self.padding = max(padding, 0)
    }

    var entryCount: Int { entries.count }

    mutating func lookup(_ key: Key) -> BillboardAtlasRegion? {
        guard var entry = entries[key] else { return nil }
        tick &+= 1
        entry.lastUsedTick = tick
        entries[key] = entry
        return entry.region
    }

    mutating func allocate(
        for key: Key,
        pixelWidth: Int,
        pixelHeight: Int,
        pointWidth: Float,
        pointHeight: Float
    ) -> AllocationResult? {
        if let existing = lookup(key) {
            return AllocationResult(region: existing, didResetAtlas: false)
        }
        let clampedW = min(max(pixelWidth, 1), atlasWidth)
        let clampedH = min(max(pixelHeight, 1), atlasHeight)
        var didReset = false

        if entries.count >= maxEntries {
            reset()
            didReset = true
        }

        if let slot = placeInShelf(width: clampedW, height: clampedH) {
            let region = makeRegion(
                x: slot.x,
                y: slot.y,
                pixelWidth: clampedW,
                pixelHeight: clampedH,
                pointWidth: pointWidth,
                pointHeight: pointHeight
            )
            tick &+= 1
            entries[key] = Entry(region: region, lastUsedTick: tick)
            return AllocationResult(region: region, didResetAtlas: didReset)
        }

        // Atlas shelves are full — reset and pack into fresh top shelf so GPU memory stays strictly bounded.
        reset()
        didReset = true
        guard let slot = placeInShelf(width: clampedW, height: clampedH) else {
            return nil
        }
        let region = makeRegion(
            x: slot.x,
            y: slot.y,
            pixelWidth: clampedW,
            pixelHeight: clampedH,
            pointWidth: pointWidth,
            pointHeight: pointHeight
        )
        tick &+= 1
        entries[key] = Entry(region: region, lastUsedTick: tick)
        return AllocationResult(region: region, didResetAtlas: didReset)
    }

    /// Evicts the least-recently-used entries when only cache metadata trimming is needed.
    @discardableResult
    mutating func evictLeastRecentlyUsed(keepingAtMost limit: Int) -> [Key] {
        let clampedLimit = max(limit, 0)
        guard entries.count > clampedLimit else { return [] }
        let sorted = entries.sorted { lhs, rhs in
            lhs.value.lastUsedTick < rhs.value.lastUsedTick
        }
        let dropCount = entries.count - clampedLimit
        var removed: [Key] = []
        removed.reserveCapacity(dropCount)
        for pair in sorted.prefix(dropCount) {
            entries.removeValue(forKey: pair.key)
            removed.append(pair.key)
        }
        return removed
    }

    mutating func reset() {
        entries.removeAll(keepingCapacity: true)
        shelves.removeAll(keepingCapacity: true)
        nextShelfY = 0
    }

    private mutating func placeInShelf(width: Int, height: Int) -> (x: Int, y: Int)? {
        let paddedW = width + padding
        let paddedH = height + padding

        for index in shelves.indices {
            if shelves[index].height >= height,
               shelves[index].height <= height + 24,
               shelves[index].nextX + width <= atlasWidth {
                let x = shelves[index].nextX
                let y = shelves[index].y
                shelves[index].nextX += paddedW
                return (x, y)
            }
        }

        guard nextShelfY + height <= atlasHeight, width <= atlasWidth else {
            return nil
        }
        let y = nextShelfY
        shelves.append(Shelf(y: y, height: height, nextX: paddedW))
        nextShelfY += paddedH
        return (0, y)
    }

    private func makeRegion(
        x: Int,
        y: Int,
        pixelWidth: Int,
        pixelHeight: Int,
        pointWidth: Float,
        pointHeight: Float
    ) -> BillboardAtlasRegion {
        let invW = 1.0 / Float(atlasWidth)
        let invH = 1.0 / Float(atlasHeight)
        let uMin = Float(x) * invW
        let vMin = Float(y) * invH
        let uMax = Float(x + pixelWidth) * invW
        let vMax = Float(y + pixelHeight) * invH
        return BillboardAtlasRegion(
            pixelX: x,
            pixelY: y,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            pointWidth: pointWidth,
            pointHeight: pointHeight,
            uvRect: SIMD4<Float>(uMin, vMin, uMax, vMax)
        )
    }
}

// Mirror cycle 878 (iOS): head-region self attachment label filter.
// Android f15871cd: in mouselook HIDE_HEAD_ONLY mode only
// head-region self attachment hover labels / script-error
// badges hide; chest/hand self labels stay, other avatars'
// labels always stay, HIDE_ALL still hides every self label.
// iOS had no hideSelfAttachments/MouselookSelfVisibility at
// ab8c84b7 (code search 0). iOS parameters: single window,
// touch mouselook; caller passes isMouselook from the touch
// camera mode, applies result in the projected-label pass
// inside safe areas; no mac window/menu semantics.
enum SelfAttachmentLabelVisibilityPolicy {
    // AttachmentPoint.HEAD_REGION_IDS (Android): Skull 2,
    // Mouth 11, Chin 12, Left Ear 13, Right Ear 14,
    // Left Eyeball 15, Right Eyeball 16, Nose 17, Jaw 47,
    // Alt Left Ear 48, Alt Right Ear 49, Alt Left Eye 50,
    // Alt Right Eye 51, Tongue 52.
    static let headRegionIDs: Set<Int> = [
        2, 11, 12, 13, 14, 15, 16, 17, 47, 48, 49, 50, 51, 52,
    ]

    static func isHeadRegion(_ attachmentPoint: Int) -> Bool {
        headRegionIDs.contains(attachmentPoint)
    }

    // Mirrors Android shouldHideSelfAttachmentLabel exactly:
    // non-self never hides; head-only takes precedence over
    // hide-all when both are set.
    static func shouldHideSelfAttachmentLabel(
        isSelfOwner: Bool,
        attachmentPoint: Int,
        hideSelfAttachments: Bool,
        hideSelfHeadOnly: Bool
    ) -> Bool {
        guard isSelfOwner else { return false }
        if hideSelfHeadOnly {
            return isHeadRegion(attachmentPoint)
        }
        return hideSelfAttachments
    }
}

// Mirror cycle 938 (iOS): overhead chat-bubble
// utterance buffer, the consumer seam owed since
// c937 settings + s1792 @recvchat feed. Android
// truth: core OverheadChatBuffer.kt @871a483d
// (Firestorm LLVOAvatar::addChat bounded queue).
// iOS parameters: single-window touch shell; the
// projector/host feed utterances in and read the
// snapshot beside name tags inside safe areas.
// NSLock replaces the Android synchronized block;
// no mac window/menu semantics. Defects flagged,
// not copied: Android prunes only from the deque
// head (an expired line behind a fresh one
// survives) -- iOS prunes every expired line;
// Android sanitize doc claims whitespace
// collapsing it does not do (tabs/runs survive)
// -- behaviour kept verbatim, doc corrected here;
// the 128 cap counts Swift Characters, not
// Android UTF-16 code units.
struct OverheadChatUtterance: Equatable, Hashable {
    let id: Int64
    let speakerId: UUID
    let speakerName: String
    let ownerId: UUID?
    let isObject: Bool
    let text: String
    let chatType: Int
    let timestampMs: Int64
}

final class OverheadChatBuffer: @unchecked Sendable {
    static let defaultMaxSpeakers = 64
    static let maxUtterancesPerSpeaker = 2
    static let maxLineChars = 128
    static let defaultFadeDurationMs: Int64 = 12_000
    // Android ChatType (ImDialog.kt): typing/debug
    // lines never become bubbles.
    static let excludedChatTypes: Set<Int> = [4, 5, 6]

    private let maxSpeakers: Int
    private let maxPerSpeaker: Int
    private let lock = NSLock()
    private var order: [UUID] = []
    private var speakers: [UUID: [OverheadChatUtterance]] = [:]

    init(
        maxSpeakers: Int = OverheadChatBuffer.defaultMaxSpeakers,
        maxUtterancesPerSpeaker: Int =
            OverheadChatBuffer.maxUtterancesPerSpeaker
    ) {
        precondition(maxSpeakers > 0, "maxSpeakers must be positive")
        precondition(
            maxUtterancesPerSpeaker > 0,
            "maxUtterancesPerSpeaker must be positive"
        )
        self.maxSpeakers = maxSpeakers
        self.maxPerSpeaker = maxUtterancesPerSpeaker
    }

    func record(_ utterance: OverheadChatUtterance) {
        if Self.excludedChatTypes.contains(utterance.chatType) {
            return
        }
        guard let clean = Self.sanitizeLine(utterance.text) else {
            return
        }
        let normalized = clean == utterance.text ? utterance
            : OverheadChatUtterance(
                id: utterance.id,
                speakerId: utterance.speakerId,
                speakerName: utterance.speakerName,
                ownerId: utterance.ownerId,
                isObject: utterance.isObject,
                text: clean,
                chatType: utterance.chatType,
                timestampMs: utterance.timestampMs
            )
        lock.lock()
        defer { lock.unlock() }
        var deque = speakers[normalized.speakerId] ?? []
        while deque.count >= maxPerSpeaker {
            deque.removeFirst()
        }
        deque.append(normalized)
        speakers[normalized.speakerId] = deque
        // Access-order LRU, as Android LinkedHashMap:
        // recording touches the speaker; reads do not.
        order.removeAll { $0 == normalized.speakerId }
        order.append(normalized.speakerId)
        while order.count > maxSpeakers {
            let eldest = order.removeFirst()
            speakers.removeValue(forKey: eldest)
        }
    }

    func snapshotActive(
        nowMs: Int64,
        maxAgeMs: Int64 = OverheadChatBuffer.defaultFadeDurationMs,
        includeObjects: Bool = false
    ) -> [UUID: [OverheadChatUtterance]] {
        if maxAgeMs <= 0 { return [:] }
        lock.lock()
        defer { lock.unlock() }
        var result: [UUID: [OverheadChatUtterance]] = [:]
        for speakerId in order {
            guard var deque = speakers[speakerId] else { continue }
            deque.removeAll {
                Self.isExpired(
                    timestampMs: $0.timestampMs,
                    nowMs: nowMs,
                    maxAgeMs: maxAgeMs
                )
            }
            if deque.isEmpty {
                speakers.removeValue(forKey: speakerId)
                continue
            }
            speakers[speakerId] = deque
            let visible = includeObjects ? deque
                : deque.filter { !$0.isObject }
            if !visible.isEmpty {
                result[speakerId] = visible
            }
        }
        order.removeAll { speakers[$0] == nil }
        return result
    }

    // c937/s1792 consumer seam: effective settings
    // already fold saved pref, Privacy Shield, and
    // @recvchat into showChatBubbles; object lines
    // ride showObjectChatBubbles; fade seconds are
    // the snapshot age cap. Gate off retains the
    // buffer, so re-enabling inside the fade window
    // still shows the line (Android coordinator
    // gates at projection, not at record).
    func snapshotActive(
        settings: WorldBillboardLabelSettings,
        nowMs: Int64
    ) -> [UUID: [OverheadChatUtterance]] {
        guard settings.showChatBubbles else { return [:] }
        return snapshotActive(
            nowMs: nowMs,
            maxAgeMs: Int64(settings.chatBubbleFadeSeconds) * 1_000,
            includeObjects: settings.showObjectChatBubbles
        )
    }

    func purgeMuted(
        _ isMuted: (UUID, String, UUID?) -> Bool
    ) {
        lock.lock()
        defer { lock.unlock() }
        for speakerId in order {
            guard var deque = speakers[speakerId] else { continue }
            deque.removeAll {
                isMuted($0.speakerId, $0.speakerName, $0.ownerId)
            }
            if deque.isEmpty {
                speakers.removeValue(forKey: speakerId)
            } else {
                speakers[speakerId] = deque
            }
        }
        order.removeAll { speakers[$0] == nil }
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        speakers.removeAll()
        order.removeAll()
    }

    static func isExpired(
        timestampMs: Int64,
        nowMs: Int64,
        maxAgeMs: Int64
    ) -> Bool {
        maxAgeMs <= 0 || (nowMs - timestampMs) >= maxAgeMs
    }

    static func sanitizeLine(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let collapsed = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.isEmpty { return nil }
        if collapsed.count > maxLineChars {
            let head = String(collapsed.prefix(maxLineChars - 1))
                .trimmingCharacters(in: .whitespaces)
            return head + "\u{2026}"
        }
        return collapsed
    }
}
