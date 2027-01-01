import Foundation
import SwiftUI
import XCTest

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AccessibilityMotionTests: XCTestCase {
    // MARK: - AccessibilityMotion.shouldReduceMotion(inApp:system:)

    func testShouldReduceMotionAllCombinations() {
        XCTAssertFalse(AccessibilityMotion.shouldReduceMotion(inApp: false, system: false))
        XCTAssertTrue(AccessibilityMotion.shouldReduceMotion(inApp: true, system: false))
        XCTAssertTrue(AccessibilityMotion.shouldReduceMotion(inApp: false, system: true))
        XCTAssertTrue(AccessibilityMotion.shouldReduceMotion(inApp: true, system: true))
    }

    // MARK: - Imperative animation gating (SCR40 analogue)

    func testImperativeAnimationAllCombinations() {
        XCTAssertEqual(
            AccessibilityMotion.imperativeAnimation(inApp: false, system: false),
            .default
        )
        XCTAssertNil(AccessibilityMotion.imperativeAnimation(inApp: true, system: false))
        XCTAssertNil(AccessibilityMotion.imperativeAnimation(inApp: false, system: true))
        XCTAssertNil(AccessibilityMotion.imperativeAnimation(inApp: true, system: true))

        let custom = Animation.easeOut(duration: 0.25)
        XCTAssertEqual(
            AccessibilityMotion.imperativeAnimation(inApp: false, system: false, animation: custom),
            custom
        )
        XCTAssertNil(
            AccessibilityMotion.imperativeAnimation(inApp: true, system: false, animation: custom)
        )
        XCTAssertNil(
            AccessibilityMotion.imperativeAnimation(inApp: false, system: true, animation: custom)
        )
        XCTAssertNil(
            AccessibilityMotion.imperativeAnimation(inApp: true, system: true, animation: custom)
        )
        XCTAssertNil(
            AccessibilityMotion.imperativeAnimation(inApp: false, system: false, animation: nil)
        )
    }

    func testWithMotionSafeAnimationExecutesBodyAcrossAllCombinations() throws {
        let combinations: [(Bool, Bool)] = [
            (false, false),
            (true, false),
            (false, true),
            (true, true),
        ]

        for (inApp, system) in combinations {
            var count = 0
            let value = AccessibilityMotion.withMotionSafeAnimation(
                inApp: inApp,
                system: system
            ) {
                count += 1
                return 42
            }
            XCTAssertEqual(count, 1)
            XCTAssertEqual(value, 42)
        }

        enum SampleError: Error {
            case failed
        }

        XCTAssertThrowsError(
            try AccessibilityMotion.withMotionSafeAnimation(inApp: true, system: false) {
                throw SampleError.failed
            }
        )
    }

    // MARK: - Overlay & toast transitions (C39 analogue)

    func testOverlayTransitionStyleAllCombinations() {
        XCTAssertEqual(
            AccessibilityMotion.overlayTransitionStyle(inApp: false, system: false),
            .scaleFade(scale: 0.96)
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayTransitionStyle(inApp: true, system: false),
            .crossfade
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayTransitionStyle(inApp: false, system: true),
            .crossfade
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayTransitionStyle(inApp: true, system: true),
            .crossfade
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayTransitionStyle(inApp: false, system: false, scale: 0.92),
            .scaleFade(scale: 0.92)
        )

        // Ensure AnyTransition builders execute cleanly across all combinations.
        _ = AccessibilityMotion.overlayTransition(inApp: false, system: false)
        _ = AccessibilityMotion.overlayTransition(inApp: true, system: false)
        _ = AccessibilityMotion.overlayTransition(inApp: false, system: true)
        _ = AccessibilityMotion.overlayTransition(inApp: true, system: true)
    }

    func testToastTransitionStyleAllCombinations() {
        XCTAssertEqual(
            AccessibilityMotion.toastTransitionStyle(inApp: false, system: false),
            .edgeFade(edge: .top)
        )
        XCTAssertEqual(
            AccessibilityMotion.toastTransitionStyle(inApp: true, system: false),
            .crossfade
        )
        XCTAssertEqual(
            AccessibilityMotion.toastTransitionStyle(inApp: false, system: true),
            .crossfade
        )
        XCTAssertEqual(
            AccessibilityMotion.toastTransitionStyle(inApp: true, system: true),
            .crossfade
        )
        XCTAssertEqual(
            AccessibilityMotion.toastTransitionStyle(inApp: false, system: false, edge: .bottom),
            .edgeFade(edge: .bottom)
        )

        _ = AccessibilityMotion.toastTransition(inApp: false, system: false)
        _ = AccessibilityMotion.toastTransition(inApp: true, system: false)
        _ = AccessibilityMotion.toastTransition(inApp: false, system: true)
        _ = AccessibilityMotion.toastTransition(inApp: true, system: true)
    }

    // MARK: - Overlay animation timing

    func testOverlayAnimationDefaultTimingAllCombinations() {
        let reduced = Animation.easeInOut(duration: AccessibilityMotion.reducedCrossfadeDuration)
        let standard = Animation.easeInOut(duration: AccessibilityMotion.standardOverlayDuration)

        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(inApp: false, system: false),
            standard
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(inApp: true, system: false),
            reduced
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(inApp: false, system: true),
            reduced
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(inApp: true, system: true),
            reduced
        )
    }

    func testOverlayAnimationCustomSpringTimingAllCombinations() {
        let reduced = Animation.easeInOut(duration: AccessibilityMotion.reducedCrossfadeDuration)
        let spring = Animation.spring(response: 0.32, dampingFraction: 0.86)

        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(inApp: false, system: false, standard: spring),
            spring
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(inApp: true, system: false, standard: spring),
            reduced
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(inApp: false, system: true, standard: spring),
            reduced
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(inApp: true, system: true, standard: spring),
            reduced
        )
    }

    // MARK: - ChatTranscriptView fallback sender resolution

    func testChatTranscriptViewResolvedSenderNameFallback() {
        XCTAssertEqual(
            ChatTranscriptView<ImChatEntry>.resolvedSenderName("Alice Linden", fallback: "Partner"),
            "Alice Linden"
        )
        XCTAssertEqual(
            ChatTranscriptView<ImChatEntry>.resolvedSenderName("", fallback: "Partner"),
            "Partner"
        )
        XCTAssertEqual(
            ChatTranscriptView<ImChatEntry>.resolvedSenderName("", fallback: nil),
            ""
        )
        XCTAssertEqual(
            ChatTranscriptView<ImChatEntry>.resolvedSenderName("", fallback: ""),
            ""
        )
    }

    // MARK: - Static Reduce Motion adoption guardrails

    func testAnimatedChatAndOverlayViewsUseAccessibilityMotion() throws {
        let linkpointDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint", isDirectory: true)

        func readSource(_ fileName: String) throws -> String {
            try String(contentsOf: linkpointDir.appendingPathComponent(fileName), encoding: .utf8)
        }

        let chatScreen = try readSource("ChatScreenView.swift")
        XCTAssertFalse(chatScreen.contains("UIAccessibility.isReduceMotionEnabled"))
        XCTAssertFalse(chatScreen.contains("PlatformBridge.isReduceMotionEnabled"))
        XCTAssertTrue(chatScreen.contains("\\.linkpointReduceMotion"))
        XCTAssertTrue(chatScreen.contains("AccessibilityMotion.withMotionSafeAnimation("))

        let messages = try readSource("MessagesView.swift")
        XCTAssertFalse(messages.contains("UIAccessibility.isReduceMotionEnabled"))
        XCTAssertTrue(messages.contains("ChatTranscriptView("))
        XCTAssertTrue(messages.contains("fallbackSenderName: partnerName"))

        let teleport = try readSource("TeleportProgressView.swift")
        XCTAssertTrue(teleport.contains("\\.accessibilityReduceMotion"))
        XCTAssertTrue(teleport.contains("\\.linkpointReduceMotion"))
        XCTAssertTrue(teleport.contains("AccessibilityMotion.overlayTransition("))
        XCTAssertTrue(teleport.contains("AccessibilityMotion.overlayAnimation("))

        let notifications = try readSource("NotificationPresentationViews.swift")
        XCTAssertTrue(notifications.contains("AccessibilityMotion.toastTransition("))
        XCTAssertTrue(notifications.contains("AccessibilityMotion.overlayTransition("))
        XCTAssertTrue(notifications.contains("AccessibilityMotion.overlayAnimation("))
    }

    // MARK: - EnvironmentValues.linkpointReduceMotion

    func testEnvironmentKeyDefaultsFalseAndRoundTrips() {
        var env = EnvironmentValues()
        XCTAssertFalse(env.linkpointReduceMotion)

        env.linkpointReduceMotion = true
        XCTAssertTrue(env.linkpointReduceMotion)

        env.linkpointReduceMotion = false
        XCTAssertFalse(env.linkpointReduceMotion)
    }

    // MARK: - AccessibilitySettingsValue reduce_motion serialization & parsing

    func testSerializeAndParseRoundTripReduceMotionTrue() {
        let original = AccessibilitySettingsValue(
            textScale: .large,
            colourblind: .deutan,
            highContrast: false,
            reduceMotion: true,
            captionsMode: .unavailable
        )
        let serialized = original.serialize()
        XCTAssertTrue(serialized.contains("reduce_motion=true\n"))

        let parsed = AccessibilitySettingsValue.parse(serialized)
        XCTAssertEqual(parsed, original)
        XCTAssertTrue(parsed.reduceMotion)
    }

    func testSerializeAndParseRoundTripReduceMotionFalse() {
        let original = AccessibilitySettingsValue(
            textScale: .system,
            colourblind: .off,
            highContrast: false,
            reduceMotion: false,
            captionsMode: .unavailable
        )
        let serialized = original.serialize()
        XCTAssertTrue(serialized.contains("reduce_motion=false\n"))

        let parsed = AccessibilitySettingsValue.parse(serialized)
        XCTAssertEqual(parsed, original)
        XCTAssertFalse(parsed.reduceMotion)
    }

    func testParseReduceMotionVariantsAndFailSafeDefaults() {
        XCTAssertTrue(AccessibilitySettingsValue.parse("reduce_motion=true").reduceMotion)
        XCTAssertTrue(AccessibilitySettingsValue.parse("reduce_motion=TRUE").reduceMotion)
        XCTAssertTrue(AccessibilitySettingsValue.parse("reduce_motion=1").reduceMotion)
        XCTAssertFalse(AccessibilitySettingsValue.parse("reduce_motion=false").reduceMotion)
        XCTAssertFalse(AccessibilitySettingsValue.parse("reduce_motion=0").reduceMotion)
        XCTAssertFalse(AccessibilitySettingsValue.parse("reduce_motion=invalid").reduceMotion)
        XCTAssertFalse(AccessibilitySettingsValue.parse("# comment only\n").reduceMotion)
        XCTAssertFalse(AccessibilitySettingsValue.parse(nil).reduceMotion)
    }

    // MARK: - MotionTokenPolicy & LayoutPack.motionProfile (motion-contracts.v1)

    func testMotionTokenPolicyCanonicalProfileValues() {
        XCTAssertEqual(MotionTokenPolicy.contractVersion, 1)
        XCTAssertEqual(MotionTokenPolicy.reducedOverlayDuration, 0.15, accuracy: 0.0001)
        XCTAssertEqual(AccessibilityMotion.reducedCrossfadeDuration, 0.15, accuracy: 0.0001)
        XCTAssertEqual(AccessibilityMotion.standardOverlayDuration, 0.20, accuracy: 0.0001)
        XCTAssertEqual(MotionTokenPolicy.reducedImperativeMode, .instant)
        XCTAssertEqual(MotionTokenPolicy.reducedSpatialMode, .instant)
        XCTAssertEqual(MotionTokenPolicy.reducedInfiniteMode, .disabled)
        XCTAssertEqual(MotionTokenPolicy.reducedOverlayMode, .crossfade)

        let standard = MotionTokenPolicy.tokens(for: .standard)
        XCTAssertEqual(standard.settleDuration, 0.28, accuracy: 0.0001)
        XCTAssertEqual(standard.pressDuration, 0.12, accuracy: 0.0001)
        XCTAssertEqual(standard.reflowDuration, 0.20, accuracy: 0.0001)
        XCTAssertEqual(standard.toggleSlideDuration, 0.18, accuracy: 0.0001)
        XCTAssertEqual(standard.overlayDuration, 0.20, accuracy: 0.0001)
        XCTAssertFalse(standard.springEnabled)

        let expressive = MotionTokenPolicy.tokens(for: .expressive)
        XCTAssertEqual(expressive.settleDuration, 0.34, accuracy: 0.0001)
        XCTAssertEqual(expressive.pressDuration, 0.10, accuracy: 0.0001)
        XCTAssertEqual(expressive.reflowDuration, 0.24, accuracy: 0.0001)
        XCTAssertEqual(expressive.toggleSlideDuration, 0.22, accuracy: 0.0001)
        XCTAssertEqual(expressive.overlayDuration, 0.24, accuracy: 0.0001)
        XCTAssertTrue(expressive.springEnabled)
        XCTAssertEqual(expressive.springResponse, 0.32, accuracy: 0.0001)
        XCTAssertEqual(expressive.springDampingFraction, 0.75, accuracy: 0.0001)

        let reduced = MotionTokenPolicy.tokens(for: .reduced)
        XCTAssertEqual(reduced.settleDuration, 0.0, accuracy: 0.0001)
        XCTAssertEqual(reduced.pressDuration, 0.0, accuracy: 0.0001)
        XCTAssertEqual(reduced.reflowDuration, 0.0, accuracy: 0.0001)
        XCTAssertEqual(reduced.toggleSlideDuration, 0.0, accuracy: 0.0001)
        XCTAssertEqual(reduced.overlayDuration, 0.0, accuracy: 0.0001)
        XCTAssertFalse(reduced.springEnabled)
    }

    func testLayoutPackMotionProfileAssignmentsMatchCanonicalContracts() {
        for pack in LayoutPacks.all {
            let expected: MotionProfile
            switch pack.key {
            case "liquid_glass", "m3_expressive", "cyberpunk", "orbital", "stargate", "psp_xmb":
                expected = .expressive
            default:
                expected = .standard
            }
            XCTAssertEqual(pack.motionProfile, expected, "Unexpected motionProfile for \(pack.key)")
        }

        // Canonical aliases and web-only canonical layouts resolve consistently via MotionTokenPolicy.
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "modern_glass"), .expressive)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "material3"), .expressive)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "m3_expressive"), .expressive)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "cyberpunk"), .expressive)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "psp-xmb"), .expressive)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "art_deco"), .standard)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "retro_os"), .standard)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "swiss"), .standard)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "brutalist"), .standard)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "skeuomorph"), .standard)
        XCTAssertEqual(MotionTokenPolicy.motionProfile(forLayoutKey: "unknown_future_pack"), .standard)
    }

    func testAccessibilityMotionProfileAwareHelpersRespectReduceMotion() {
        XCTAssertEqual(
            AccessibilityMotion.effectiveProfile(for: LayoutPacks.liquidGlass, inApp: false, system: false),
            .expressive
        )
        XCTAssertEqual(
            AccessibilityMotion.effectiveProfile(for: LayoutPacks.liquidGlass, inApp: true, system: false),
            .reduced
        )
        XCTAssertEqual(
            AccessibilityMotion.effectiveProfile(for: LayoutPacks.terminal, inApp: false, system: false),
            .standard
        )
        XCTAssertEqual(
            AccessibilityMotion.tokens(for: .expressive, inApp: false, system: true),
            MotionTokenPolicy.tokens(for: .reduced)
        )

        XCTAssertEqual(
            AccessibilityMotion.settleAnimation(profile: .standard, inApp: false, system: false),
            .easeOut(duration: 0.28)
        )
        XCTAssertEqual(
            AccessibilityMotion.settleAnimation(profile: .expressive, inApp: false, system: false),
            .spring(response: 0.32, dampingFraction: 0.75)
        )
        XCTAssertNil(
            AccessibilityMotion.settleAnimation(profile: .expressive, inApp: true, system: false)
        )
        XCTAssertNil(
            AccessibilityMotion.settleAnimation(profile: .reduced, inApp: false, system: false)
        )

        XCTAssertEqual(
            AccessibilityMotion.pressAnimation(profile: .standard, inApp: false, system: false),
            .easeInOut(duration: 0.12)
        )
        XCTAssertEqual(
            AccessibilityMotion.pressAnimation(profile: .expressive, inApp: false, system: false),
            .easeInOut(duration: 0.10)
        )
        XCTAssertNil(
            AccessibilityMotion.pressAnimation(profile: .expressive, inApp: false, system: true)
        )

        XCTAssertTrue(AccessibilityMotion.allowsInfiniteMotion(inApp: false, system: false))
        XCTAssertFalse(AccessibilityMotion.allowsInfiniteMotion(inApp: true, system: false))
        XCTAssertFalse(AccessibilityMotion.allowsInfiniteMotion(inApp: false, system: true))

        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(for: .standard, inApp: false, system: false),
            .easeInOut(duration: 0.20)
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(for: .expressive, inApp: false, system: false),
            .spring(response: 0.32, dampingFraction: 0.75)
        )
        XCTAssertEqual(
            AccessibilityMotion.overlayAnimation(for: .expressive, inApp: true, system: false),
            .easeInOut(duration: 0.15)
        )
    }
}
