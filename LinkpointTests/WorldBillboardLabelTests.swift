// WorldBillboardLabelTests.swift — Pure-Swift unit tests for 3D avatar name tags,
// in-world `llSetText` hover text projection, distance culling/fade, back-to-front
// sorting, settings clamping/persistence, and bounded LRU shelf atlas packing.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class WorldBillboardLabelTests: XCTestCase {
    private func makeForwardPose() -> WorldEngineCameraPose {
        WorldEngineCameraPose(
            eye: SIMD3<Float>(0, 0, 2),
            center: SIMD3<Float>(10, 0, 2),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
    }

    func testSettingsClampMaxDistance() {
        var low = WorldBillboardLabelSettings.defaultSettings
        low.maxDistanceMeters = 1.0
        XCTAssertEqual(low.clamped().maxDistanceMeters, WorldBillboardLabelSettings.minMaxDistanceMeters)

        var high = WorldBillboardLabelSettings.defaultSettings
        high.maxDistanceMeters = 999.0
        XCTAssertEqual(high.clamped().maxDistanceMeters, WorldBillboardLabelSettings.maxMaxDistanceMeters)
    }

    func testAvatarNameTagProjectionWithFriendColorUsernameAndDistance() {
        let friendAvatar = WorldRenderPrim(
            localId: 101,
            name: "Fallback",
            position: SIMD3<Float>(12, 0, 1.5),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            avatarDisplayName: "Nova",
            avatarUsername: "nova.resident",
            isFriend: true,
            isSelfAvatar: false
        )
        let selfAvatar = WorldRenderPrim(
            localId: 102,
            name: "Self",
            position: SIMD3<Float>(4, 0, 1.5),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            avatarDisplayName: "Me",
            avatarUsername: "me.resident",
            isFriend: false,
            isSelfAvatar: true
        )

        var settings = WorldBillboardLabelSettings.defaultSettings
        settings.nameTagMode = .othersOnly
        settings.showUsername = true
        settings.showDistance = true
        settings.friendColor = .cyan

        let projected = WorldBillboardLabelProjector.collectAndProject(
            prims: [friendAvatar, selfAvatar],
            pose: makeForwardPose(),
            viewportSize: SIMD2<Float>(1200, 800),
            settings: settings
        )

        XCTAssertEqual(projected.count, 1)
        let label = projected[0]
        XCTAssertEqual(label.descriptor.entityId, 101)
        XCTAssertEqual(label.descriptor.kind, .avatarNameTag)
        XCTAssertEqual(label.descriptor.primaryText, "Nova")
        XCTAssertEqual(label.descriptor.secondaryText, "nova.resident · 12 m")
        XCTAssertEqual(label.descriptor.textColor, FriendNameTagColor.cyan.rgb)
        XCTAssertTrue(label.descriptor.hasBackdrop)
    }

    func testHoverTextRespectsColorAlphaAndExcludesWaterMarkersAndHuds() {
        let hoverPrim = WorldRenderPrim(
            localId: 201,
            name: "Tip Jar",
            hoverText: "Line 1\nLine 2",
            hoverTextColor: SIMD3<Float>(0.2, 0.9, 0.4),
            hoverTextAlpha: 0.75,
            position: SIMD3<Float>(10, 0, 1.8),
            scale: SIMD3<Float>(0.5, 0.5, 0.5)
        )
        let waterMarkerPrim = WorldRenderPrim(
            localId: 202,
            name: "Water",
            hoverText: "linkpoint:water:v1",
            hoverTextAlpha: 1.0,
            position: SIMD3<Float>(10, 1, 1.8),
            isWaterPrim: true
        )
        let hudPrim = WorldRenderPrim(
            localId: 203,
            name: "HUD Button",
            hoverText: "HUD Hover",
            hoverTextAlpha: 1.0,
            position: SIMD3<Float>(10, -1, 1.8),
            attachmentPoint: 31
        )

        let projected = WorldBillboardLabelProjector.collectAndProject(
            prims: [hoverPrim, waterMarkerPrim, hudPrim],
            pose: makeForwardPose(),
            viewportSize: SIMD2<Float>(1200, 800),
            settings: .defaultSettings
        )

        XCTAssertEqual(projected.count, 1)
        let label = projected[0]
        XCTAssertEqual(label.descriptor.entityId, 201)
        XCTAssertEqual(label.descriptor.kind, .hoverText)
        XCTAssertEqual(label.descriptor.primaryText, "Line 1\nLine 2")
        XCTAssertEqual(label.descriptor.textColor, SIMD3<Float>(0.2, 0.9, 0.4))
        XCTAssertEqual(label.descriptor.alpha, 0.75, accuracy: 0.02)
    }

    func testBackToFrontSortingAndDistanceCulling() {
        let nearPrim = WorldRenderPrim(
            localId: 301,
            name: "Near",
            hoverText: "Near",
            position: SIMD3<Float>(6, 0, 1.8)
        )
        let farPrim = WorldRenderPrim(
            localId: 302,
            name: "Far",
            hoverText: "Far",
            position: SIMD3<Float>(28, 0, 1.8)
        )
        let culledPrim = WorldRenderPrim(
            localId: 303,
            name: "TooFar",
            hoverText: "TooFar",
            position: SIMD3<Float>(80, 0, 1.8)
        )

        var settings = WorldBillboardLabelSettings.defaultSettings
        settings.maxDistanceMeters = 32.0

        let projected = WorldBillboardLabelProjector.collectAndProject(
            prims: [nearPrim, farPrim, culledPrim],
            pose: makeForwardPose(),
            viewportSize: SIMD2<Float>(1200, 800),
            settings: settings
        )

        XCTAssertEqual(projected.map(\.descriptor.entityId), [302, 301])
        XCTAssertLessThan(projected[0].descriptor.alpha, 1.0)
        XCTAssertEqual(projected[1].descriptor.alpha, 1.0, accuracy: 0.01)
    }

    func testIdleGatingReturnsFalseWhenDisabledOrEmpty() {
        let plainPrim = WorldRenderPrim(
            localId: 401,
            name: "Plain Box",
            position: SIMD3<Float>(10, 0, 1.8)
        )
        XCTAssertFalse(
            WorldBillboardLabelProjector.hasEligibleLabels(
                prims: [plainPrim],
                settings: .defaultSettings
            )
        )

        let avatar = WorldRenderPrim(
            localId: 402,
            name: "Visitor",
            position: SIMD3<Float>(10, 0, 1.8),
            isAvatar: true
        )
        var disabled = WorldBillboardLabelSettings.defaultSettings
        disabled.nameTagMode = .off
        disabled.showHoverText = false
        XCTAssertFalse(
            WorldBillboardLabelProjector.hasEligibleLabels(
                prims: [avatar],
                settings: disabled
            )
        )
        XCTAssertTrue(
            WorldBillboardLabelProjector.hasEligibleLabels(
                prims: [avatar],
                settings: .defaultSettings
            )
        )
    }

    func testAtlasPackerBoundsEntriesAndEvictsLru() {
        var packer = BillboardAtlasPacker<String>(
            atlasWidth: 256,
            atlasHeight: 256,
            maxEntries: 3,
            padding: 2
        )

        let first = packer.allocate(for: "a", pixelWidth: 80, pixelHeight: 32, pointWidth: 40, pointHeight: 16)
        let second = packer.allocate(for: "b", pixelWidth: 80, pixelHeight: 32, pointWidth: 40, pointHeight: 16)
        let third = packer.allocate(for: "c", pixelWidth: 80, pixelHeight: 32, pointWidth: 40, pointHeight: 16)
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertNotNil(third)
        XCTAssertEqual(packer.entryCount, 3)

        // Touch "a" so "b" becomes least recently used.
        XCTAssertNotNil(packer.lookup("a"))
        let evicted = packer.evictLeastRecentlyUsed(keepingAtMost: 2)
        XCTAssertEqual(evicted, ["b"])
        XCTAssertEqual(packer.entryCount, 2)

        // Allocating beyond maxEntries resets the atlas rather than growing unbounded.
        _ = packer.allocate(for: "d", pixelWidth: 80, pixelHeight: 32, pointWidth: 40, pointHeight: 16)
        let overflow = packer.allocate(for: "e", pixelWidth: 80, pixelHeight: 32, pointWidth: 40, pointHeight: 16)
        XCTAssertEqual(overflow?.didResetAtlas, true)
        XCTAssertEqual(packer.entryCount, 1)
    }

    func testSettingsPersistenceRoundTrip() {
        let suiteName = "WorldBillboardLabelTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Expected isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var expected = WorldBillboardLabelSettings.defaultSettings
        expected.nameTagMode = .all
        expected.showUsername = false
        expected.showDistance = true
        expected.friendColor = .lavender
        expected.showHoverText = false
        expected.maxDistanceMeters = 120.0

        if let encoded = try? JSONEncoder().encode(expected) {
            defaults.set(encoded, forKey: RenderingSettingsStore.nameTagSettingsDefaultsKey)
        }
        let loaded = RenderingSettingsStore.loadNameTagSettings(defaults: defaults)
        XCTAssertEqual(loaded, expected)
    }
}

