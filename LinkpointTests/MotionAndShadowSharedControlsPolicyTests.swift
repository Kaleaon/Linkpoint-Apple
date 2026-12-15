import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Static policy guardrails ensuring `MotionInterpolationView`, `SpotShadowView`,
/// and `GraphicsSettingsView` share single internal subviews for motion smoothing
/// and shadow controls with consistent accessibility traits, identifiers, and
/// typography.
final class MotionAndShadowSharedControlsPolicyTests: XCTestCase {
    // MARK: - Source tree helpers

    private static var linkpointSourceDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint", isDirectory: true)
    }

    private func readLinkpointFile(_ fileName: String) throws -> String {
        let url = Self.linkpointSourceDirectory.appendingPathComponent(fileName)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func slice(of source: String, from marker: String, until endMarker: String? = nil) -> String? {
        guard let startRange = source.range(of: marker) else { return nil }
        let remainder = source[startRange.lowerBound...]
        if let endMarker, let endRange = remainder.range(of: endMarker) {
            return String(remainder[..<endRange.lowerBound])
        }
        return String(remainder)
    }

    // MARK: - Shared subview reuse

    func testMotionSmoothingControlRowsExtractedAndReused() throws {
        let motionSource = try readLinkpointFile("MotionInterpolationView.swift")
        let graphicsSource = try readLinkpointFile("GraphicsSettingsView.swift")

        XCTAssertTrue(
            motionSource.contains("struct MotionSmoothingControlRows: View"),
            "MotionInterpolationView.swift must define internal MotionSmoothingControlRows"
        )

        let motionViewBody = try XCTUnwrap(
            slice(of: motionSource, from: "struct MotionInterpolationView: View", until: "struct MotionSmoothingControlRows: View")
        )
        XCTAssertTrue(
            motionViewBody.contains("MotionSmoothingControlRows()"),
            "MotionInterpolationView must render MotionSmoothingControlRows()"
        )
        XCTAssertFalse(
            motionViewBody.contains("Toggle(\"Velocity interpolate\""),
            "MotionInterpolationView must delegate motion controls to MotionSmoothingControlRows"
        )

        let graphicsMotionSection = try XCTUnwrap(
            slice(of: graphicsSource, from: "private var motionSmoothingRows: some View")
        )
        XCTAssertTrue(
            graphicsMotionSection.contains("MotionSmoothingControlRows()"),
            "GraphicsSettingsView.motionSmoothingRows must render MotionSmoothingControlRows()"
        )
        XCTAssertFalse(
            graphicsSource.contains("Toggle(\"Velocity interpolate\""),
            "GraphicsSettingsView must not duplicate Velocity interpolate toggle"
        )
        XCTAssertFalse(
            graphicsSource.contains("Toggle(\"Ping interpolate\""),
            "GraphicsSettingsView must not duplicate Ping interpolate toggle"
        )
        XCTAssertFalse(
            graphicsSource.contains("Text(\"Interpolation time\")"),
            "GraphicsSettingsView must not duplicate Interpolation time stepper"
        )
        XCTAssertFalse(
            graphicsSource.contains("Text(\"Interpolation phase out\")"),
            "GraphicsSettingsView must not duplicate Interpolation phase out stepper"
        )
        XCTAssertFalse(
            graphicsSource.contains("Text(\"Region crossing interpolation time\")"),
            "GraphicsSettingsView must not duplicate Region crossing interpolation time stepper"
        )
        XCTAssertTrue(
            graphicsMotionSection.contains("MotionInterpolation.m2HonestLine")
                && graphicsMotionSection.contains("motion.tick_state_value")
                && graphicsMotionSection.contains("shell.motion.own_avatar_is_never_predicted"),
            "GraphicsSettingsView.motionSmoothingRows must retain the three concise status lines"
        )
    }

    func testShadowControlSubviewsExtractedAndReused() throws {
        let spotSource = try readLinkpointFile("SpotShadowView.swift")
        let graphicsSource = try readLinkpointFile("GraphicsSettingsView.swift")

        let pickerSection = try XCTUnwrap(
            slice(of: spotSource, from: "struct ShadowDetailPicker: View", until: "struct SpotShadowMapsStatusView: View")
        )
        XCTAssertTrue(
            pickerSection.contains("@Environment(RenderingSettingsStore.self)"),
            "ShadowDetailPicker must read RenderingSettingsStore from @Environment"
        )
        XCTAssertTrue(
            pickerSection.contains("Text(level.label)\n                        .linkpointFont(.body)"),
            "ShadowDetailPicker must apply .linkpointFont(.body) to level.label"
        )
        XCTAssertTrue(
            pickerSection.contains(".accessibilityIdentifier(\"settings_shadow_detail_picker\")"),
            "ShadowDetailPicker must attach settings_shadow_detail_picker accessibility identifier"
        )

        let statusSection = try XCTUnwrap(
            slice(of: spotSource, from: "struct SpotShadowMapsStatusView: View")
        )
        XCTAssertTrue(
            statusSection.contains("@Environment(RenderingSettingsStore.self)"),
            "SpotShadowMapsStatusView must read RenderingSettingsStore from @Environment"
        )
        XCTAssertTrue(
            statusSection.contains("Text(LocalizedStringKey(\"shell.spot_shadow.spot_shadow_maps_in_use\"))"),
            "SpotShadowMapsStatusView must own the spot shadow maps readout"
        )

        let spotViewBody = try XCTUnwrap(
            slice(of: spotSource, from: "struct SpotShadowView: View", until: "struct ShadowDetailPicker: View")
        )
        XCTAssertTrue(
            spotViewBody.contains("ShadowDetailPicker()"),
            "SpotShadowView must render ShadowDetailPicker()"
        )
        XCTAssertTrue(
            spotViewBody.contains("SpotShadowMapsStatusView()"),
            "SpotShadowView must render SpotShadowMapsStatusView()"
        )

        XCTAssertTrue(
            graphicsSource.contains("ShadowDetailPicker()"),
            "GraphicsSettingsView must render ShadowDetailPicker()"
        )
        XCTAssertTrue(
            graphicsSource.contains("SpotShadowMapsStatusView()"),
            "GraphicsSettingsView must render SpotShadowMapsStatusView()"
        )
        XCTAssertFalse(
            graphicsSource.contains("Picker(\"Shadow detail\""),
            "GraphicsSettingsView must not duplicate the inline Shadow detail picker"
        )
        XCTAssertFalse(
            graphicsSource.contains("settings_shadow_detail_picker"),
            "GraphicsSettingsView must rely on ShadowDetailPicker for settings_shadow_detail_picker"
        )
        XCTAssertFalse(
            graphicsSource.contains("shell.spot_shadow.spot_shadow_maps_in_use"),
            "GraphicsSettingsView must not duplicate the Spot shadow maps readout"
        )
    }

    // MARK: - Section header traits & footer typography

    func testMotionInterpolationViewHeadersAndFooters() throws {
        let motionSource = try readLinkpointFile("MotionInterpolationView.swift")
        let motionViewBody = try XCTUnwrap(
            slice(of: motionSource, from: "struct MotionInterpolationView: View", until: "struct MotionSmoothingControlRows: View")
        )

        XCTAssertEqual(
            motionViewBody.components(separatedBy: ".accessibilityAddTraits(.isHeader)").count - 1,
            2,
            "MotionInterpolationView must apply .accessibilityAddTraits(.isHeader) to both section headers"
        )
        XCTAssertTrue(
            motionViewBody.contains("Text(LocalizedStringKey(\"shell.motion.motion_smoothing\"))\n                    .accessibilityAddTraits(.isHeader)"),
            "MOTION SMOOTHING header must carry .accessibilityAddTraits(.isHeader)"
        )
        XCTAssertTrue(
            motionViewBody.contains("Text(LocalizedStringKey(\"shell.motion.render_loop\"))\n                    .accessibilityAddTraits(.isHeader)"),
            "RENDER LOOP header must carry .accessibilityAddTraits(.isHeader)"
        )

        let footerParts = motionViewBody.components(separatedBy: "} footer: {")
        XCTAssertEqual(footerParts.count - 1, 2, "MotionInterpolationView must define two section footers")
        for (index, part) in footerParts.dropFirst().enumerated() {
            let footerBlock = String(part.prefix(400))
            XCTAssertTrue(
                footerBlock.contains(".linkpointFont(.footnote)"),
                "MotionInterpolationView footer \(index + 1) must apply .linkpointFont(.footnote)"
            )
        }
    }

    func testSpotShadowViewHeadersAndFooters() throws {
        let spotSource = try readLinkpointFile("SpotShadowView.swift")
        let spotViewBody = try XCTUnwrap(
            slice(of: spotSource, from: "struct SpotShadowView: View", until: "struct ShadowDetailPicker: View")
        )

        XCTAssertEqual(
            spotViewBody.components(separatedBy: ".accessibilityAddTraits(.isHeader)").count - 1,
            2,
            "SpotShadowView must apply .accessibilityAddTraits(.isHeader) to both section headers"
        )
        XCTAssertTrue(
            spotViewBody.contains("Text(L10n.Shell.SpotShadow.shadowDetail.key)\n                    .accessibilityAddTraits(.isHeader)"),
            "SHADOW DETAIL header must carry .accessibilityAddTraits(.isHeader)"
        )
        XCTAssertTrue(
            spotViewBody.contains("Text(L10n.Shell.SpotShadow.shadowMaps.key)\n                    .accessibilityAddTraits(.isHeader)"),
            "SHADOW MAPS header must carry .accessibilityAddTraits(.isHeader)"
        )

        let footerParts = spotViewBody.components(separatedBy: "} footer: {")
        XCTAssertEqual(footerParts.count - 1, 2, "SpotShadowView must define two section footers")
        XCTAssertTrue(
            footerParts[1].contains(".linkpointFont(.footnote)"),
            "SpotShadowView SHADOW DETAIL footer must apply .linkpointFont(.footnote)"
        )
        XCTAssertEqual(
            footerParts[2].components(separatedBy: ".linkpointFont(.footnote)").count - 1,
            2,
            "SpotShadowView SHADOW MAPS footer must apply .linkpointFont(.footnote) to both branches"
        )
    }

    func testGraphicsSettingsLightingSectionPreservesTraitsFootersAndShadowOnChange() throws {
        let graphicsSource = try readLinkpointFile("GraphicsSettingsView.swift")

        XCTAssertTrue(
            graphicsSource.contains("Text(LocalizedStringKey(\"settings.graphics.lighting_shadows\"))\n                    .accessibilityAddTraits(.isHeader)"),
            "GraphicsSettingsView Lighting & Shadows header must keep .accessibilityAddTraits(.isHeader)"
        )
        XCTAssertTrue(
            graphicsSource.contains(".onChange(of: renderingSettingsStore.shadowDetail)"),
            "GraphicsSettingsView must preserve .onChange(of: renderingSettingsStore.shadowDetail)"
        )
    }
}
