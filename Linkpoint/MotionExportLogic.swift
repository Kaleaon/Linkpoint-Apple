// Linkpoint for iOS — pure-Swift motion snapshot export logic:
// bounded animated loop ceilings, Google Motion Photo 1.0 JPEG+XMP+MP4
// packaging, and Apple Live Photo content identifier helpers
// (LinkpointCore, parity with Linkpoint-Android PR #1973).
//
// Zero UIKit, Metal, ImageIO, or AVFoundation imports so `swift test` verifies
// every ceiling and binary container invariant directly on macOS and Linux.

import Foundation

/// Pure-Swift ceilings, sampling schedules, and container metadata packaging
/// for Live Photos, bounded animated loops, and cross-platform Motion Photo JPEGs.
enum MotionExportLogic {
    /// Hard ceilings matching `Linkpoint-Android`'s `AnimatedWebpEncoder`.
    static let animatedMaxWidth = 1280
    static let animatedMaxHeight = 720
    static let animatedMaxFps = 15
    static let animatedMaxDurationMs: Int64 = 3_000
    static let animatedMaxOutputBytes = 5 * 1024 * 1024 // 5 MiB
    static let animatedMinFrameDurationMs = 67 // ceil(1000 / 15) -> <= 15 fps
    static let animatedMaxFrameCount = 45 // 3s * 15 fps
    static let animatedQualitySteps: [Double] = [0.80, 0.68, 0.55, 0.42, 0.30, 0.22]

    /// Micro-video duration bounds for Live Photos, Motion Photos, and animated loops.
    static let microVideoMinDurationMs: Int64 = 1_000
    static let microVideoMaxDurationMs: Int64 = 3_000
    static let microVideoDefaultDurationMs: Int64 = 2_000

    /// Apple MakerNote key `"17"` and QuickTime metadata key for Live Photo pairing.
    static let appleMakerNoteAssetIdentifierKey = "17"
    static let quickTimeContentIdentifierKey = "com.apple.quicktime.content.identifier"
    static let quickTimeStillImageTimeKey = "com.apple.quicktime.still-image-time"

    /// XMP APP1 header signature (`http://ns.adobe.com/xap/1.0/\0`).
    static let xmpHeaderASCII = "http://ns.adobe.com/xap/1.0/\0"

    /// Clamp a requested micro-video duration into `[1000, 3000]` ms.
    static func clampMicroVideoDurationMs(_ requestedMs: Int64) -> Int64 {
        min(max(requestedMs, microVideoMinDurationMs), microVideoMaxDurationMs)
    }

    /// Compute aspect-preserving target dimensions bounded within `maxWidth × maxHeight`
    /// (default `1280 × 720`), portrait-aware, and snapped to even pixel dimensions `>= 2`.
    static func computeBoundedAnimatedDimensions(
        srcWidth: Int,
        srcHeight: Int,
        maxWidth: Int = animatedMaxWidth,
        maxHeight: Int = animatedMaxHeight
    ) -> SnapshotPreviewPolicy.Dimensions {
        let safeW = max(srcWidth, 2)
        let safeH = max(srcHeight, 2)
        let capW = max(maxWidth, 2)
        let capH = max(maxHeight, 2)

        let boundW: Int
        let boundH: Int
        if safeH > safeW {
            boundW = min(capW, capH)
            boundH = max(capW, capH)
        } else {
            boundW = max(capW, capH)
            boundH = min(capW, capH)
        }

        let scale = min(1.0, min(Double(boundW) / Double(safeW), Double(boundH) / Double(safeH)))
        let rawW = min(max(Int((Double(safeW) * scale).rounded()), 2), boundW)
        let rawH = min(max(Int((Double(safeH) * scale).rounded()), 2), boundH)
        let evenW = max(2, rawW - (rawW % 2))
        let evenH = max(2, rawH - (rawH % 2))
        return SnapshotPreviewPolicy.Dimensions(width: evenW, height: evenH)
    }

    /// Generate deterministic frame sampling timestamps (ms) capped at `animatedMaxFps`
    /// (15 fps), `animatedMaxDurationMs` (3000 ms), and `animatedMaxFrameCount` (45).
    static func selectAnimatedSampleTimestampsMs(
        sourceDurationMs: Int64,
        targetFps: Int = animatedMaxFps,
        maxDurationMs: Int64 = animatedMaxDurationMs,
        maxFrameCount: Int = animatedMaxFrameCount
    ) -> [Int64] {
        guard sourceDurationMs > 0 else { return [0] }
        let clampedFps = min(max(targetFps, 1), animatedMaxFps)
        let effectiveDurationMs = min(sourceDurationMs, min(maxDurationMs, animatedMaxDurationMs))
        let clampedMaxFrames = min(max(maxFrameCount, 1), animatedMaxFrameCount)
        let stepMs = max(Int64(animatedMinFrameDurationMs), Int64((1000.0 / Double(clampedFps)).rounded(.up)))

        var timestamps: [Int64] = []
        var cursor: Int64 = 0
        while cursor <= effectiveDurationMs, timestamps.count < clampedMaxFrames {
            timestamps.append(cursor)
            cursor += stepMs
        }
        if timestamps.isEmpty {
            timestamps.append(0)
        }
        return timestamps
    }