final class SelfAttachmentLabelVisibilityPolicyTests: XCTestCase {
    private typealias Policy = SelfAttachmentLabelVisibilityPolicy

    func testHeadRegionIDs() {
        for id in [2, 11, 12, 13, 14, 15, 16, 17, 47, 48, 49, 50, 51, 52] {
            XCTAssertTrue(Policy.isHeadRegion(id), "\(id)")
        }
        for id in [0, 1, 6, 10, 18, 46, 53] {
            XCTAssertFalse(Policy.isHeadRegion(id), "\(id)")
        }
    }

    func testHeadOnlyHidesOnlyHeadSelfLabels() {
        XCTAssertTrue(Policy.shouldHideSelfAttachmentLabel(
            isSelfOwner: true, attachmentPoint: 2,
            hideSelfAttachments: false, hideSelfHeadOnly: true
        ))
        XCTAssertFalse(Policy.shouldHideSelfAttachmentLabel(
            isSelfOwner: true, attachmentPoint: 1,
            hideSelfAttachments: false, hideSelfHeadOnly: true
        ))
        XCTAssertFalse(Policy.shouldHideSelfAttachmentLabel(
            isSelfOwner: true, attachmentPoint: 6,
            hideSelfAttachments: false, hideSelfHeadOnly: true
        ))
    }

