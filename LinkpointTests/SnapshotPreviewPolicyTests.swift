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
                       ["Screen", "1080p", "1:1 Square", "Hi-Res 2K", "Custom"])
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

    func testCustomResolutionClampingAndAspectRatioLock() {
        XCTAssertEqual(Policy.clampCustomDimension(0), 32)
        XCTAssertEqual(Policy.clampCustomDimension(31), 32)
        XCTAssertEqual(Policy.clampCustomDimension(32), 32)
        XCTAssertEqual(Policy.clampCustomDimension(2560), 2560)
        XCTAssertEqual(Policy.clampCustomDimension(6016), 6016)
        XCTAssertEqual(Policy.clampCustomDimension(9999), 6016)

        XCTAssertEqual(
            Policy.customDimensions(width: 10, height: 9000),
            Policy.Dimensions(width: 32, height: 6016)
        )
        XCTAssertEqual(
            Policy.targetDimensions(
                sourceWidth: 1920,
                sourceHeight: 1080,
                resolution: .custom,
                customDimensions: Policy.Dimensions(width: 2560, height: 1440)
            ),
            Policy.Dimensions(width: 2560, height: 1440)
        )
        // Missing custom dimensions falls back to clamped source size.
        XCTAssertEqual(
            Policy.targetDimensions(
                sourceWidth: 1920,
                sourceHeight: 1080,
                resolution: .custom,
                customDimensions: nil
            ),
            Policy.Dimensions(width: 1920, height: 1080)
        )

        // Aspect lock math (16:9).
        let aspect16x9 = 16.0 / 9.0
        XCTAssertEqual(Policy.aspectLockedHeight(forWidth: 1920, aspectRatio: aspect16x9), 1080)
        XCTAssertEqual(Policy.aspectLockedWidth(forHeight: 1080, aspectRatio: aspect16x9), 1920)
        XCTAssertEqual(Policy.aspectLockedHeight(forWidth: 32, aspectRatio: 10.0), 32)
        XCTAssertEqual(Policy.aspectLockedWidth(forHeight: 6016, aspectRatio: 2.0), 6016)
        // Non-positive aspect ratio fails safely to clamped input.
        XCTAssertEqual(Policy.aspectLockedHeight(forWidth: 800, aspectRatio: 0), 800)
        XCTAssertEqual(Policy.aspectLockedWidth(forHeight: 600, aspectRatio: -1), 600)
    }

    func testCustomResolutionJ2kUploadDimensionsClampTo1024PowerOfTwo() {
        XCTAssertEqual(
            Policy.j2kUploadDimensions(
                sourceWidth: 1920,
                sourceHeight: 1080,
                resolution: .custom,
                customDimensions: Policy.Dimensions(width: 2560, height: 1440)
            ),
            Policy.Dimensions(width: 1024, height: 512)
        )
        XCTAssertEqual(
            Policy.j2kUploadDimensions(
                sourceWidth: 1920,
                sourceHeight: 1080,
                resolution: .custom,
                customDimensions: Policy.Dimensions(width: 6016, height: 3384)
            ),
            Policy.Dimensions(width: 1024, height: 512)
        )
        XCTAssertEqual(
            Policy.j2kUploadDimensions(
                sourceWidth: 1920,
                sourceHeight: 1080,
                resolution: .custom,
                customDimensions: Policy.Dimensions(width: 64, height: 64)
            ),
            Policy.Dimensions(width: 64, height: 64)
        )
    }

    func testJpegQualityClampingAndFileSizeFormatting() {
        XCTAssertEqual(Policy.clampJpegQuality(-10), 0)
        XCTAssertEqual(Policy.clampJpegQuality(0), 0)
        XCTAssertEqual(Policy.clampJpegQuality(75), 75)
        XCTAssertEqual(Policy.clampJpegQuality(100), 100)
        XCTAssertEqual(Policy.clampJpegQuality(150), 100)
        XCTAssertEqual(Policy.jpegCompressionFactor(quality: 0), 0.0, accuracy: 0.0001)
        XCTAssertEqual(Policy.jpegCompressionFactor(quality: 92), 0.92, accuracy: 0.0001)
        XCTAssertEqual(Policy.jpegCompressionFactor(quality: 100), 1.0, accuracy: 0.0001)

        XCTAssertEqual(Policy.formatEstimatedFileSize(byteCount: 0), "0 B")
        XCTAssertEqual(Policy.formatEstimatedFileSize(byteCount: 512), "512 B")
        XCTAssertEqual(Policy.formatEstimatedFileSize(byteCount: 1536), "1.5 KB")
        XCTAssertEqual(Policy.formatEstimatedFileSize(byteCount: 250 * 1024), "250 KB")
        XCTAssertEqual(Policy.formatEstimatedFileSize(byteCount: 2 * 1024 * 1024), "2.00 MB")
    }

    func testImageFilterPresetsCatalog() {
        XCTAssertEqual(
            Policy.ImageFilter.allCases.map(\.label),
            ["None", "Monochrome", "Noir", "Sepia", "Vibrant", "Warm", "Cool", "Vignette"]
        )
    }

    func testDestinationCatalogAndCapabilityGating() {
        XCTAssertEqual(
            Policy.Destination.allCases.map(\.label),
            ["Local Save", "Photo Album", "Profile Feed", "Postcard Email", "Share Sheet"]
        )

        let noCaps = Policy.CapabilityEndpoints()
        let fullCaps = Policy.CapabilityEndpoints(
            photoAlbumURL: "https://sim.example/cap/newfile",
            profileFeedURL: "https://sim.example/cap/profilefeed",
            sendPostcardURL: "https://sim.example/cap/postcard"
        )

        // Local Save and Share Sheet are always available, even offline.
        XCTAssertTrue(Policy.availability(for: .localSave, isConnected: false, capabilities: noCaps).isAvailable)
        XCTAssertTrue(Policy.availability(for: .shareSheet, isConnected: false, capabilities: noCaps).isAvailable)

        // Online destinations unavailable when disconnected.
        let offlinePhoto = Policy.availability(for: .photoAlbum, isConnected: false, capabilities: fullCaps)
        XCTAssertFalse(offlinePhoto.isAvailable)
        XCTAssertEqual(offlinePhoto.reason, Policy.unavailableMessage)

        let offlineFeed = Policy.availability(for: .profileFeed, isConnected: false, capabilities: fullCaps)
        XCTAssertFalse(offlineFeed.isAvailable)
        XCTAssertEqual(offlineFeed.reason, Policy.offlineDestinationMessage)

        let offlinePostcard = Policy.availability(for: .postcardEmail, isConnected: false, capabilities: fullCaps)
        XCTAssertFalse(offlinePostcard.isAvailable)
        XCTAssertEqual(offlinePostcard.reason, Policy.offlineDestinationMessage)

        // Connected without capabilities gives specific capability fallback reasons.
        let missingFeed = Policy.availability(for: .profileFeed, isConnected: true, capabilities: noCaps)
        XCTAssertFalse(missingFeed.isAvailable)
        XCTAssertEqual(missingFeed.reason, Policy.profileFeedUnavailableMessage)

        let missingPostcard = Policy.availability(for: .postcardEmail, isConnected: true, capabilities: noCaps)
        XCTAssertFalse(missingPostcard.isAvailable)
        XCTAssertEqual(missingPostcard.reason, Policy.postcardUnavailableMessage)

        // Connected with capabilities enables all online destinations.
        XCTAssertTrue(Policy.availability(for: .photoAlbum, isConnected: true, capabilities: fullCaps).isAvailable)
        XCTAssertTrue(Policy.availability(for: .profileFeed, isConnected: true, capabilities: fullCaps).isAvailable)
        XCTAssertTrue(Policy.availability(for: .postcardEmail, isConnected: true, capabilities: fullCaps).isAvailable)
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

    func testDestinationsAndFeeLabels() {
        XCTAssertEqual(
            Policy.Destination.allCases,
            [.localSave, .photoAlbum, .profileFeed, .postcardEmail, .shareSheet]
        )
        XCTAssertEqual(Policy.feeText(destination: .localSave, state: .idle), "Fee: Free (L$0)")
        XCTAssertEqual(Policy.feeText(destination: .shareSheet, state: .idle), "Fee: Free (L$0)")
        XCTAssertEqual(Policy.feeText(destination: .profileFeed, state: .idle), "Fee: L$0 (Free)")
        XCTAssertEqual(Policy.feeText(destination: .postcardEmail, state: .idle), "Fee: L$0 (Free)")
        XCTAssertEqual(Policy.feeText(destination: .photoAlbum, state: .idle), "Fee: Quote on upload")
        XCTAssertEqual(Policy.feeText(destination: .photoAlbum, state: .quoted(fee: 10, generation: 1)), "Fee: L$10")
    }

    func testCustomDimensionClampingAndThermalCaps() {
        XCTAssertEqual(Policy.clampCustomDimension(10), 32)
        XCTAssertEqual(Policy.clampCustomDimension(2560), 2560)
        XCTAssertEqual(Policy.clampCustomDimension(9999), 6016)
        XCTAssertEqual(Policy.clampCustomDimension(3000, maxDimension: 2048), 2048)

        XCTAssertEqual(Policy.maxOffscreenDimension(thermalLevel: .nominal, isLowPowerMode: false), 4096)
        XCTAssertEqual(Policy.maxOffscreenDimension(thermalLevel: .fair, isLowPowerMode: false), 4096)
        XCTAssertEqual(Policy.maxOffscreenDimension(thermalLevel: .serious, isLowPowerMode: false), 2048)
        XCTAssertEqual(Policy.maxOffscreenDimension(thermalLevel: .nominal, isLowPowerMode: true), 2048)
        XCTAssertEqual(Policy.maxOffscreenDimension(thermalLevel: .critical, isLowPowerMode: false), 1024)
        XCTAssertEqual(Policy.maxOffscreenDimension(thermalLevel: .nominal, isLowPowerMode: false, lowMemory: true), 1024)
    }

    func testAspectRatioLockMath() {
        let lockedFromWidth = Policy.aspectLockedDimensions(
            forWidth: 1600,
            aspectRatio: 16.0 / 9.0
        )
        XCTAssertEqual(lockedFromWidth.width, 1600)
        XCTAssertEqual(lockedFromWidth.height, 900)

        let lockedFromHeight = Policy.aspectLockedDimensions(
            forHeight: 1080,
            aspectRatio: 16.0 / 9.0
        )
        XCTAssertEqual(lockedFromHeight.width, 1920)
        XCTAssertEqual(lockedFromHeight.height, 1080)

        // Clamped when exceeding max dimension while preserving bounds.
        let capped = Policy.aspectLockedDimensions(
            forWidth: 4096,
            aspectRatio: 16.0 / 9.0,
            maxDimension: 2048
        )
        XCTAssertEqual(capped.width, 2048)
        XCTAssertEqual(capped.height, 1152)
    }

    func testCaptureVisibilityOptionsAndPureOffscreenEligibility() {
        let clean3D = Policy.CaptureVisibilityOptions()
        XCTAssertFalse(clean3D.includeInterfaceUI)
        XCTAssertFalse(clean3D.includeHuds)
        XCTAssertTrue(clean3D.includeNameTags)
        XCTAssertTrue(clean3D.canUsePureOffscreenCapture)

        let withHudsOnly = Policy.CaptureVisibilityOptions(
            includeInterfaceUI: false,
            includeHuds: true,
            includeNameTags: false
        )
        XCTAssertTrue(withHudsOnly.canUsePureOffscreenCapture)

        let withUI = Policy.CaptureVisibilityOptions(
            includeInterfaceUI: true,
            includeHuds: false,
            includeNameTags: false
        )
        XCTAssertFalse(withUI.canUsePureOffscreenCapture)

        let legacyHide = Policy.CaptureVisibilityOptions(hideHudBeforeCapture: true)
        XCTAssertFalse(legacyHide.includeInterfaceUI)
        XCTAssertFalse(legacyHide.includeHuds)
        XCTAssertFalse(legacyHide.includeNameTags)
        let legacyKeep = Policy.CaptureVisibilityOptions(hideHudBeforeCapture: false)
        XCTAssertTrue(legacyKeep.includeInterfaceUI)
        XCTAssertTrue(legacyKeep.includeHuds)
        XCTAssertTrue(legacyKeep.includeNameTags)
    }

    func testProfileFeedLocationAndCaptionPolicies() {
        let loc = Policy.ProfileFeedLocation(
            regionName: "Ahern",
            parcelName: "Welcome Area",
            x: 128,
            y: 64,
            z: 24
        )
        XCTAssertEqual(loc.displayText, "Welcome Area — Ahern (128, 64, 24)")
        XCTAssertEqual(loc.slurl, "https://maps.secondlife.com/secondlife/Ahern/128/64/24")

        XCTAssertTrue(Policy.canPostToProfileFeed(isConnected: true, webProfileCapabilityURL: "https://my.secondlife.com/api"))
        XCTAssertFalse(Policy.canPostToProfileFeed(isConnected: false, webProfileCapabilityURL: "https://my.secondlife.com/api"))
        XCTAssertFalse(Policy.canPostToProfileFeed(isConnected: true, webProfileCapabilityURL: "  "))
        XCTAssertFalse(Policy.canPostToProfileFeed(isConnected: true, webProfileCapabilityURL: nil))

        let raw = "  Hello world  \n"
        XCTAssertEqual(Policy.cleanProfileFeedCaption(raw), "Hello world")
        let overlong = String(repeating: "a", count: Policy.maxProfileFeedCaptionLength + 50)
        XCTAssertEqual(Policy.cleanProfileFeedCaption(overlong).count, Policy.maxProfileFeedCaptionLength)
    }
}
