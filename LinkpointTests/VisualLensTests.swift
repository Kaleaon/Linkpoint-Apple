// VisualLensTests.swift — Unit tests for Hybrid Visual Lens UV eligibility,
// normalized crop geometry, SLURL/ViewerUri/QR/pairing action extraction,
// concurrent scanner outcomes, and pick/menu wiring.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private struct MockVisualLensOcrEngine: VisualLensOcrEngine {
    let handler: @Sendable (String) async throws -> String

    func recognizeText(in image: String) async throws -> String {
        try await handler(image)
    }
}

private struct MockVisualLensQrEngine: VisualLensQrEngine {
    let handler: @Sendable (String) async throws -> [String]

    func decodeQrPayloads(in image: String) async throws -> [String] {
        try await handler(image)
    }
}

private enum MockVisualLensError: Error {
    case ocrUnavailable
    case qrUnavailable
}

final class VisualLensTests: XCTestCase {
    private let validTextureId = UUID()

    // MARK: - Prim-Face UV Eligibility

    func testEvaluatePrimFaceAllowsStandardUnanimatedTexture() {
        let appearance = WorldPrimFaceAppearance(
            faceIndex: 2,
            textureId: validTextureId,
            repeatU: 1.0,
            repeatV: 1.0,
            offsetU: 0.0,
            offsetV: 0.0,
            rotation: 0.0
        )

        let reason = VisualLensImageResolver.evaluatePrimFaceForTextureRead(
            appearance: appearance,
            textureAnim: nil,
            hasSharedMedia: false
        )
        XCTAssertEqual(reason, .none)
    }

    func testEvaluatePrimFaceRejectsMissingAppearance() {
        let reason = VisualLensImageResolver.evaluatePrimFaceForTextureRead(
            appearance: nil
        )
        XCTAssertEqual(reason, .noTextureEntry)
    }

    func testEvaluatePrimFaceRejectsSharedMediaFace() {
        let appearance = WorldPrimFaceAppearance(faceIndex: 0, textureId: validTextureId)
        let reason = VisualLensImageResolver.evaluatePrimFaceForTextureRead(
            appearance: appearance,
            hasSharedMedia: true
        )
        XCTAssertEqual(reason, .sharedMediaFace)
    }

    func testEvaluatePrimFaceRejectsNilNullAndBlankTextures() {
        let nilFace = WorldPrimFaceAppearance(faceIndex: 0, textureId: nil)
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(appearance: nilFace),
            .blankOrNullTexture
        )