    func testOtherAvatarNeverHides() {
        XCTAssertFalse(Policy.shouldHideSelfAttachmentLabel(
            isSelfOwner: false, attachmentPoint: 11,
            hideSelfAttachments: true, hideSelfHeadOnly: true
        ))
    }

    func testHideAllAndShowAllPreserved() {
        XCTAssertTrue(Policy.shouldHideSelfAttachmentLabel(
            isSelfOwner: true, attachmentPoint: 1,
            hideSelfAttachments: true, hideSelfHeadOnly: false
        ))
        XCTAssertFalse(Policy.shouldHideSelfAttachmentLabel(
            isSelfOwner: true, attachmentPoint: 2,
            hideSelfAttachments: false, hideSelfHeadOnly: false
        ))
    }

    func testHeadOnlyTakesPrecedenceOverHideAll() {
        XCTAssertFalse(Policy.shouldHideSelfAttachmentLabel(
            isSelfOwner: true, attachmentPoint: 1,
            hideSelfAttachments: true, hideSelfHeadOnly: true
        ))
    }
}

/// Session 1789: RLVa @shownames billboard feed.
final class BillboardRlvaShownames1789Tests: XCTestCase {
    private var saved: WorldBillboardLabelSettings {
        var settings = WorldBillboardLabelSettings()
        settings.nameTagMode = .all
        settings.showHoverText = true
        return settings
    }

    func testRlvaHideNamesSuppressesNameTagsOnly() {
        let gated = saved.effective(
            privacyShieldActive: false,
            rlvaHideNames: true
        )
        XCTAssertEqual(gated.nameTagMode, .off)
        // Hover text has no RLVa term on Android.
        XCTAssertTrue(gated.showHoverText)
        XCTAssertEqual(saved.nameTagMode, .all)
    }

