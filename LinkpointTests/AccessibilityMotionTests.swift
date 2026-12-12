import SwiftUI
import XCTest

#if canImport(Linkpoint)
    @testable import Linkpoint

    final class AccessibilityMotionTests: XCTestCase {
        // MARK: - AccessibilityMotion.shouldReduceMotion(inApp:system:)

        func testShouldReduceMotionAllCombinations() {
            XCTAssertFalse(AccessibilityMotion.shouldReduceMotion(inApp: false, system: false))
            XCTAssertTrue(AccessibilityMotion.shouldReduceMotion(inApp: true, system: false))
            XCTAssertTrue(AccessibilityMotion.shouldReduceMotion(inApp: false, system: true))
            XCTAssertTrue(AccessibilityMotion.shouldReduceMotion(inApp: true, system: true))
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
    }
#endif
