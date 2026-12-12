// Mirror cycle 492 (iOS): Android PR #301 snapshot preview /
// J2K Photo Album upload policy vectors. UNVERIFIED-ON-APPLE
// in this sandbox (no Xcode); Appetize verdict owed.

import XCTest

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SnapshotPreviewPolicyTests: XCTestCase {
    typealias Policy = SnapshotPreviewPolicy

    func testPresetCatalogMatchesAndroid() {
        XCTAssertEqual(Policy.Resolution.allCases.map(\.label),
                       ["Screen", "1080p", "1:1 Square", "Hi-Res 2K"])
        XCTAssertEqual(Policy.targetDimensions(sourceWidth: 1170, sourceHeight: 2532,
                                               resolution: .screen),
                       Policy.Dimensions(width: 1170, height: 2532))
        XCTAssertEqual(Policy.targetDimensions(sourceWidth: 0, sourceHeight: -5,
                                               resolution: .screen),
                       Policy.Dimensions(width: 1, height: 1))
        XCTAssertEqual(Policy.LocalFormat.jpeg.mimeType, "image/jpeg")
        XCTAssertEqual(Policy.LocalFormat.png.fileExtension, "png")
        XCTAssertEqual(Policy.FramingMode.allCases.map(\.label), ["Crop", "Fit"])
    }

    func testCenterCropVectors() {
        // Landscape 16:9 cropped to 1:1 -> centered 1080x1080.
        XCTAssertEqual(Policy.centerCropRect(sourceWidth: 1920, sourceHeight: 1080,
                                             targetWidth: 1080, targetHeight: 1080),
                       Policy.Rect(left: 420, top: 0, width: 1080, height: 1080))
        // Portrait phone cropped to 16:9 -> centered 1080x608.
        let hd = Policy.centerCropRect(sourceWidth: 1080, sourceHeight: 2400,
                                       targetWidth: 1920, targetHeight: 1080)
        XCTAssertEqual(hd?.width, 1080)
        XCTAssertEqual(hd?.height, 608)
        XCTAssertEqual(hd?.top, 896)
        // Same aspect returns the whole source; bad input nil.
        XCTAssertEqual(Policy.centerCropRect(sourceWidth: 1920, sourceHeight: 1080,
                                             targetWidth: 1280, targetHeight: 720),
                       Policy.Rect(left: 0, top: 0, width: 1920, height: 1080))
        XCTAssertNil(Policy.centerCropRect(sourceWidth: 0, sourceHeight: 1080,
                                           targetWidth: 1080, targetHeight: 1080))
    }

    func testFitPlacementVectors() {
        // Portrait 1080x2400 fitted in 1920x1080 -> 486x1080.
        XCTAssertEqual(Policy.fitPlacement(sourceWidth: 1080, sourceHeight: 2400,
                                           targetWidth: 1920, targetHeight: 1080),
                       Policy.Rect(left: 717, top: 0, width: 486, height: 1080))
        XCTAssertNil(Policy.fitPlacement(sourceWidth: 1080, sourceHeight: 2400,
                                         targetWidth: 0, targetHeight: 1080))
    }

    func testJ2kUploadDimensionVectors() {
        XCTAssertEqual(Policy.j2kUploadDimensions(sourceWidth: 1920, sourceHeight: 1080,
                                                  resolution: .hd1080p),
                       Policy.Dimensions(width: 1024, height: 512))
        XCTAssertEqual(Policy.j2kUploadDimensions(sourceWidth: 1920, sourceHeight: 1080,
                                                  resolution: .square1080),
                       Policy.Dimensions(width: 1024, height: 1024))
        XCTAssertEqual(Policy.j2kUploadDimensions(sourceWidth: 1920, sourceHeight: 1080,
                                                  resolution: .hiRes2K),
                       Policy.Dimensions(width: 1024, height: 1024))
        XCTAssertEqual(Policy.j2kUploadDimensions(sourceWidth: 1080, sourceHeight: 2400,
                                                  resolution: .screen),
                       Policy.Dimensions(width: 512, height: 1024))
    }

    func testNearestPowerOfTwoTiesLowAndClamps() {
        XCTAssertEqual(Policy.nearestPowerOfTwoClamped(768, maxDimension: 1024), 512)
        XCTAssertEqual(Policy.nearestPowerOfTwoClamped(769, maxDimension: 1024), 1024)
        XCTAssertEqual(Policy.nearestPowerOfTwoClamped(1, maxDimension: 1024), 4)
        XCTAssertEqual(Policy.nearestPowerOfTwoClamped(4096, maxDimension: 1024), 1024)
        XCTAssertEqual(Policy.nearestPowerOfTwoClamped(512, maxDimension: 2), 4)
    }

    func testNameDescriptionLimitsAndDefaults() {
        XCTAssertEqual(Policy.sanitizeName(String(repeating: "A", count: 100)).count, 63)
        XCTAssertEqual(Policy.sanitizeDescription(String(repeating: "B", count: 200)).count, 127)
        let stamp = Date(timeIntervalSince1970: 0)
        let name = Policy.defaultSnapshotName(now: stamp,
                                              timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertEqual(name, "Linkpoint Snapshot 19700101_000000")
        XCTAssertTrue(Policy.cleanName("   ").hasPrefix("Linkpoint Snapshot "))
        XCTAssertEqual(Policy.cleanDescription("  hi  "), "hi")
    }

    func testFileNamePrefixSanitize() {
        XCTAssertEqual(Policy.sanitizeFileNamePrefix("My Snapshot!", fallback: "F"),
                       "My_Snapshot")
        XCTAssertEqual(Policy.sanitizeFileNamePrefix("  ..--  ", fallback: "F"), "--")
        XCTAssertEqual(Policy.sanitizeFileNamePrefix(nil, fallback: "Linkpoint_x"),
                       "Linkpoint_x")
        XCTAssertEqual(Policy.sanitizeFileNamePrefix(String(repeating: "a", count: 100),
                                                     fallback: "F").count, 63)
    }

    func testJ2kPayloadValidation() {
        XCTAssertTrue(Policy.isValidJ2kPayload(bytes: [0xFF, 0x4F, 0xFF, 0x51, 0x00],
                                               width: 512, height: 1024))
        XCTAssertFalse(Policy.isValidJ2kPayload(bytes: [0xFF, 0xD8, 0xFF, 0xE0],
                                                width: 512, height: 512))
        XCTAssertFalse(Policy.isValidJ2kPayload(bytes: [0x89, 0x50, 0x4E, 0x47],
                                                width: 512, height: 512))
        XCTAssertFalse(Policy.isValidJ2kPayload(bytes: [0xFF, 0x4F, 0xFF, 0x51],
                                                width: 500, height: 512))
        XCTAssertFalse(Policy.isValidJ2kPayload(bytes: [0xFF, 0x4F],
                                                width: 512, height: 512))
    }

    func testQuoteRequestTargetsPhotoAlbum() {
        let req = Policy.quoteRequest(name: "  Sunset  ", description: " over bay ")
        XCTAssertEqual(req.assetType, "texture")
        XCTAssertEqual(req.inventoryType, "snapshot")
        XCTAssertEqual(req.assetTypeCode, 0)
        XCTAssertEqual(req.inventoryTypeCode, 15)
        XCTAssertEqual(req.typeDefaultFolder, 15)
        XCTAssertEqual(req.name, "Sunset")
        XCTAssertEqual(req.description, "over bay")
        XCTAssertEqual(req.nextOwnerMask, 581_632)
        XCTAssertTrue(Policy.canUpload(isConnected: true, capabilityURL: "https://x"))
        XCTAssertFalse(Policy.canUpload(isConnected: true, capabilityURL: ""))
        XCTAssertFalse(Policy.canUpload(isConnected: false, capabilityURL: "https://x"))
        XCTAssertFalse(Policy.canUpload(isConnected: true, capabilityURL: nil))
    }

    func testTwoStepGateChargesOnlyOnConfirmExactlyOnce() {
        var gate = SnapshotPreviewUploadGate()
        XCTAssertFalse(gate.confirm())
        let gen = gate.beginQuote()
        XCTAssertNotNil(gen)
        XCTAssertNil(gate.beginQuote())
        XCTAssertTrue(gate.canDismiss)
        XCTAssertTrue(gate.quoteSucceeded(generation: gen!, fee: 10))
        XCTAssertEqual(Policy.feeText(state: gate.state), "Fee: L$10")
        XCTAssertEqual(Policy.primaryButtonTitle(state: gate.state),
                       "Confirm Upload (L$10)")
        XCTAssertTrue(gate.confirm())
        XCTAssertFalse(gate.confirm())
        XCTAssertFalse(gate.canDismiss)
        XCTAssertFalse(gate.invalidate())
        XCTAssertTrue(gate.uploadSucceeded(assetID: "abc123"))
        XCTAssertEqual(Policy.feeText(state: gate.state), "Paid: L$10")
    }

    func testInvalidationAndStaleQuoteRefusal() {
        var gate = SnapshotPreviewUploadGate()
        let gen = gate.beginQuote()!
        XCTAssertTrue(gate.invalidate())
        XCTAssertEqual(gate.state, .idle)
        XCTAssertFalse(gate.quoteSucceeded(generation: gen, fee: 10))
        XCTAssertFalse(gate.confirm())
        let gen2 = gate.beginQuote()!
        XCTAssertTrue(gate.quoteFailed(generation: gen2, message: "",
                                       unknownError: "Unknown error"))
        XCTAssertEqual(gate.state, .failed(message: "Unknown error"))
        XCTAssertTrue(gate.invalidate())
        XCTAssertEqual(Policy.feeText(state: gate.state), "Fee: Quote on upload")
        XCTAssertEqual(Policy.primaryButtonTitle(state: gate.state), "Upload to SL")
    }

    func testFreeQuoteCopy() {
        var gate = SnapshotPreviewUploadGate()
        let gen = gate.beginQuote()!
        XCTAssertTrue(gate.quoteSucceeded(generation: gen, fee: 0))
        XCTAssertEqual(Policy.feeText(state: gate.state), "Fee: Free")
        XCTAssertEqual(Policy.primaryButtonTitle(state: gate.state),
                       "Confirm Upload (Free)")
    }
}