    func testShieldAndRlvaComposeAndRestore() {
        let both = saved.effective(
            privacyShieldActive: true,
            rlvaHideNames: true
        )
        XCTAssertEqual(both.nameTagMode, .off)
        XCTAssertFalse(both.showHoverText)
        // Lifting the shield never un-hides RLVa names.
        let rlvaOnly = saved.effective(
            privacyShieldActive: false,
            rlvaHideNames: true
        )
        XCTAssertEqual(rlvaOnly.nameTagMode, .off)
        // Both lifted: saved settings restore exactly.
        XCTAssertEqual(
            saved.effective(
                privacyShieldActive: false,
                rlvaHideNames: false
            ),
            saved
        )
    }

    func testDefaultRlvaTermKeepsShieldOnlyGate() {
        XCTAssertEqual(
            saved.effective(privacyShieldActive: false),
            saved
        )
        let shielded = saved.effective(
            privacyShieldActive: true
        )
        XCTAssertEqual(shielded.nameTagMode, .off)
        XCTAssertFalse(shielded.showHoverText)
    }
}

/// Mirror cycle 937: overhead chat-bubble settings
/// seam (Android Prefs defaults + PrivacyShield
/// effectiveShowChatBubbles). Consumer/utterance
/// feed still owed; these pin the gate contract.
final class BillboardChatBubble937Tests: XCTestCase {
    func testAndroidDefaults() {
        let saved = WorldBillboardLabelSettings()
        XCTAssertTrue(saved.showChatBubbles)
        XCTAssertFalse(saved.showObjectChatBubbles)
        XCTAssertEqual(saved.chatBubbleOpacity, 0.80)
        XCTAssertEqual(saved.chatBubbleFadeSeconds, 12)
        XCTAssertTrue(saved.isAnyLabelEnabled)
    }

    func testRecvchatGateSuppressesBubblesOnly() {
        var saved = WorldBillboardLabelSettings()
        saved.nameTagMode = .all
        let gated = saved.effective(
            privacyShieldActive: false,
            rlvaCanReceiveChat: false
        )
        XCTAssertFalse(gated.showChatBubbles)
        // @recvchat has no name/hover term.
        XCTAssertEqual(gated.nameTagMode, .all)
        XCTAssertTrue(gated.showHoverText)
        XCTAssertTrue(saved.showChatBubbles)
    }

    func testShownamesGateLeavesBubblesAlone() {
        let gated = WorldBillboardLabelSettings()
            .effective(
                privacyShieldActive: false,
                rlvaHideNames: true
            )
        XCTAssertEqual(gated.nameTagMode, .off)
        // @shownames has no bubble term on Android.
        XCTAssertTrue(gated.showChatBubbles)
    }

    func testShieldSuppressesAllAndRestores() {
        let saved = WorldBillboardLabelSettings()
        let gated = saved.effective(
            privacyShieldActive: true,
            rlvaHideNames: true,
            rlvaCanReceiveChat: false
        )
        XCTAssertEqual(gated.nameTagMode, .off)
        XCTAssertFalse(gated.showHoverText)
        XCTAssertFalse(gated.showChatBubbles)
        XCTAssertEqual(
            saved.effective(privacyShieldActive: false),
            saved
        )
    }

    func testClampOpacityAndFade() {
        var saved = WorldBillboardLabelSettings()
        saved.chatBubbleOpacity = 0.10
        saved.chatBubbleFadeSeconds = 7
        let clamped = saved.clamped()
        XCTAssertEqual(clamped.chatBubbleOpacity, 0.40)
        XCTAssertEqual(clamped.chatBubbleFadeSeconds, 12)
        saved.chatBubbleOpacity = 2.0
        saved.chatBubbleFadeSeconds = 20
        XCTAssertEqual(
            saved.clamped().chatBubbleOpacity, 1.00
        )
        XCTAssertEqual(
            saved.clamped().chatBubbleFadeSeconds, 20
        )
    }

