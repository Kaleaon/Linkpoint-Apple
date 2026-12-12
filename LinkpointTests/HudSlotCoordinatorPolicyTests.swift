// XCTest goldens for HudSlotCoordinatorPolicy.swift (mirror
// cycle 474, iOS catch-up for cycle 472; Android PR #238 merge
// 8741f096). Behaviour tests only — no source-string assertions.
// UNVERIFIED-ON-APPLE: no Xcode/swift on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class HudSlotCoordinatorPolicyTests: XCTestCase {
    // MARK: Top clearance

    func testTopClearanceFloorsAtMinTopBarPlusGutter() {
        XCTAssertEqual(HudSlotGeometry.topClearance(measuredTopHudHeight: 0), 66)
        XCTAssertEqual(HudSlotGeometry.topClearance(measuredTopHudHeight: 40), 66)
        XCTAssertEqual(HudSlotGeometry.topClearance(measuredTopHudHeight: 100), 108)
    }

    func testTopClearanceAddsSafeAreaAndClampsToViewport() {
        XCTAssertEqual(
            HudSlotGeometry.topClearance(measuredTopHudHeight: 100, safeAreaTop: 47),
            155
        )
        // Overlay 300 tall in a 700 viewport: latest start is 400,
        // clearance 155 already fits, unchanged.
        XCTAssertEqual(
            HudSlotGeometry.topClearance(
                measuredTopHudHeight: 100, safeAreaTop: 47,
                viewportHeight: 700, overlayHeight: 300
            ),
            155
        )
        // Short landscape viewport: clearance clamps so the overlay
        // bottom stays inside, but never above the safe area.
        XCTAssertEqual(
            HudSlotGeometry.topClearance(
                measuredTopHudHeight: 200, safeAreaTop: 0,
                viewportHeight: 320, overlayHeight: 300
            ),
            20
        )
        XCTAssertEqual(
            HudSlotGeometry.topClearance(
                measuredTopHudHeight: 200, safeAreaTop: 47,
                viewportHeight: 320, overlayHeight: 300
            ),
            47
        )
    }

    func testSlotConstants() {
        XCTAssertEqual(HudSlotGeometry.minimapWidth, 196)
        XCTAssertEqual(HudSlotGeometry.minTouchTarget, 48)
    }

    // MARK: Exclusivity transitions

    func testOpenToolClosesPickCameraAndHover() {
        var state = HudOverlayState()
        state.hasSelectedPick = true
        state.camControlsExpanded = true
        state.showHoverPopover = true
        let next = state.openTool(.gestures)
        XCTAssertEqual(next.activeTool, .gestures)
        XCTAssertFalse(next.hasSelectedPick)
        XCTAssertFalse(next.camControlsExpanded)
        XCTAssertFalse(next.showHoverPopover)
    }

    func testToggleToolAndOpenPick() {
        let open = HudOverlayState().openTool(.ao)
        XCTAssertNil(open.toggleTool(.ao).activeTool)
        XCTAssertEqual(open.toggleTool(.poser).activeTool, .poser)
        let pick = open.setHoverPopoverVisible(true).openPick()
        XCTAssertTrue(pick.hasSelectedPick)
        XCTAssertNil(pick.activeTool)
        XCTAssertFalse(pick.showHoverPopover)
        XCTAssertFalse(pick.dismissPick().hasSelectedPick)
    }

    func testExpandCameraClosesToolAndPickCollapseClosesHover() {
        var state = HudOverlayState()
        state.activeTool = .toolsMenu
        state.hasSelectedPick = true
        let expanded = state.setCameraControlsExpanded(true)
        XCTAssertTrue(expanded.camControlsExpanded)
        XCTAssertNil(expanded.activeTool)
        XCTAssertFalse(expanded.hasSelectedPick)
        let collapsed = expanded.setHoverPopoverVisible(true)
            .setCameraControlsExpanded(false)
        XCTAssertFalse(collapsed.camControlsExpanded)
        XCTAssertFalse(collapsed.showHoverPopover)
    }

    // MARK: Single-source dismissal order

    func testDismissalOrderIsTheSingleSource() {
        var state = HudOverlayState()
        state.activeTool = .diagnostics
        state.hasSelectedPick = true
        state.hasSharedMediaTarget = true
        state.camControlsExpanded = true
        state.hudMenuOpen = true
        state.showHoverPopover = true
        state.hudEditLayoutMode = true
        state.diagnosticPickMode = true
        XCTAssertTrue(state.anyTransientOverlayOpen)
        XCTAssertTrue(state.hasDismissibleOverlay)
        var seen: [HudOverlaySlot] = []
        while let top = state.topOverlay {
            seen.append(top)
            state = state.dismissTopOverlay()
        }
        XCTAssertEqual(seen, HudOverlayState.dismissalOrder)
        XCTAssertEqual(seen, [
            .diagnosticPick, .hudEditLayout, .hoverPopover, .hudMenu,
            .cameraControls, .sharedMedia, .selectedPick, .activeTool,
        ])
        XCTAssertFalse(state.anyTransientOverlayOpen)
        XCTAssertEqual(state.dismissTopOverlay(), state)
    }

    func testZenResetClearsEverythingIncludingSharedMedia() {
        var state = HudOverlayState()
        state.activeTool = .mcpCenter
        state.hasSharedMediaTarget = true
        state.diagnosticPickMode = true
        XCTAssertEqual(state.resetForZenMode(), HudOverlayState())
    }

    // MARK: Themed surface colours

    private func scheme(
        background: LinkpointRGB, onSurface: LinkpointRGB,
        surfaceContainerHigh: LinkpointRGB
    ) -> LinkpointScheme {
        // Build via the real scheme builder is overkill here; the
        // resolver only reads background / onSurface /
        // surfaceContainerHigh, so fill the rest with background.
        LinkpointScheme(
            primary: background, onPrimary: onSurface,
            primaryContainer: background, onPrimaryContainer: onSurface,
            inversePrimary: background, secondary: background,
            onSecondary: onSurface, secondaryContainer: background,
            onSecondaryContainer: onSurface, tertiary: background,
            onTertiary: onSurface, tertiaryContainer: background,
            onTertiaryContainer: onSurface, background: background,
            onBackground: onSurface, surface: background,
            onSurface: onSurface, surfaceVariant: background,
            onSurfaceVariant: onSurface, surfaceTint: background,
            inverseSurface: onSurface, inverseOnSurface: background,
            error: background, onError: onSurface,
            errorContainer: background, onErrorContainer: onSurface,
            outline: background, outlineVariant: background,
            scrim: background, surfaceBright: background,
            surfaceDim: background, surfaceContainerLowest: background,
            surfaceContainerLow: background, surfaceContainer: background,
            surfaceContainerHigh: surfaceContainerHigh,
            surfaceContainerHighest: background
        )
    }

    func testSurfaceReferenceBackgroundPerNavChrome() {
        let dark = scheme(
            background: LinkpointRGB(red: 0.05, green: 0.05, blue: 0.08),
            onSurface: .white,
            surfaceContainerHigh: LinkpointRGB(red: 0.2, green: 0.2, blue: 0.25)
        )
        let panel = LinkpointRGB(red: 0.1, green: 0.1, blue: 0.12)
        XCTAssertEqual(
            HudSurfaceColors.resolve(
                navChrome: .lcarsSplitFrame, scheme: dark, panelContainer: panel
            ).background, .black
        )
        XCTAssertEqual(
            HudSurfaceColors.resolve(
                navChrome: .pipBoy, scheme: dark, panelContainer: panel
            ).background, dark.background
        )
        XCTAssertEqual(
            HudSurfaceColors.resolve(
                navChrome: .liquidGlass, scheme: dark, panelContainer: panel
            ).background, dark.surfaceContainerHigh
        )
        XCTAssertEqual(
            HudSurfaceColors.resolve(
                navChrome: .bottomDock, scheme: dark, panelContainer: panel
            ).background, panel
        )
        let override = LinkpointRGB(red: 0.3, green: 0.1, blue: 0.1)
        XCTAssertEqual(
            HudSurfaceColors.resolve(
                navChrome: .lcarsSplitFrame, scheme: dark,
                panelContainer: panel, containerOverride: override
            ).background, override
        )
    }

    func testSurfaceForegroundMeetsAAOnCompositedBackground() {
        // Translucent white-ish container over a black backdrop:
        // Android checked contrast against the opaque white and
        // could pick a light foreground that vanishes once
        // composited. Here the foreground must meet AA against
        // the composited (mid-grey) background.
        let light = scheme(
            background: .white, onSurface: .white,
            surfaceContainerHigh: .white
        )
        let resolved = HudSurfaceColors.resolve(
            navChrome: .bottomDock, scheme: light, panelContainer: .white,
            containerAlpha: 0.5, backdrop: .black
        )
        XCTAssertEqual(resolved.background.red, 0.5, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(resolved.foreground, resolved.background),
            ColorContrast.wcagAAText
        )
    }
}