        let nullFace = WorldPrimFaceAppearance(faceIndex: 0, textureId: VisualLensImageResolver.nullTextureId)
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(appearance: nullFace),
            .blankOrNullTexture
        )

        let blankFace = WorldPrimFaceAppearance(faceIndex: 0, textureId: VisualLensImageResolver.blankTextureId)
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(appearance: blankFace),
            .blankOrNullTexture
        )

        // Mirror cycle 1019 (Android 3b1e7b45): BoM
        // sentinel face textures fall back like
        // blank/null, never a direct texture read.
        let bomFace = WorldPrimFaceAppearance(
            faceIndex: 0,
            textureId: AvatarTextureSlots.bomHead)
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(appearance: bomFace),
            .blankOrNullTexture
        )
    }

    func testEvaluatePrimFaceRejectsNonStandardUvRepeatOffsetRotationAndPbrTransform() {
        let tiled = WorldPrimFaceAppearance(faceIndex: 0, textureId: validTextureId, repeatU: 2.0)
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(appearance: tiled),
            .nonStandardUv
        )

        let offset = WorldPrimFaceAppearance(faceIndex: 0, textureId: validTextureId, offsetV: 0.25)
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(appearance: offset),
            .nonStandardUv
        )

        let rotated = WorldPrimFaceAppearance(faceIndex: 0, textureId: validTextureId, rotation: 0.5)
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(appearance: rotated),
            .nonStandardUv
        )

        let pbrTransformed = WorldPrimFaceAppearance(
            faceIndex: 0,
            textureId: validTextureId,
            baseColorTransform: WorldPbrTextureTransform(scaleU: 1.5, scaleV: 1.0)
        )
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(appearance: pbrTransformed),
            .nonStandardUv
        )
    }

    func testEvaluatePrimFaceHandlesTextureAnimationPerFace() {
        let appearance = WorldPrimFaceAppearance(faceIndex: 1, textureId: validTextureId)

        let matchingAnim = WorldPrimTextureAnim(
            mode: WorldPrimTextureAnim.modeAnimOn | WorldPrimTextureAnim.modeLoop,
            face: 1,
            rate: 2.0
        )
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(
                appearance: appearance,
                textureAnim: matchingAnim
            ),
            .animatedTexture
        )

        let allSidesAnim = WorldPrimTextureAnim(
            mode: WorldPrimTextureAnim.modeAnimOn,
            face: WorldPrimTextureAnim.allSidesFace,
            rate: 1.0
        )
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(
                appearance: appearance,
                textureAnim: allSidesAnim
            ),
            .animatedTexture
        )

        let otherFaceAnim = WorldPrimTextureAnim(
            mode: WorldPrimTextureAnim.modeAnimOn,
            face: 3,
            rate: 1.0
        )
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(
                appearance: appearance,
                textureAnim: otherFaceAnim
            ),
            .none
        )

        let disabledAnim = WorldPrimTextureAnim(mode: 0, face: 1, rate: 1.0)
        XCTAssertEqual(
            VisualLensImageResolver.evaluatePrimFaceForTextureRead(
                appearance: appearance,
                textureAnim: disabledAnim
            ),
            .none
        )
    }

    // MARK: - RGBA8 Row Flip & Initial Tap Crop

    func testFlipRgbaRowsIfBottomUpReversesRowOrder() {
        // 2x2 RGBA8: row 0 = [1..8], row 1 = [9..16]
        let row0: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8]
        let row1: [UInt8] = [9, 10, 11, 12, 13, 14, 15, 16]
        let raw = Data(row0 + row1)

        let flipped = VisualLensImageResolver.flipRgbaRowsIfBottomUp(
            raw: raw,
            width: 2,
            height: 2,
            isTopDown: false
        )
        XCTAssertEqual(flipped, Data(row1 + row0))

        let unchanged = VisualLensImageResolver.flipRgbaRowsIfBottomUp(
            raw: raw,
            width: 2,
            height: 2,
            isTopDown: true
        )
        XCTAssertEqual(unchanged, raw)
    }

    func testInitialCropAroundTapCentersAndFallsBackToDefault() {
        let centered = VisualLensImageResolver.initialCropAroundTap(
            screenX: 500,
            screenY: 500,
            viewportWidth: 1000,
            viewportHeight: 1000
        )
        XCTAssertEqual((centered.left + centered.right) / 2, 0.5, accuracy: 0.001)
        XCTAssertEqual((centered.top + centered.bottom) / 2, 0.5, accuracy: 0.001)

        let fallback = VisualLensImageResolver.initialCropAroundTap(
            screenX: nil,
            screenY: nil,
            viewportWidth: 1000,
            viewportHeight: 1000
        )
        XCTAssertEqual(fallback, .defaultRect)
    }

    // MARK: - Normalized Crop Rect Geometry

    func testNormalizedCropRectClampingAndMinSpan() {
        let degenerate = NormalizedCropRect(left: -0.5, top: 0.99, right: -0.2, bottom: 0.95)
        let clamped = degenerate.clamped()
        XCTAssertGreaterThanOrEqual(clamped.left, 0)
        XCTAssertGreaterThanOrEqual(clamped.top, 0)
        XCTAssertLessThanOrEqual(clamped.right, 1)
        XCTAssertLessThanOrEqual(clamped.bottom, 1)
        XCTAssertGreaterThanOrEqual(clamped.width, NormalizedCropRect.minSpan - 0.0001)
        XCTAssertGreaterThanOrEqual(clamped.height, NormalizedCropRect.minSpan - 0.0001)
    }

    func testNormalizedCropRectMoveAndCornerDrags() {
        let base = NormalizedCropRect(left: 0.2, top: 0.2, right: 0.6, bottom: 0.6)

        let moved = base.applyingDrag(handle: .move, dx: 0.5, dy: -0.5)
        XCTAssertEqual(moved.right, 1.0, accuracy: 0.001)
        XCTAssertEqual(moved.left, 0.6, accuracy: 0.001)
        XCTAssertEqual(moved.top, 0.0, accuracy: 0.001)
        XCTAssertEqual(moved.bottom, 0.4, accuracy: 0.001)

        let tl = base.applyingDrag(handle: .topLeft, dx: 0.5, dy: 0.5)
        XCTAssertEqual(tl.right, 0.6, accuracy: 0.001)
        XCTAssertEqual(tl.bottom, 0.6, accuracy: 0.001)
        XCTAssertEqual(tl.width, NormalizedCropRect.minSpan, accuracy: 0.001)
        XCTAssertEqual(tl.height, NormalizedCropRect.minSpan, accuracy: 0.001)

        let br = base.applyingDrag(handle: .bottomRight, dx: 0.2, dy: 0.3)
        XCTAssertEqual(br.left, 0.2, accuracy: 0.001)
        XCTAssertEqual(br.top, 0.2, accuracy: 0.001)
        XCTAssertEqual(br.right, 0.8, accuracy: 0.001)
        XCTAssertEqual(br.bottom, 0.9, accuracy: 0.001)
    }

    func testNormalizedCropRectExpandShrinkAndPixelBounds() {
        let base = NormalizedCropRect(left: 0.25, top: 0.25, right: 0.75, bottom: 0.75)
        let expanded = base.expanded()
        XCTAssertGreaterThan(expanded.width, base.width)
        XCTAssertGreaterThan(expanded.height, base.height)

        let shrunk = base.shrunk()
        XCTAssertLessThan(shrunk.width, base.width)
        XCTAssertLessThan(shrunk.height, base.height)

        let bounds = base.toPixelBounds(imageWidth: 1000, imageHeight: 800)
        XCTAssertEqual(bounds, PixelCropBounds(left: 250, top: 200, width: 500, height: 400))
    }

    // MARK: - SLURL, ViewerUri, Pairing & QR Action Extraction

    func testLinkExtractorExtractsSlurlViewerUriPairingWebAndPlainQr() {
        let ocrText = """
        Visit our gallery: https://maps.secondlife.com/secondlife/Ahern/128/128/25
        Or read more at https://example.org/exhibit
        """
        let qrPayloads = [
            "secondlife:///app/chat/0/hello",
            "linkpoint://pair/local-region?host=192.168.1.42&port=9000",
            "linkpoint://pair/mcp?url=https://relay.example.com/mcp",
            "linkpoint://pair/routine/morning-greet",
            "GALLERY-PASS-42",
        ]

        let items = VisualLensLinkExtractor.extractActions(
            ocrText: ocrText,
            qrPayloads: qrPayloads
        )

        XCTAssertTrue(items.contains { item in
            if case .viewerUri(_, let uri, let fromQr) = item {
                return fromQr && uri.command == .chat
            }
            return false
        })
        XCTAssertTrue(items.contains { item in
            if case .pairing(_, .localRegion(let host, let port)) = item {
                return host == "192.168.1.42" && port == 9000
            }
            return false
        })
        XCTAssertTrue(items.contains { item in
            if case .pairing(_, .mcpClient(let endpoint)) = item {
                return endpoint == "https://relay.example.com/mcp"
            }
            return false
        })
        XCTAssertTrue(items.contains { item in
            if case .pairing(_, .routineTrigger(let routineId)) = item {
                return routineId == "morning-greet"
            }
            return false
        })
        XCTAssertTrue(items.contains(.plainQr(text: "GALLERY-PASS-42")))
        XCTAssertTrue(items.contains { item in
            if case .slurl(_, let destination, let fromQr) = item {
                return !fromQr && destination.regionName == "Ahern"
            }
            return false
        })
        XCTAssertTrue(items.contains { item in
            if case .webUrl(_, let url, let fromQr) = item {
                return !fromQr && url == "https://example.org/exhibit"
            }
            return false
        })
    }

    func testLinkExtractorDeduplicatesQrAndOcrDuplicates() {
        let url = "https://maps.secondlife.com/secondlife/Ahern/128/128/25"
        let items = VisualLensLinkExtractor.extractActions(
            ocrText: "Teleport here: \(url)",
            qrPayloads: [url]
        )
        XCTAssertEqual(items.count, 1)
        XCTAssertTrue(items[0].isFromQr)
    }

    // MARK: - Concurrent Scanner Outcomes

    func testScannerReturnsContentWhenBothEnginesSucceed() async {
        let scanner = VisualLensScanner<String>(
            ocrEngine: MockVisualLensOcrEngine { _ in "Welcome to Ahern" },
            qrEngine: MockVisualLensQrEngine { _ in ["https://example.org/info"] }
        )

        let outcome = await scanner.analyze("frame", sourceKind: .primTexture)
        guard case .content(let result, let failedEngines) = outcome else {
            return XCTFail("Expected .content outcome, got \(outcome)")
        }
        XCTAssertTrue(failedEngines.isEmpty)
        XCTAssertEqual(result.extractedText, "Welcome to Ahern")
        XCTAssertEqual(result.qrPayloads, ["https://example.org/info"])
        XCTAssertEqual(result.sourceKind, .primTexture)
        XCTAssertEqual(result.actionItems.count, 1)
    }

    func testScannerPreservesQrContentWhenOcrFails() async {
        let scanner = VisualLensScanner<String>(
            ocrEngine: MockVisualLensOcrEngine { _ in throw MockVisualLensError.ocrUnavailable },
            qrEngine: MockVisualLensQrEngine { _ in ["SIGN-CODE-9"] }
        )

        let outcome = await scanner.analyze("frame", sourceKind: .viewportCrop, fallbackReason: .nonStandardUv)
        guard case .content(let result, let failedEngines) = outcome else {
            return XCTFail("Expected .content outcome with partial failure, got \(outcome)")
        }
        XCTAssertEqual(failedEngines, [.ocr])
        XCTAssertEqual(result.extractedText, "")
        XCTAssertEqual(result.qrPayloads, ["SIGN-CODE-9"])
        XCTAssertEqual(result.fallbackReason, .nonStandardUv)
    }

    func testScannerReturnsEmptyWhenNoTextOrQrFound() async {
        let scanner = VisualLensScanner<String>(
            ocrEngine: MockVisualLensOcrEngine { _ in "   \n  " },
            qrEngine: MockVisualLensQrEngine { _ in [] }
        )

        let outcome = await scanner.analyze("frame", sourceKind: .viewportCrop)
        XCTAssertEqual(
            outcome,
            .empty(sourceKind: .viewportCrop, fallbackReason: .none, failedEngines: [])
        )
    }

    func testScannerReturnsFailureWhenBothEnginesFail() async {
        let scanner = VisualLensScanner<String>(
            ocrEngine: MockVisualLensOcrEngine { _ in throw MockVisualLensError.ocrUnavailable },
            qrEngine: MockVisualLensQrEngine { _ in throw MockVisualLensError.qrUnavailable }
        )

        let outcome = await scanner.analyze("frame", sourceKind: .primTexture)
        XCTAssertEqual(
            outcome,
            .failure(sourceKind: .primTexture, fallbackReason: .none, failedEngines: [.ocr, .qr])
        )
        XCTAssertEqual(
            outcome.toScanState(),
            .error(sourceKind: .primTexture, fallbackReason: .none, reason: .enginesFailed)
        )
    }

    // MARK: - Pick Action & Tools Menu Wiring

    func testWorldPickActionResolverShowsScanSignOnlyForNonAvatarPicks() {
        let objectPick = WorldPickResult(
            localId: 101,
            fullId: UUID(),
            label: "Gallery Sign",
            isHudPrim: false,
            isAvatar: false,
            face: 0,
            uv: SIMD2<Float>(0.5, 0.5),
            st: SIMD2<Float>(0.5, 0.5),
            worldPosition: SIMD3<Float>(128, 128, 25),
            distanceMeters: 4.0,
            clickAction: 0
        )
        let objectActions = WorldPickActionResolver.resolve(pick: objectPick, nearbyObjects: [])
        XCTAssertTrue(objectActions.showScanSign)

        let avatarPick = WorldPickResult(
            localId: 202,
            fullId: UUID(),
            label: "Resident",
            isHudPrim: false,
            isAvatar: true,
            face: 0,
            uv: SIMD2<Float>(0.5, 0.5),
            st: SIMD2<Float>(0.5, 0.5),
            worldPosition: SIMD3<Float>(128, 128, 25),
            distanceMeters: 4.0,
            clickAction: 0
        )
        let avatarActions = WorldPickActionResolver.resolve(pick: avatarPick, nearbyObjects: [])
        XCTAssertFalse(avatarActions.showScanSign)
    }

    func testWorldToolsMenuAndCoordinatorExposeVisualLensWhenEnabled() {
        XCTAssertTrue(WorldToolsMenu.hostSupportedItems.contains(.visualLens))
        XCTAssertEqual(WorldToolsMenuItem.visualLens.testTag, "world_visual_lens_chip")

        var cockpit = WorldCockpitState()
        XCTAssertFalse(WorldToolsMenu.visibleItems(cockpit: cockpit).contains(.visualLens))

        cockpit.visualLensAvailable = true
        XCTAssertTrue(WorldToolsMenu.visibleItems(cockpit: cockpit).contains(.visualLens))

        let resolution = WorldViewportActionCoordinator.resolveToolsMenuAction(
            item: .visualLens,
            selectedPick: nil,
            canOpenEepEditor: false
        )
        XCTAssertEqual(resolution.action, .presentVisualLens)
    }
}