    func testLegacyPersistedSettingsDecode() throws {
        // Pre-937 JSON: no chat-bubble keys. Saved
        // prefs must survive, bubble fields default.
        let legacy = """
        {"nameTagMode":"all","showUsername":false,\
        "showDistance":true,"friendColor":"cyan",\
        "showHoverText":false,"maxDistanceMeters":120}
        """
        let decoded = try JSONDecoder().decode(
            WorldBillboardLabelSettings.self,
            from: Data(legacy.utf8)
        )
        XCTAssertEqual(decoded.nameTagMode, .all)
        XCTAssertFalse(decoded.showUsername)
        XCTAssertFalse(decoded.showHoverText)
        XCTAssertTrue(decoded.showChatBubbles)
        XCTAssertEqual(decoded.chatBubbleFadeSeconds, 12)
    }

    // Mirror cycle 938: overhead chat-bubble buffer
    // (Android OverheadChatBufferTest @871a483d).
    private func utterance(
        _ id: Int64,
        _ speaker: UUID,
        _ text: String,
        chatType: Int = 1,
        at timestampMs: Int64,
        isObject: Bool = false,
        ownerId: UUID? = nil
    ) -> OverheadChatUtterance {
        OverheadChatUtterance(
            id: id,
            speakerId: speaker,
            speakerName: "Speaker",
            ownerId: ownerId,
            isObject: isObject,
            text: text,
            chatType: chatType,
            timestampMs: timestampMs
        )
    }