    /// Compute the per-frame display delay in seconds for an animated loop,
    /// guaranteeing the effective frame rate never exceeds 15 fps (`>= 0.067s`).
    static func frameDelaySeconds(frameCount: Int, totalDurationMs: Int64) -> Double {
        let minDelay = Double(animatedMinFrameDurationMs) / 1000.0
        guard frameCount > 0, totalDurationMs > 0 else { return minDelay }
        let clampedDurationMs = min(totalDurationMs, animatedMaxDurationMs)
        let computed = (Double(clampedDurationMs) / 1000.0) / Double(frameCount)
        return max(minDelay, computed)
    }

    /// Generate a fresh UUID string shared between a Live Photo's still `.photo`
    /// MakerNote (`"17"`) and `.pairedVideo` QuickTime `content.identifier`.
    static func makeLivePhotoContentIdentifier() -> String {
        UUID().uuidString
    }

    /// Build the Google Motion Photo 1.0 XMP XML packet declaring
    /// `GCamera:MotionPhoto="1"`, `GCamera:MotionPhotoVersion="1"`,
    /// `GCamera:MotionPhotoPresentationTimestampUs`, and `Container:Directory`
    /// referencing the appended `video/mp4` payload length.
    static func buildMotionPhotoXmp(
        mp4ByteLength: Int,
        presentationTimestampUs: Int64 = -1
    ) -> String {
        let safeLength = max(mp4ByteLength, 0)
        let safePtsUs = presentationTimestampUs >= 0 ? presentationTimestampUs : -1
        return """
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="Linkpoint">
          <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about=""
                xmlns:GCamera="http://ns.google.com/photos/1.0/camera/"
                xmlns:Container="http://ns.google.com/photos/1.0/container/"
                xmlns:Item="http://ns.google.com/photos/1.0/container/item/"
                GCamera:MotionPhoto="1"
                GCamera:MotionPhotoVersion="1"
                GCamera:MotionPhotoPresentationTimestampUs="\(safePtsUs)">
              <Container:Directory>
                <rdf:Seq>
                  <rdf:li rdf:parseType="Resource">
                    <Container:Item
                        Item:Mime="image/jpeg"
                        Item:Semantic="Primary"
                        Item:Length="0"
                        Item:Padding="0"/>
                  </rdf:li>
                  <rdf:li rdf:parseType="Resource">
                    <Container:Item
                        Item:Mime="video/mp4"
                        Item:Semantic="MotionPhoto"
                        Item:Length="\(safeLength)"
                        Item:Padding="0"/>
                  </rdf:li>
                </rdf:Seq>
              </Container:Directory>
            </rdf:Description>
          </rdf:RDF>
        </x:xmpmeta>
        """
    }

    /// Package a valid JPEG (`FF D8 ... FF D9`) and a trailing MP4 micro-video
    /// into a cross-platform Google Motion Photo 1.0 container JPEG.
    ///
    /// Preserves any leading JFIF APP0 (`FF E0`) segment, injects an XMP APP1
    /// (`FF E1`) segment describing the `MotionPhoto` `Container:Directory` item,
    /// and appends `mp4Bytes` immediately after the JPEG EOI (`FF D9`) marker.
    /// Returns `nil` if `jpegBytes` is not a valid JPEG or `mp4Bytes` is empty.
    static func packageMotionPhotoJpeg(
        jpegBytes: Data,
        mp4Bytes: Data,
        presentationTimestampUs: Int64 = -1
    ) -> Data? {
        guard !mp4Bytes.isEmpty, jpegBytes.count >= 4 else { return nil }
        let bytes = [UInt8](jpegBytes)
        guard bytes[0] == 0xFF, bytes[1] == 0xD8,
              bytes[bytes.count - 2] == 0xFF, bytes[bytes.count - 1] == 0xD9 else {
            return nil
        }

        let xmpXml = buildMotionPhotoXmp(
            mp4ByteLength: mp4Bytes.count,
            presentationTimestampUs: presentationTimestampUs
        )
        let xmpPayload = Data(xmpHeaderASCII.utf8) + Data(xmpXml.utf8)
        let segmentLength = 2 + xmpPayload.count
        guard segmentLength <= 0xFFFF else { return nil }

        var app1Segment = Data(capacity: 2 + segmentLength)
        app1Segment.append(0xFF)
        app1Segment.append(0xE1)
        app1Segment.append(UInt8((segmentLength >> 8) & 0xFF))
        app1Segment.append(UInt8(segmentLength & 0xFF))
        app1Segment.append(xmpPayload)

        // Insert APP1 right after SOI, or after a leading JFIF APP0 segment if present.
        var insertOffset = 2
        if bytes.count >= 6, bytes[2] == 0xFF, bytes[3] == 0xE0 {
            let app0Len = (Int(bytes[4]) << 8) | Int(bytes[5])
            if app0Len >= 2, 4 + app0Len <= bytes.count - 2 {
                insertOffset = 4 + app0Len
            }
        }

        var output = Data(capacity: jpegBytes.count + app1Segment.count + mp4Bytes.count)
        output.append(contentsOf: bytes[0 ..< insertOffset])
        output.append(app1Segment)
        output.append(contentsOf: bytes[insertOffset ..< bytes.count])
        output.append(mp4Bytes)
        return output
    }
}
