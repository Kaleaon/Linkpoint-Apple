// Unit tests for Phototools Snapshot Capture Logic, LLSD upload codec,
// JP2->J2C codestream extraction, and SnapshotPreviewState two-step state
// machine (parity with Linkpoint-Android PR #301).

import Foundation
import XCTest

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SnapshotCaptureLogicTests: XCTestCase {
    // MARK: - Framing Geometry (Crop & Fit)

    func testComputeTargetDimensionsForAllPresets() {
        XCTAssertEqual(
            SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: 1179,
                sourceHeight: 2556,
                resolution: .screen
            ),
            SnapshotPreviewPolicy.Dimensions(width: 1179, height: 2556)
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: 1179,
                sourceHeight: 2556,
                resolution: .hd1080p
            ),
            SnapshotPreviewPolicy.Dimensions(width: 1920, height: 1080)
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: 1179,
                sourceHeight: 2556,
                resolution: .square1080
            ),
            SnapshotPreviewPolicy.Dimensions(width: 1080, height: 1080)
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: 1179,
                sourceHeight: 2556,
                resolution: .hiRes2K
            ),
            SnapshotPreviewPolicy.Dimensions(width: 2048, height: 2048)
        )
        // Non-positive screen dimensions clamp safely to 1x1.
        XCTAssertEqual(
            SnapshotCaptureLogic.computeTargetDimensions(
                sourceWidth: 0,
                sourceHeight: -10,
                resolution: .screen
            ),
            SnapshotPreviewPolicy.Dimensions(width: 1, height: 1)
        )
    }

    func testComputeCenterCropRectAspectPreserving() {
        // 16:9 landscape cropped to 1:1 square -> centered 1080x1080.
        XCTAssertEqual(
            SnapshotCaptureLogic.computeCenterCropRect(
                sourceWidth: 1920,
                sourceHeight: 1080,
                targetWidth: 1080,
                targetHeight: 1080
            ),
            SnapshotPreviewPolicy.Rect(left: 420, top: 0, width: 1080, height: 1080)
        )
        // Portrait 1080x2400 cropped to 16:9 -> centered 1080x608.
        XCTAssertEqual(
            SnapshotCaptureLogic.computeCenterCropRect(
                sourceWidth: 1080,
                sourceHeight: 2400,
                targetWidth: 1920,
                targetHeight: 1080
            ),
            SnapshotPreviewPolicy.Rect(left: 0, top: 896, width: 1080, height: 608)
        )
        // Equal aspect ratio returns full source bounds.
        XCTAssertEqual(
            SnapshotCaptureLogic.computeCenterCropRect(
                sourceWidth: 1920,
                sourceHeight: 1080,
                targetWidth: 1280,
                targetHeight: 720
            ),
            SnapshotPreviewPolicy.Rect(left: 0, top: 0, width: 1920, height: 1080)
        )
        // Non-positive input fails closed with nil.
        XCTAssertNil(
            SnapshotCaptureLogic.computeCenterCropRect(
                sourceWidth: 0,
                sourceHeight: 1080,
                targetWidth: 1080,
                targetHeight: 1080
            )
        )
        XCTAssertNil(
            SnapshotCaptureLogic.computeCenterCropRect(
                sourceWidth: 1920,
                sourceHeight: 1080,
                targetWidth: -1,
                targetHeight: 1080
            )
        )
    }

    func testComputeFitPlacementLetterboxAndPillarbox() {
        // Portrait 1080x2400 fitted inside 1920x1080 -> pillarboxed 486x1080 at x=717.
        XCTAssertEqual(
            SnapshotCaptureLogic.computeFitPlacement(
                sourceWidth: 1080,
                sourceHeight: 2400,
                targetWidth: 1920,
                targetHeight: 1080
            ),
            SnapshotPreviewPolicy.Rect(left: 717, top: 0, width: 486, height: 1080)
        )
        // Landscape 1920x1080 fitted inside 1080x1080 -> letterboxed 1080x608 at y=236.
        XCTAssertEqual(
            SnapshotCaptureLogic.computeFitPlacement(
                sourceWidth: 1920,
                sourceHeight: 1080,
                targetWidth: 1080,
                targetHeight: 1080
            ),
            SnapshotPreviewPolicy.Rect(left: 0, top: 236, width: 1080, height: 608)
        )
        // Non-positive input returns nil.
        XCTAssertNil(
            SnapshotCaptureLogic.computeFitPlacement(
                sourceWidth: 1920,
                sourceHeight: 0,
                targetWidth: 1080,
                targetHeight: 1080
            )
        )
    }

    // MARK: - Power-of-Two Upload Sizing (<= 1024x1024)

    func testComputeUploadDimensionsPowerOfTwoAndClamped() {
        XCTAssertEqual(
            SnapshotCaptureLogic.computeUploadDimensions(
                sourceWidth: 1920,
                sourceHeight: 1080,
                resolution: .hd1080p
            ),
            SnapshotPreviewPolicy.Dimensions(width: 1024, height: 512)
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.computeUploadDimensions(
                sourceWidth: 1920,
                sourceHeight: 1080,
                resolution: .square1080
            ),
            SnapshotPreviewPolicy.Dimensions(width: 1024, height: 1024)
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.computeUploadDimensions(
                sourceWidth: 1920,
                sourceHeight: 1080,
                resolution: .hiRes2K
            ),
            SnapshotPreviewPolicy.Dimensions(width: 1024, height: 1024)
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.computeUploadDimensions(
                sourceWidth: 1080,
                sourceHeight: 2400,
                resolution: .screen
            ),
            SnapshotPreviewPolicy.Dimensions(width: 512, height: 1024)
        )
        // Ties resolve toward the lower power of two.
        XCTAssertEqual(SnapshotCaptureLogic.nearestPowerOfTwoClamped(768), 512)
        XCTAssertEqual(SnapshotCaptureLogic.nearestPowerOfTwoClamped(769), 1024)
        XCTAssertEqual(SnapshotCaptureLogic.nearestPowerOfTwoClamped(1), 4)
        XCTAssertEqual(SnapshotCaptureLogic.nearestPowerOfTwoClamped(4096), 1024)
    }

    // MARK: - Name & Description Clamping + Timestamped Defaults

    func testNameAndDescriptionClampingAndDefaults() {
        let longName = String(repeating: "A", count: 80)
        XCTAssertEqual(SnapshotCaptureLogic.clampName(longName).count, 63)

        let longDesc = String(repeating: "B", count: 160)
        XCTAssertEqual(SnapshotCaptureLogic.clampDescription(longDesc).count, 127)

        // Grapheme safety: emoji are not split mid-scalar.
        let emojiName = String(repeating: "📸", count: 70)
        let clampedEmoji = SnapshotCaptureLogic.clampName(emojiName)
        XCTAssertEqual(clampedEmoji.count, 63)
        XCTAssertTrue(clampedEmoji.allSatisfy { $0 == "📸" })

        let utc = TimeZone(secondsFromGMT: 0)!
        let epoch = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(
            SnapshotCaptureLogic.defaultSnapshotName(now: epoch, timeZone: utc),
            "Linkpoint Snapshot 19700101_000000"
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.resolvedUploadName("   \n ", now: epoch, timeZone: utc),
            "Linkpoint Snapshot 19700101_000000"
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.resolvedUploadName("  Harbor Sunset  ", now: epoch, timeZone: utc),
            "Harbor Sunset"
        )
        XCTAssertEqual(
            SnapshotCaptureLogic.resolvedUploadDescription("  Taken at dusk  "),
            "Taken at dusk"
        )
    }

    // MARK: - JP2 -> J2C Codestream Extraction

    func testExtractJ2kCodestreamFromRawAndJp2Box() {
        let rawJ2c = Data([0xFF, 0x4F, 0xFF, 0x51, 0x00, 0x2F, 0x01, 0x02])
        XCTAssertEqual(SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: rawJ2c), rawJ2c)
        XCTAssertTrue(SnapshotCaptureLogic.isValidJ2kPayload(bytes: rawJ2c, width: 1024, height: 512))

        // Build a minimal JP2 container: 12-byte signature box + jp2c box wrapping rawJ2c.
        var jp2 = Data([
            0x00, 0x00, 0x00, 0x0C, // length = 12
            0x6A, 0x50, 0x20, 0x20, // 'jP  '
            0x0D, 0x0A, 0x87, 0x0A, // signature payload
        ])
        let jp2cLen = UInt32(8 + rawJ2c.count)
        jp2.append(contentsOf: [
            UInt8((jp2cLen >> 24) & 0xFF),
            UInt8((jp2cLen >> 16) & 0xFF),
            UInt8((jp2cLen >> 8) & 0xFF),
            UInt8(jp2cLen & 0xFF),
            0x6A, 0x70, 0x32, 0x63, // 'jp2c'
        ])
        jp2.append(rawJ2c)

        XCTAssertEqual(SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: jp2), rawJ2c)

        // Reject JPEG/PNG bytes.
        XCTAssertNil(SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: Data([0xFF, 0xD8, 0xFF, 0xE0])))
        XCTAssertNil(SnapshotCaptureLogic.extractJ2kCodestream(fromJp2: Data([0x89, 0x50, 0x4E, 0x47])))
    }

    // MARK: - LLSD XML Quote & Confirm Codec

    func testLlsdQuoteRequestTargetsPhotoAlbumAndEscapesXml() {
        let folderId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let req = SnapshotCaptureLogic.makePhotoAlbumQuoteRequest(
            name: "Sun & <Sea>",
            description: "Quote \"test\" 'ok'"
        )
        XCTAssertEqual(req.typeDefaultFolder, 15)
        XCTAssertEqual(req.inventoryType, "snapshot")
        XCTAssertEqual(req.assetType, "texture")

        let xmlData = SnapshotLlsdCodec.encodeQuoteRequest(folderId: folderId, request: req)
        let xml = String(decoding: xmlData, as: UTF8.self)
        XCTAssertTrue(xml.contains("<key>asset_type</key><string>texture</string>"))
        XCTAssertTrue(xml.contains("<key>inventory_type</key><string>snapshot</string>"))
        XCTAssertTrue(xml.contains("<key>folder_id</key><uuid>11111111-2222-3333-4444-555555555555</uuid>"))
        XCTAssertTrue(xml.contains("<key>next_owner_mask</key><integer>581632</integer>"))
        XCTAssertTrue(xml.contains("Sun &amp; &lt;Sea&gt;"))
        XCTAssertTrue(xml.contains("Quote &quot;test&quot; &apos;ok&apos;"))
    }

    func testLlsdQuoteAndConfirmResponseParsing() {
        let quoteXml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>state</key><string>upload</string>
            <key>uploader</key><string>https://sim.secondlife.com/cap/upload-123</string>
            <key>upload_price</key><integer>10</integer>
        </map></llsd>
        """.utf8)
        let quoteResult = SnapshotLlsdCodec.parseQuoteResponse(quoteXml)
        XCTAssertEqual(
            quoteResult,
            .success(
                SnapshotQuoteServerResponse(
                    uploaderURL: URL(string: "https://sim.secondlife.com/cap/upload-123")!,
                    uploadPrice: 10
                )
            )
        )

        let confirmXml = Data("""
        <llsd><map>
            <key>state</key><string>complete</string>
            <key>new_asset</key><uuid>aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee</uuid>
            <key>new_inventory_item</key><uuid>ffffffff-1111-2222-3333-444444444444</uuid>
        </map></llsd>
        """.utf8)
        let confirmResult = SnapshotLlsdCodec.parseConfirmResponse(confirmXml)
        XCTAssertEqual(
            confirmResult,
            .success(
                SnapshotConfirmServerResponse(
                    assetID: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee",
                    inventoryItemID: "ffffffff-1111-2222-3333-444444444444"
                )
            )
        )

        let errorXml = Data("""
        <llsd><map>
            <key>state</key><string>error</string>
            <key>message</key><string>Insufficient funds</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            SnapshotLlsdCodec.parseQuoteResponse(errorXml),
            .failure(.serverError("Insufficient funds"))
        )
    }

    // MARK: - Two-Step State Machine & Stale Quote Invalidation

    func testTwoStepQuoteConfirmFlowChargesOnlyOnExplicitSecondTap() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile",
            now: now,
            timeZone: utc
        )

        XCTAssertTrue(state.canUpload)
        XCTAssertTrue(state.canDismiss)
        XCTAssertNil(state.inlineNotice)
        XCTAssertEqual(state.feeText, "Fee: Quote on upload")
        XCTAssertEqual(state.primaryButtonTitle, "Upload to SL")
        // Cannot confirm before a quote exists.
        XCTAssertNil(state.confirmUpload())

        // Step 1: begin quote.
        let gen = state.beginQuote()
        XCTAssertNotNil(gen)
        XCTAssertTrue(state.isBusy)
        XCTAssertTrue(state.canDismiss) // Dismiss allowed while quoting.
        XCTAssertNil(state.beginQuote()) // Re-entrant quote blocked.

        let quote = SnapshotUploadQuote(
            uploaderURL: URL(string: "https://sim.secondlife.com/cap/uploader-1")!,
            fee: 10,
            generation: gen!,
            payloadDimensions: .init(width: 1024, height: 512),
            payloadByteCount: 42_000
        )
        XCTAssertTrue(state.completeQuote(generation: gen!, quote: quote))
        XCTAssertTrue(state.hasActiveQuote)
        XCTAssertEqual(state.feeText, "Fee: L$10")
        XCTAssertEqual(state.primaryButtonTitle, "Confirm Upload (L$10)")

        // Step 2: explicit second-tap confirm fires exactly once.
        let confirmed = state.confirmUpload()
        XCTAssertEqual(confirmed, quote)
        XCTAssertNil(state.confirmUpload()) // Second confirm refused.
        XCTAssertFalse(state.canDismiss) // Dismiss blocked only while uploading.
        XCTAssertEqual(state.primaryButtonTitle, "Uploading snapshot to Photo Album…")

        // Complete upload.
        XCTAssertTrue(state.completeUpload(assetID: "asset-uuid-1"))
        XCTAssertTrue(state.canDismiss)
        XCTAssertNil(state.pendingQuote)
        XCTAssertEqual(state.feeText, "Paid: L$10")
    }

    func testStaleQuoteInvalidatedOnEditPresetFramingFormatAndRetake() {
        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile"
        )

        func establishQuote() -> Int {
            let g = state.beginQuote()!
            let q = SnapshotUploadQuote(
                uploaderURL: URL(string: "https://sim.secondlife.com/cap/uploader-\(g)")!,
                fee: 10,
                generation: g,
                payloadDimensions: state.uploadDimensions,
                payloadByteCount: 10_000
            )
            XCTAssertTrue(state.completeQuote(generation: g, quote: q))
            return g
        }

        // 1. Name edit invalidates quote & clamps to 63 chars.
        _ = establishQuote()
        state.updateName(String(repeating: "X", count: 80))
        XCTAssertEqual(state.name.count, 63)
        XCTAssertFalse(state.hasActiveQuote)
        XCTAssertNil(state.pendingQuote)
        XCTAssertEqual(state.primaryButtonTitle, "Upload to SL")

        // 2. Description edit invalidates quote & clamps to 127 chars.
        _ = establishQuote()
        state.updateDescription(String(repeating: "Y", count: 150))
        XCTAssertEqual(state.description.count, 127)
        XCTAssertFalse(state.hasActiveQuote)

        // 3. Resolution preset change invalidates quote.
        _ = establishQuote()
        state.selectResolution(.square1080)
        XCTAssertFalse(state.hasActiveQuote)
        XCTAssertEqual(state.uploadDimensions, .init(width: 1024, height: 1024))

        // 4. Framing mode toggle invalidates quote.
        _ = establishQuote()
        state.selectFramingMode(.fit)
        XCTAssertFalse(state.hasActiveQuote)

        // 5. Local format toggle invalidates quote.
        _ = establishQuote()
        state.selectLocalFormat(.png)
        XCTAssertFalse(state.hasActiveQuote)

        // 6. Retake invalidates quote & updates source dimensions.
        _ = establishQuote()
        state.applyRetake(newSourceDimensions: .init(width: 1080, height: 2400))
        XCTAssertFalse(state.hasActiveQuote)
        XCTAssertEqual(state.sourceDimensions, .init(width: 1080, height: 2400))

        // 7. Late quote response from an invalidated generation is refused.
        let staleGen = state.beginQuote()!
        state.updateName("Edited mid-quote")
        let staleQuote = SnapshotUploadQuote(
            uploaderURL: URL(string: "https://sim.secondlife.com/cap/stale")!,
            fee: 10,
            generation: staleGen,
            payloadDimensions: .init(width: 1024, height: 1024),
            payloadByteCount: 5_000
        )
        XCTAssertFalse(state.completeQuote(generation: staleGen, quote: staleQuote))
        XCTAssertFalse(state.hasActiveQuote)
        XCTAssertNil(state.confirmUpload())
    }

    func testDisconnectAndMissingCapabilityResetStateCleanly() {
        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile"
        )
        let gen = state.beginQuote()!
        let quote = SnapshotUploadQuote(
            uploaderURL: URL(string: "https://sim.secondlife.com/cap/uploader")!,
            fee: 10,
            generation: gen,
            payloadDimensions: .init(width: 1024, height: 512),
            payloadByteCount: 12_345
        )
        XCTAssertTrue(state.completeQuote(generation: gen, quote: quote))
        state.setLocalSaveStatus(.saved("Saved"))

        // Disconnect resets gate, quote, capability, and surfaces inline notice.
        state.resetForDisconnect()
        XCTAssertFalse(state.canUpload)
        XCTAssertFalse(state.hasActiveQuote)
        XCTAssertNil(state.pendingQuote)
        XCTAssertEqual(state.uploadGate.state, .idle)
        XCTAssertEqual(state.localSaveStatus, .idle)
        XCTAssertEqual(state.inlineNotice, SnapshotPreviewPolicy.unavailableMessage)
        XCTAssertNil(state.beginQuote())
        XCTAssertNil(state.confirmUpload())

        // Reconnect without capability stays disabled.
        state.updateConnection(isConnected: true, capabilityURL: nil)
        XCTAssertFalse(state.canUpload)
        XCTAssertEqual(state.inlineNotice, SnapshotPreviewPolicy.unavailableMessage)
    }

    func testNoOpEditMutatorsReturnFalseAndPreserveActiveQuote() {
        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile"
        )
        let maxName = String(repeating: "N", count: SnapshotCaptureLogic.maxNameLength)
        let maxDesc = String(repeating: "D", count: SnapshotCaptureLogic.maxDescriptionLength)
        state.updateName(maxName)
        state.updateDescription(maxDesc)

        let gen = state.beginQuote()!
        let quote = SnapshotUploadQuote(
            uploaderURL: URL(string: "https://sim.secondlife.com/cap/uploader-noop")!,
            fee: 10,
            generation: gen,
            payloadDimensions: state.uploadDimensions,
            payloadByteCount: 8_192
        )
        XCTAssertTrue(state.completeQuote(generation: gen, quote: quote))
        XCTAssertTrue(state.hasActiveQuote)

        // No-op taps and typing past max length return false and keep the quote intact.
        XCTAssertFalse(state.selectFramingMode(.crop))
        XCTAssertFalse(state.selectResolution(.screen))
        XCTAssertFalse(state.selectLocalFormat(.jpeg))
        XCTAssertFalse(state.updateName(maxName + "EXTRA"))
        XCTAssertFalse(state.updateDescription(maxDesc + "EXTRA"))
        XCTAssertTrue(state.hasActiveQuote)
        XCTAssertEqual(state.pendingQuote, quote)

        // An actual value change returns true and invalidates the pending quote.
        XCTAssertTrue(state.selectFramingMode(.fit))
        XCTAssertFalse(state.hasActiveQuote)
        XCTAssertNil(state.pendingQuote)
    }

    func testCustomDimensionsAspectLockAndUploadScaling() {
        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile",
            webProfileCapabilityURL: "https://my.secondlife.com/api/snapshots"
        )

        XCTAssertFalse(state.useCustomDimensions)
        XCTAssertTrue(state.lockAspectRatio)
        state.updateCustomWidth(2560)
        XCTAssertTrue(state.useCustomDimensions)
        XCTAssertEqual(state.targetDimensions, .init(width: 2560, height: 1440))
        // Second Life texture upload caps at 1024 power-of-two while local/offscreen keeps full 2560×1440.
        XCTAssertEqual(state.uploadDimensions, .init(width: 1024, height: 512))

        // Unlocking aspect ratio lets width and height change independently.
        state.setLockAspectRatio(false)
        state.updateCustomHeight(1000)
        XCTAssertEqual(state.targetDimensions, .init(width: 2560, height: 1000))

        // Thermal cap immediately clamps custom dimensions.
        state.updateMaxOffscreenDimension(2048)
        XCTAssertEqual(state.targetDimensions, .init(width: 2048, height: 1000))

        // Selecting a quick preset exits custom mode cleanly.
        state.selectResolution(.square1080)
        XCTAssertFalse(state.useCustomDimensions)
        XCTAssertEqual(state.targetDimensions, .init(width: 1080, height: 1080))
    }

    func testQuoteInvalidationOnDestinationCustomDimensionsVisibilityAndMetadata() {
        func makeQuotedState() -> SnapshotPreviewState {
            var state = SnapshotPreviewState(
                sourceDimensions: .init(width: 1920, height: 1080),
                isConnected: true,
                uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile",
                webProfileCapabilityURL: "https://my.secondlife.com/api/snapshots"
            )
            let gen = state.beginQuote()!
            let quote = SnapshotUploadQuote(
                uploaderURL: URL(string: "https://sim.secondlife.com/cap/uploader-ext")!,
                fee: 10,
                generation: gen,
                payloadDimensions: state.uploadDimensions,
                payloadByteCount: 16_384
            )
            XCTAssertTrue(state.completeQuote(generation: gen, quote: quote))
            XCTAssertTrue(state.hasActiveQuote)
            return state
        }

        // Changing destination invalidates pending Photo Album quote.
        var s1 = makeQuotedState()
        XCTAssertTrue(s1.selectDestination(.profileFeed))
        XCTAssertFalse(s1.hasActiveQuote)
        XCTAssertNil(s1.pendingQuote)

        // Changing custom width invalidates quote.
        var s2 = makeQuotedState()
        XCTAssertTrue(s2.updateCustomWidth(1600))
        XCTAssertFalse(s2.hasActiveQuote)

        // Changing aspect lock invalidates quote.
        var s3 = makeQuotedState()
        XCTAssertTrue(s3.setLockAspectRatio(false))
        XCTAssertFalse(s3.hasActiveQuote)

        // Changing each independent visibility toggle invalidates quote.
        var s4 = makeQuotedState()
        XCTAssertTrue(s4.setIncludeInterfaceUI(!s4.visibilityOptions.includeInterfaceUI))
        XCTAssertFalse(s4.hasActiveQuote)

        var s5 = makeQuotedState()
        XCTAssertTrue(s5.setIncludeHuds(!s5.visibilityOptions.includeHuds))
        XCTAssertFalse(s5.hasActiveQuote)

        var s6 = makeQuotedState()
        XCTAssertTrue(s6.setIncludeNameTags(!s6.visibilityOptions.includeNameTags))
        XCTAssertFalse(s6.hasActiveQuote)

        // Changing Profile Feed caption or include-location invalidates quote.
        var s7 = makeQuotedState()
        XCTAssertTrue(s7.updateProfileFeedCaption("Sunset at Ahern"))
        XCTAssertFalse(s7.hasActiveQuote)

        var s8 = makeQuotedState()
        XCTAssertTrue(s8.setIncludeLocationInProfileFeed(!s8.includeLocationInProfileFeed))
        XCTAssertFalse(s8.hasActiveQuote)
    }

    func testDestinationTransitionsAndProfileFeedAvailabilityNotices() {
        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile",
            webProfileCapabilityURL: nil,
            destination: .profileFeed
        )
        XCTAssertFalse(state.canPostToProfileFeed)
        XCTAssertEqual(state.inlineNotice, SnapshotPreviewPolicy.profileFeedUnavailableMessage)
        XCTAssertEqual(state.feeText, "Fee: L$0 (Free)")

        // Local Save and Photo Album remain unaffected when Web Profile is unavailable.
        XCTAssertTrue(state.canUpload)
        state.selectDestination(.localSave)
        XCTAssertEqual(state.feeText, "Fee: Free (L$0)")
        XCTAssertNil(state.inlineNotice)

        // Enabling Web Profile capability unlocks Profile Feed posting.
        state.updateConnection(
            isConnected: true,
            capabilityURL: "https://sim.secondlife.com/cap/newfile",
            webProfileCapabilityURL: "https://my.secondlife.com/api/snapshots"
        )
        state.selectDestination(.profileFeed)
        XCTAssertTrue(state.canPostToProfileFeed)
        XCTAssertNil(state.inlineNotice)

        // Disconnecting shows unavailable notice and blocks posting.
        state.updateConnection(isConnected: false, capabilityURL: nil, webProfileCapabilityURL: nil)
        XCTAssertFalse(state.canPostToProfileFeed)
        XCTAssertEqual(state.inlineNotice, SnapshotPreviewPolicy.offlineDestinationMessage)
    }

    func testRecordingConsentEvaluatorEnforcesOptOutAndNameTags() {
        // Opted-out non-self avatar renders as silhouette and hides name tag even when Name Tags toggle is on.
        XCTAssertEqual(
            SnapshotRecordingConsentEvaluator.avatarRenderDecision(
                recordingConsent: false,
                isSelf: false,
                isMuted: false
            ),
            .silhouette
        )
        XCTAssertFalse(
            SnapshotRecordingConsentEvaluator.shouldShowNameTagInCapture(
                includeNameTags: true,
                recordingConsent: false,
                isSelf: false
            )
        )

        // Consented or unknown avatar renders normally and honors includeNameTags.
        XCTAssertEqual(
            SnapshotRecordingConsentEvaluator.avatarRenderDecision(
                recordingConsent: true,
                isSelf: false,
                isMuted: false
            ),
            .full
        )
        XCTAssertTrue(
            SnapshotRecordingConsentEvaluator.shouldShowNameTagInCapture(
                includeNameTags: true,
                recordingConsent: true,
                isSelf: false
            )
        )
        XCTAssertFalse(
            SnapshotRecordingConsentEvaluator.shouldShowNameTagInCapture(
                includeNameTags: false,
                recordingConsent: true,
                isSelf: false
            )
        )

        // Self avatar renders normally even if self opted out.
        XCTAssertEqual(
            SnapshotRecordingConsentEvaluator.avatarRenderDecision(
                recordingConsent: false,
                isSelf: true,
                isMuted: false
            ),
            .full
        )
        XCTAssertTrue(
            SnapshotRecordingConsentEvaluator.shouldShowNameTagInCapture(
                includeNameTags: true,
                recordingConsent: false,
                isSelf: true
            )
        )

        // Muted avatar is always hidden.
        XCTAssertEqual(
            SnapshotRecordingConsentEvaluator.avatarRenderDecision(
                recordingConsent: true,
                isSelf: false,
                isMuted: true
            ),
            .hidden
        )
        XCTAssertFalse(
            SnapshotRecordingConsentEvaluator.shouldShowNameTagInCapture(
                includeNameTags: true,
                recordingConsent: true,
                isSelf: false,
                isMuted: true
            )
        )
    }

    func testProfileFeedCodecValidationEncodingAndResponseParsing() throws {
        // Capability resolution finds WebProfileURL / SnapshotConfig and ignores empty strings.
        XCTAssertNil(SnapshotProfileFeedCodec.resolveEndpointURL(from: [:]))
        XCTAssertEqual(
            SnapshotProfileFeedCodec.resolveEndpointURL(from: ["WebProfileURL": "https://my.secondlife.com/api/snapshots"]),
            "https://my.secondlife.com/api/snapshots"
        )

        let sampleJpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        let location = SnapshotPreviewPolicy.ProfileFeedLocation(
            regionName: "Ahern",
            parcelName: "Welcome Area",
            x: 128,
            y: 64,
            z: 24
        )

        // Rejects disconnected, missing session, non-HTTPS, and empty payload.
        XCTAssertEqual(
            SnapshotProfileFeedCodec.validateRequest(
                isConnected: false,
                endpointURLString: "https://my.secondlife.com/api/snapshots",
                imageData: sampleJpeg,
                format: .jpeg,
                caption: "",
                includeLocation: false,
                location: nil
            ),
            .failure(.notConnected)
        )
        XCTAssertEqual(
            SnapshotProfileFeedCodec.validateRequest(
                isConnected: true,
                endpointURLString: nil,
                imageData: sampleJpeg,
                format: .jpeg,
                caption: "",
                includeLocation: false,
                location: nil
            ),
            .failure(.missingWebProfileSession)
        )
        XCTAssertEqual(
            SnapshotProfileFeedCodec.validateRequest(
                isConnected: true,
                endpointURLString: "http://my.secondlife.com/api/snapshots",
                imageData: sampleJpeg,
                format: .jpeg,
                caption: "",
                includeLocation: false,
                location: nil
            ),
            .failure(.invalidEndpointURL)
        )
        XCTAssertEqual(
            SnapshotProfileFeedCodec.validateRequest(
                isConnected: true,
                endpointURLString: "https://my.secondlife.com/api/snapshots",
                imageData: Data(),
                format: .png,
                caption: "",
                includeLocation: false,
                location: nil
            ),
            .failure(.emptyImagePayload)
        )

        let request = try SnapshotProfileFeedCodec.validateRequest(
            isConnected: true,
            endpointURLString: "https://my.secondlife.com/api/snapshots",
            imageData: sampleJpeg,
            format: .jpeg,
            caption: "  Evening view  ",
            includeLocation: true,
            location: location
        ).get()
        XCTAssertEqual(request.caption, "Evening view")
        XCTAssertEqual(request.location, location)

        let body = SnapshotProfileFeedCodec.encodeMultipartBody(
            request: request,
            boundary: "Boundary-Test-123"
        )
        let bodyText = String(decoding: body, as: UTF8.self)
        XCTAssertTrue(bodyText.contains("name=\"caption\""))
        XCTAssertTrue(bodyText.contains("Evening view"))
        XCTAssertTrue(bodyText.contains("name=\"include_location\""))
        XCTAssertTrue(bodyText.contains("https://maps.secondlife.com/secondlife/Ahern/128/64/24"))
        XCTAssertTrue(bodyText.contains("filename=\"snapshot.jpg\""))

        // Response parsing handles 200 JSON, 401 auth failure, and 500 server error.
        let okJson = Data(#"{"id":"post-42","url":"https://my.secondlife.com/posts/42","message":"Posted!"}"#.utf8)
        let parsed = try SnapshotProfileFeedCodec.parseResponse(statusCode: 200, data: okJson).get()
        XCTAssertEqual(parsed.postID, "post-42")
        XCTAssertEqual(parsed.feedURL?.absoluteString, "https://my.secondlife.com/posts/42")
        XCTAssertFalse(parsed.message.isEmpty)

        XCTAssertEqual(
            SnapshotProfileFeedCodec.parseResponse(statusCode: 401, data: Data()),
            .failure(.authenticationRequired)
        )
        XCTAssertEqual(
            SnapshotProfileFeedCodec.parseResponse(statusCode: 500, data: Data()),
            .failure(.httpStatus(500))
        )
    }

    func testShouldRenderOffscreenRouting() {
        let clean3D = SnapshotPreviewPolicy.CaptureVisibilityOptions()
        XCTAssertTrue(
            SnapshotCaptureLogic.shouldRenderOffscreen(
                sourceDimensions: .init(width: 1179, height: 2556),
                targetDimensions: .init(width: 2560, height: 1440),
                visibilityOptions: clean3D
            )
        )
        XCTAssertFalse(
            SnapshotCaptureLogic.shouldRenderOffscreen(
                sourceDimensions: .init(width: 1920, height: 1080),
                targetDimensions: .init(width: 1920, height: 1080),
                visibilityOptions: clean3D
            )
        )
        let withUI = SnapshotPreviewPolicy.CaptureVisibilityOptions(
            includeInterfaceUI: true,
            includeHuds: false,
            includeNameTags: false
        )
        XCTAssertFalse(
            SnapshotCaptureLogic.shouldRenderOffscreen(
                sourceDimensions: .init(width: 1179, height: 2556),
                targetDimensions: .init(width: 2560, height: 1440),
                visibilityOptions: withUI
            )
        )
    }

    // MARK: - Custom Resolution, Aspect Lock, JPEG Quality, Filters & Capture Options

    func testCustomResolutionAspectLockAndQuoteInvalidation() {
        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile"
        )
        XCTAssertEqual(state.customWidth, 1920)
        XCTAssertEqual(state.customHeight, 1080)
        XCTAssertTrue(state.constrainProportions)

        func establishQuote() {
            let g = state.beginQuote()!
            let q = SnapshotUploadQuote(
                uploaderURL: URL(string: "https://sim.secondlife.com/cap/u-\(g)")!,
                fee: 10,
                generation: g,
                payloadDimensions: state.uploadDimensions,
                payloadByteCount: 10_000
            )
            XCTAssertTrue(state.completeQuote(generation: g, quote: q))
        }

        // Switch to Custom and edit width with Constrain Proportions enabled.
        XCTAssertTrue(state.selectResolution(.custom))
        establishQuote()
        XCTAssertTrue(state.updateCustomWidth(2560))
        XCTAssertEqual(state.customWidth, 2560)
        XCTAssertEqual(state.customHeight, 1440)
        XCTAssertEqual(state.targetDimensions, .init(width: 2560, height: 1440))
        XCTAssertEqual(state.uploadDimensions, .init(width: 1024, height: 512))
        XCTAssertFalse(state.hasActiveQuote)

        // Disable Constrain Proportions -> invalidates quote and allows independent height edit.
        establishQuote()
        XCTAssertTrue(state.setConstrainProportions(false))
        XCTAssertFalse(state.hasActiveQuote)

        establishQuote()
        XCTAssertTrue(state.updateCustomHeight(900))
        XCTAssertEqual(state.customWidth, 2560)
        XCTAssertEqual(state.customHeight, 900)
        XCTAssertFalse(state.hasActiveQuote)

        // Clamps out-of-range values to [32, 6016].
        XCTAssertTrue(state.updateCustomWidth(99999))
        XCTAssertEqual(state.customWidth, 6016)
        XCTAssertTrue(state.updateCustomHeight(5))
        XCTAssertEqual(state.customHeight, 32)

        // Filter preset change invalidates active quote; no-op filter preserves it.
        establishQuote()
        XCTAssertFalse(state.selectFilter(.none))
        XCTAssertTrue(state.hasActiveQuote)
        XCTAssertTrue(state.selectFilter(.noir))
        XCTAssertEqual(state.selectedFilter, .noir)
        XCTAssertFalse(state.hasActiveQuote)
    }

    func testJpegQualityEstimatedSizeAndSplitCaptureOptions() {
        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            uploadCapabilityURL: "https://sim.secondlife.com/cap/newfile"
        )
        XCTAssertEqual(state.jpegQuality, 92)
        XCTAssertEqual(state.jpegCompressionFactor, 0.92, accuracy: 0.0001)
        XCTAssertEqual(state.estimatedFileSizeText, SnapshotPreviewPolicy.calculatingSizeText)

        XCTAssertTrue(state.updateJpegQuality(75))
        XCTAssertEqual(state.jpegQuality, 75)
        XCTAssertFalse(state.updateJpegQuality(75))
        XCTAssertTrue(state.updateJpegQuality(200))
        XCTAssertEqual(state.jpegQuality, 100)
        XCTAssertTrue(state.updateJpegQuality(-5))
        XCTAssertEqual(state.jpegQuality, 0)

        state.setEstimatedFileSizeBytes(128 * 1024)
        XCTAssertEqual(state.estimatedFileSizeText, "128 KB")
        state.setEstimatedFileSizeBytes(nil)
        XCTAssertEqual(state.estimatedFileSizeText, SnapshotPreviewPolicy.calculatingSizeText)

        // Split capture visibility & refresh toggles.
        XCTAssertFalse(state.hideHudBeforeCapture)
        XCTAssertFalse(state.hideInterfaceBeforeCapture)
        XCTAssertTrue(state.freezeFrame)
        XCTAssertFalse(state.autoRefresh)

        state.setHideHudBeforeCapture(true)
        state.setHideInterfaceBeforeCapture(true)
        state.setFreezeFrame(false)
        state.setAutoRefresh(true)
        XCTAssertTrue(state.hideHudBeforeCapture)
        XCTAssertTrue(state.hideInterfaceBeforeCapture)
        XCTAssertFalse(state.freezeFrame)
        XCTAssertTrue(state.autoRefresh)
    }

    func testMultiDestinationGatingAndPostcardEmailValidation() {
        XCTAssertTrue(SnapshotCaptureLogic.isValidEmail("resident@example.com"))
        XCTAssertTrue(SnapshotCaptureLogic.isValidEmail("  user.name+sl@sub.domain.org "))
        XCTAssertFalse(SnapshotCaptureLogic.isValidEmail(""))
        XCTAssertFalse(SnapshotCaptureLogic.isValidEmail("not-an-email"))
        XCTAssertFalse(SnapshotCaptureLogic.isValidEmail("user@localhost"))
        XCTAssertFalse(SnapshotCaptureLogic.isValidEmail("user @example.com"))

        var state = SnapshotPreviewState(
            sourceDimensions: .init(width: 1920, height: 1080),
            isConnected: true,
            capabilities: .init(
                photoAlbumURL: "https://sim.secondlife.com/cap/newfile",
                profileFeedURL: nil,
                sendPostcardURL: "https://sim.secondlife.com/cap/postcard"
            )
        )

        // Profile Feed unavailable when region omits capability.
        state.selectDestination(.profileFeed)
        XCTAssertFalse(state.canPostToProfileFeed)
        XCTAssertEqual(state.inlineNotice, SnapshotPreviewPolicy.profileFeedUnavailableMessage)

        // Postcard Email available when capability present, but requires valid email.
        state.selectDestination(.postcardEmail)
        XCTAssertTrue(state.canSendPostcard)
        XCTAssertNil(state.inlineNotice)
        XCTAssertFalse(state.canSubmitPostcard)
        state.updatePostcardRecipientEmail("friend@example.com")
        state.updatePostcardSubject("Greetings from SL")
        state.updatePostcardMessage("Wish you were here!")
        XCTAssertTrue(state.canSubmitPostcard)

        // Disconnect clears all capabilities and disables online destinations.
        state.resetForDisconnect()
        XCTAssertFalse(state.canUpload)
        XCTAssertFalse(state.canPostToProfileFeed)
        XCTAssertFalse(state.canSendPostcard)
        XCTAssertFalse(state.canSubmitPostcard)
        XCTAssertEqual(state.inlineNotice, SnapshotPreviewPolicy.offlineDestinationMessage)
    }

    // MARK: - Profile Feed & SendPostcard LLSD Codecs

    func testProfileFeedLlsdEncodeAndParse() {
        let sampleJpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let reqData = SnapshotLlsdCodec.encodeProfileFeedRequest(
            caption: "Sunset & <Harbor>",
            description: "Ahern",
            imageFormat: .jpeg,
            imageBytes: sampleJpeg
        )
        let reqXml = String(decoding: reqData, as: UTF8.self)
        XCTAssertTrue(reqXml.contains("<key>caption</key><string>Sunset &amp; &lt;Harbor&gt;</string>"))
        XCTAssertTrue(reqXml.contains("<key>description</key><string>Ahern</string>"))
        XCTAssertTrue(reqXml.contains("<key>content_type</key><string>image/jpeg</string>"))

        let completeXml = Data("""
        <llsd><map>
            <key>state</key><string>complete</string>
            <key>post_id</key><string>feed-post-42</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            SnapshotLlsdCodec.parseProfileFeedResponse(completeXml),
            .success(SnapshotShareServerResponse(statusMessage: "Posted snapshot to Profile Feed.", referenceID: "feed-post-42"))
        )

        let errorXml = Data("""
        <llsd><map>
            <key>state</key><string>error</string>
            <key>message</key><string>Profile feed quota exceeded</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            SnapshotLlsdCodec.parseProfileFeedResponse(errorXml),
            .failure(.serverError("Profile feed quota exceeded"))
        )
    }

    func testSendPostcardLlsdEncodeAndParseDirectAndTwoStep() {
        let reqData = SnapshotLlsdCodec.encodeSendPostcardRequest(
            to: "friend@example.com",
            subject: "Hi <there>!",
            message: "Saw you at \"Ahern\"",
            senderName: "Alex Resident",
            position: (128, 128, 25)
        )
        let reqXml = String(decoding: reqData, as: UTF8.self)
        XCTAssertTrue(reqXml.contains("<key>to</key><string>friend@example.com</string>"))
        XCTAssertTrue(reqXml.contains("<key>subject</key><string>Hi &lt;there&gt;!</string>"))
        XCTAssertTrue(reqXml.contains("<key>msg</key><string>Saw you at &quot;Ahern&quot;</string>"))
        XCTAssertTrue(reqXml.contains("<key>name</key><string>Alex Resident</string>"))
        XCTAssertTrue(reqXml.contains("<key>pos-global</key><array><real>128.0</real><real>128.0</real><real>25.0</real></array>"))

        // Two-step uploader response (HTTPS allowed).
        let uploaderXml = Data("""
        <llsd><map>
            <key>state</key><string>upload</string>
            <key>uploader</key><string>https://sim.secondlife.com/cap/postcard-upload-1</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            SnapshotLlsdCodec.parseSendPostcardResponse(uploaderXml),
            .success(.requiresUpload(uploaderURL: URL(string: "https://sim.secondlife.com/cap/postcard-upload-1")!))
        )

        // Insecure HTTP uploader rejected by default.
        let insecureXml = Data("""
        <llsd><map>
            <key>state</key><string>upload</string>
            <key>uploader</key><string>http://evil.example.com/cap/postcard</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            SnapshotLlsdCodec.parseSendPostcardResponse(insecureXml),
            .failure(.invalidUploaderURL)
        )

        // Direct completion response.
        let directXml = Data("""
        <llsd><map>
            <key>state</key><string>complete</string>
            <key>message</key><string>Postcard queued</string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            SnapshotLlsdCodec.parseSendPostcardResponse(directXml),
            .success(.completed(SnapshotShareServerResponse(statusMessage: "Postcard queued", referenceID: nil)))
        )
    }

    #if !canImport(LinkpointCore)

        // MARK: - Background Snapshot Disk I/O & Share Cleanup

        func testOffMainActorSnapshotShareWriteAndCleanupIsolateConsecutiveShares() async throws {
            let baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint-snapshot-io-test-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: baseDir) }

            let firstPayload = Data(repeating: 0xAA, count: 64 * 1024)
            let secondPayload = Data(repeating: 0xBB, count: 64 * 1024)

            let firstURL = try await SnapshotTemporaryFileIO.writeTemporaryShareFile(
                data: firstPayload,
                fileNamePrefix: "Harbor_Sunset",
                fileExtension: "jpg",
                baseDirectory: baseDir
            )
            let secondURL = try await SnapshotTemporaryFileIO.writeTemporaryShareFile(
                data: secondPayload,
                fileNamePrefix: "Harbor_Sunset",
                fileExtension: "jpg",
                baseDirectory: baseDir
            )

            let firstDir = firstURL.deletingLastPathComponent()
            let secondDir = secondURL.deletingLastPathComponent()

            XCTAssertEqual(firstURL.lastPathComponent, "Harbor_Sunset.jpg")
            XCTAssertEqual(secondURL.lastPathComponent, "Harbor_Sunset.jpg")
            XCTAssertNotEqual(firstDir.standardizedFileURL, secondDir.standardizedFileURL)
            XCTAssertEqual(try Data(contentsOf: firstURL), firstPayload)
            XCTAssertEqual(try Data(contentsOf: secondURL), secondPayload)

            // Removing the first share asynchronously must not delete the second share.
            await SnapshotTemporaryFileIO.removeTemporaryShareFile(at: firstURL).value
            XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: firstDir.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: secondURL.path))
            XCTAssertEqual(try Data(contentsOf: secondURL), secondPayload)

            await SnapshotTemporaryFileIO.removeTemporaryShareFile(at: secondURL).value
            XCTAssertFalse(FileManager.default.fileExists(atPath: secondURL.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: secondDir.path))
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: baseDir.path).isEmpty)
        }

        func testOffMainActorSnapshotAtomicWriteAndFailureHandling() async throws {
            let baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint-snapshot-atomic-test-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: baseDir) }

            let payload = Data(repeating: 0x5A, count: 128 * 1024)
            let destinationURL = baseDir.appendingPathComponent("snapshot.png")
            try await SnapshotTemporaryFileIO.writeAtomically(data: payload, to: destinationURL)
            XCTAssertEqual(try Data(contentsOf: destinationURL), payload)

            // Writing to an unwritable parent path propagates the error cleanly.
            let blockingFile = baseDir.appendingPathComponent("not-a-directory")
            try Data("blocker".utf8).write(to: blockingFile)

            do {
                _ = try await SnapshotTemporaryFileIO.writeTemporaryShareFile(
                    data: payload,
                    fileNamePrefix: "Blocked",
                    fileExtension: "png",
                    baseDirectory: blockingFile
                )
                XCTFail("Expected writeTemporaryShareFile to throw when baseDirectory is a file")
            } catch {
                // Expected.
            }

            do {
                try await SnapshotTemporaryFileIO.writeAtomically(
                    data: payload,
                    to: blockingFile.appendingPathComponent("out.png")
                )
                XCTFail("Expected writeAtomically to throw when parent path is a file")
            } catch {
                // Expected.
            }

            // Removing a non-unique standalone file deletes only that file and leaves siblings intact.
            await SnapshotTemporaryFileIO.removeTemporaryShareFile(at: destinationURL).value
            XCTAssertFalse(FileManager.default.fileExists(atPath: destinationURL.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: blockingFile.path))
        }
    #endif
}