    func testOverheadBufferRingAndTruncation() {
        let buffer = OverheadChatBuffer()
        let avatar = UUID()
        buffer.record(utterance(1, avatar, "First", at: 1_000))
        buffer.record(
            utterance(2, avatar, "Second\nline", at: 2_000)
        )
        buffer.record(
            utterance(
                3, avatar,
                String(repeating: "a", count: 160),
                chatType: 2, at: 3_000
            )
        )
        let lines = buffer.snapshotActive(
            nowMs: 4_000, maxAgeMs: 12_000
        )[avatar] ?? []
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.first?.text, "Second line")
        XCTAssertEqual(
            lines.last?.text.count,
            OverheadChatBuffer.maxLineChars
        )
        XCTAssertTrue(lines.last?.text.hasSuffix("\u{2026}") ?? false)
    }

    func testOverheadBufferExpiryAndObjects() {
        let buffer = OverheadChatBuffer()
        let avatar = UUID()
        let object = UUID()
        buffer.record(utterance(1, avatar, "Old", at: 1_000))
        buffer.record(utterance(2, avatar, "Fresh", at: 8_000))
        buffer.record(
            utterance(
                3, object, "Welcome", at: 9_000,
                isObject: true, ownerId: UUID()
            )
        )
        let avatarOnly = buffer.snapshotActive(
            nowMs: 13_500, maxAgeMs: 12_000
        )
        XCTAssertEqual(Set(avatarOnly.keys), [avatar])
        XCTAssertEqual(
            avatarOnly[avatar]?.map(\.text), ["Fresh"]
        )
        let withObjects = buffer.snapshotActive(
            nowMs: 13_500, maxAgeMs: 12_000,
            includeObjects: true
        )
        XCTAssertEqual(Set(withObjects.keys), [avatar, object])
        XCTAssertTrue(
            buffer.snapshotActive(
                nowMs: 25_000, maxAgeMs: 12_000,
                includeObjects: true
            ).isEmpty
        )
    }

    func testOverheadBufferExclusionsPurgeAndSettings() {
        let buffer = OverheadChatBuffer()
        let avatar = UUID()
        let object = UUID()
        let mutedOwner = UUID()
        for (id, type) in [(Int64(1), 4), (2, 5), (3, 6)] {
            buffer.record(
                utterance(
                    id, avatar, "typing", chatType: type,
                    at: 1_000
                )
            )
        }
        XCTAssertTrue(
            buffer.snapshotActive(
                nowMs: 1_500, includeObjects: true
            ).isEmpty
        )
        buffer.record(utterance(4, avatar, "Hello", at: 2_000))
        buffer.record(
            utterance(
                5, object, "Sale", chatType: 2, at: 2_000,
                isObject: true, ownerId: mutedOwner
            )
        )
        var settings = WorldBillboardLabelSettings()
        // Object bubbles default off in settings seam.
        XCTAssertEqual(
            Set(buffer.snapshotActive(
                settings: settings, nowMs: 2_500
            ).keys),
            [avatar]
        )
        settings.showObjectChatBubbles = true
        XCTAssertEqual(
            Set(buffer.snapshotActive(
                settings: settings, nowMs: 2_500
            ).keys),
            [avatar, object]
        )
        settings.showChatBubbles = false
        XCTAssertTrue(
            buffer.snapshotActive(
                settings: settings, nowMs: 2_500
            ).isEmpty
        )
        buffer.purgeMuted { _, _, owner in owner == mutedOwner }
        XCTAssertEqual(
            Set(buffer.snapshotActive(
                nowMs: 2_500, includeObjects: true
            ).keys),
            [avatar]
        )
        buffer.clear()
        XCTAssertTrue(
            buffer.snapshotActive(
                nowMs: 2_500, includeObjects: true
            ).isEmpty
        )
        XCTAssertNil(
            OverheadChatBuffer.sanitizeLine("   \n\r\t  ")
        )
    }

    func testOverheadBufferSpeakerLruEviction() {
        let buffer = OverheadChatBuffer(maxSpeakers: 2)
        let a = UUID()
        let b = UUID()
        let c = UUID()
        buffer.record(utterance(1, a, "a", at: 1_000))
        buffer.record(utterance(2, b, "b", at: 1_000))
        // Touching a makes b the eldest.
        buffer.record(utterance(3, a, "a2", at: 1_100))
        buffer.record(utterance(4, c, "c", at: 1_200))
        XCTAssertEqual(
            Set(buffer.snapshotActive(nowMs: 1_300).keys),
            [a, c]
        )
    }

    func testChatBubbleAlphaCurve() {
        typealias Projector = WorldBillboardLabelProjector
        XCTAssertEqual(
            Projector.chatBubbleAlpha(
                ageMs: 0, durationMs: 12_000
            ), 1
        )
        XCTAssertEqual(
            Projector.chatBubbleAlpha(
                ageMs: 9_000, durationMs: 12_000
            ), 1
        )
        XCTAssertEqual(
            Projector.chatBubbleAlpha(
                ageMs: 11_000, durationMs: 12_000
            ),
            0.5, accuracy: 0.001
        )
        XCTAssertEqual(
            Projector.chatBubbleAlpha(
                ageMs: 12_000, durationMs: 12_000
            ), 0
        )
        XCTAssertEqual(
            Projector.chatBubbleAlpha(
                ageMs: 100, durationMs: 0
            ), 0
        )
        XCTAssertEqual(
            Projector.chatBubbleAlpha(
                ageMs: 4_500, durationMs: 5_000
            ),
            0.3, accuracy: 0.001
        )
    }

    func testChatBubbleDistanceRanges() {
        typealias Projector = WorldBillboardLabelProjector
        XCTAssertEqual(
            Projector.maxChatBubbleDistanceMeters(
                chatType: 0, maxDistanceMeters: 64
            ), 10
        )
        XCTAssertEqual(
            Projector.maxChatBubbleDistanceMeters(
                chatType: 1, maxDistanceMeters: 64
            ), 20
        )
        XCTAssertEqual(
            Projector.maxChatBubbleDistanceMeters(
                chatType: 2, maxDistanceMeters: 64
            ), 64
        )
        XCTAssertEqual(
            Projector.maxChatBubbleDistanceMeters(
                chatType: 2, maxDistanceMeters: 256
            ), 100
        )
    }

    func testChatBubbleProjectionAvatarAndGates() {
        let speakerId = UUID()
        let avatar = WorldRenderPrim(
            localId: 201,
            name: "Nova",
            position: SIMD3<Float>(12, 0, 1.5),
            scale: SIMD3<Float>(0.5, 0.5, 1.8),
            isAvatar: true,
            fullId: speakerId
        )
        let nowMs: Int64 = 100_000
        let utterances: [UUID: [OverheadChatUtterance]] = [
            speakerId: [
                OverheadChatUtterance(
                    id: 1, speakerId: speakerId,
                    speakerName: "Nova", ownerId: nil,
                    isObject: false, text: "hello there",
                    chatType: 1, timestampMs: nowMs - 1_000
                ),
            ],
        ]
        var settings = WorldBillboardLabelSettings
            .defaultSettings
        settings.nameTagMode = .off
        settings.showHoverText = false
        let labels = WorldBillboardLabelProjector
            .collectAndProject(
                prims: [avatar],
                pose: makeForwardPose(),
                viewportSize: SIMD2<Float>(800, 600),
                settings: settings,
                overheadChatUtterances: utterances,
                nowMs: nowMs
            )
        XCTAssertEqual(labels.count, 1)
        XCTAssertEqual(labels.first?.descriptor.kind,
                       .chatBubble)
        XCTAssertEqual(labels.first?.descriptor.primaryText,
                       "hello there")
        XCTAssertEqual(
            labels.first?.descriptor.alpha ?? 0,
            0.80, accuracy: 0.001
        )
        XCTAssertTrue(WorldBillboardLabelProjector
            .hasEligibleLabels(
                prims: [avatar], settings: settings,
                overheadChatUtterances: utterances,
                nowMs: nowMs
            ))
        settings.showChatBubbles = false
        XCTAssertTrue(WorldBillboardLabelProjector
            .collectAndProject(
                prims: [avatar],
                pose: makeForwardPose(),
                viewportSize: SIMD2<Float>(800, 600),
                settings: settings,
                overheadChatUtterances: utterances,
                nowMs: nowMs
            ).isEmpty)
        settings.showChatBubbles = true
        let whisper: [UUID: [OverheadChatUtterance]] = [
            speakerId: [
                OverheadChatUtterance(
                    id: 2, speakerId: speakerId,
                    speakerName: "Nova", ownerId: nil,
                    isObject: false, text: "psst",
                    chatType: 0, timestampMs: nowMs - 1_000
                ),
            ],
        ]
        XCTAssertTrue(WorldBillboardLabelProjector
            .collectAndProject(
                prims: [avatar],
                pose: makeForwardPose(),
                viewportSize: SIMD2<Float>(800, 600),
                settings: settings,
                overheadChatUtterances: whisper,
                nowMs: nowMs
            ).isEmpty)
    }

    func testChatBubbleObjectGate() {
        let objectId = UUID()
        let prim = WorldRenderPrim(
            localId: 202,
            name: "Greeter",
            position: SIMD3<Float>(8, 0, 1.0),
            scale: SIMD3<Float>(1, 1, 1),
            isAvatar: false,
            fullId: objectId
        )
        let nowMs: Int64 = 100_000
        let utterances: [UUID: [OverheadChatUtterance]] = [
            objectId: [
                OverheadChatUtterance(
                    id: 3, speakerId: objectId,
                    speakerName: "Greeter", ownerId: nil,
                    isObject: true, text: "welcome",
                    chatType: 1, timestampMs: nowMs - 500
                ),
            ],
        ]
        var settings = WorldBillboardLabelSettings
            .defaultSettings
        settings.nameTagMode = .off
        settings.showHoverText = false
        XCTAssertTrue(WorldBillboardLabelProjector
            .collectAndProject(
                prims: [prim],
                pose: makeForwardPose(),
                viewportSize: SIMD2<Float>(800, 600),
                settings: settings,
                overheadChatUtterances: utterances,
                nowMs: nowMs
            ).isEmpty)
        settings.showObjectChatBubbles = true
        let labels = WorldBillboardLabelProjector
            .collectAndProject(
                prims: [prim],
                pose: makeForwardPose(),
                viewportSize: SIMD2<Float>(800, 600),
                settings: settings,
                overheadChatUtterances: utterances,
                nowMs: nowMs
            )
        XCTAssertEqual(labels.count, 1)
        XCTAssertEqual(labels.first?.descriptor.kind,
                       .chatBubble)
    }
}
