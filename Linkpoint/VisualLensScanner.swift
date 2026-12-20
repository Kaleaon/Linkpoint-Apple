// VisualLensScanner.swift — Concurrent on-device OCR and QR scanner using
// Apple Vision (`VNRecognizeTextRequest` + `VNDetectBarcodesRequest`) off the
// main actor, with injectable engines for deterministic SwiftPM unit tests.

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation
#if canImport(Vision)
    import Vision
#endif

/// Platform-independent OCR engine abstraction for `VisualLensScanner`.
protocol VisualLensOcrEngine<ImageInput>: Sendable {
    associatedtype ImageInput: Sendable
    func recognizeText(in image: ImageInput) async throws -> String
}

/// Platform-independent QR decoder abstraction for `VisualLensScanner`.
protocol VisualLensQrEngine<ImageInput>: Sendable {
    associatedtype ImageInput: Sendable
    func decodeQrPayloads(in image: ImageInput) async throws -> [String]
}

/// Runs on-device OCR and QR decoding concurrently off the main actor, merging
/// recognized text, QR payloads, and extracted SLURL/ViewerUri/pairing actions
/// into a typed `VisualLensScanOutcome`.
final class VisualLensScanner<ImageInput: Sendable>: Sendable {
    private let ocrEngine: any VisualLensOcrEngine<ImageInput>
    private let qrEngine: any VisualLensQrEngine<ImageInput>

    init(
        ocrEngine: any VisualLensOcrEngine<ImageInput>,
        qrEngine: any VisualLensQrEngine<ImageInput>
    ) {
        self.ocrEngine = ocrEngine
        self.qrEngine = qrEngine
    }

    /// Analyzes `image` concurrently with `ocrEngine` and `qrEngine` off the main actor,
    /// capturing partial or full non-cancellation engine failures in `VisualLensScanOutcome`.
    func analyze(
        _ image: ImageInput,
        sourceKind: VisualLensSourceKind,
        fallbackReason: VisualLensFallbackReason = .none
    ) async -> VisualLensScanOutcome {
        let ocrEngine = self.ocrEngine
        let qrEngine = self.qrEngine

        return await Task.detached(priority: .userInitiated) {
            async let ocrResult: Result<String, Error> = {
                do {
                    let raw = try await ocrEngine.recognizeText(in: image)
                    return .success(raw.trimmingCharacters(in: .whitespacesAndNewlines))
                } catch is CancellationError {
                    return .failure(CancellationError())
                } catch {
                    return .failure(error)
                }
            }()

            async let qrResult: Result<[String], Error> = {
                do {
                    let payloads = try await qrEngine.decodeQrPayloads(in: image)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    return .success(payloads)
                } catch is CancellationError {
                    return .failure(CancellationError())
                } catch {
                    return .failure(error)
                }
            }()

            let resolvedOcr = await ocrResult
            let resolvedQr = await qrResult

            var failedEngines = Set<VisualLensEngineFailure>()
            if case .failure = resolvedOcr {
                failedEngines.insert(.ocr)
            }
            if case .failure = resolvedQr {
                failedEngines.insert(.qr)
            }

            if failedEngines.contains(.ocr) && failedEngines.contains(.qr) {
                return .failure(
                    sourceKind: sourceKind,
                    fallbackReason: fallbackReason,
                    failedEngines: failedEngines
                )
            }

            let ocrText: String
            switch resolvedOcr {
            case .success(let text):
                ocrText = text
            case .failure:
                ocrText = ""
            }

            let qrPayloads: [String]
            switch resolvedQr {
            case .success(let payloads):
                qrPayloads = payloads
            case .failure:
                qrPayloads = []
            }

            let actionItems = VisualLensLinkExtractor.extractActions(
                ocrText: ocrText,
                qrPayloads: qrPayloads
            )
            let scanResult = VisualLensScanResult(
                extractedText: ocrText,
                qrPayloads: qrPayloads,
                actionItems: actionItems,
                sourceKind: sourceKind,
                fallbackReason: fallbackReason
            )

            if scanResult.hasAnyContent {
                return .content(result: scanResult, failedEngines: failedEngines)
            }
            return .empty(
                sourceKind: sourceKind,
                fallbackReason: fallbackReason,
                failedEngines: failedEngines
            )
        }.value
    }
}

#if canImport(Vision) && canImport(CoreGraphics)
    /// Sendable wrapper around `CGImage` for structured concurrency off the main actor.
    struct VisualLensCGImageInput: @unchecked Sendable {
        let cgImage: CGImage
    }

    /// Native Apple `Vision` OCR engine using `VNRecognizeTextRequest` off the main actor.
    struct VisionVisualLensOcrEngine: VisualLensOcrEngine {
        func recognizeText(in image: VisualLensCGImageInput) async throws -> String {
            let cgImage = image.cgImage
            return try await Task.detached(priority: .userInitiated) {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                try handler.perform([request])
                let observations = request.results ?? []
                let lines = observations.compactMap { observation in
                    observation.topCandidates(1).first?.string
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }.filter { !$0.isEmpty }
                return lines.joined(separator: "\n")
            }.value
        }
    }

    /// Native Apple `Vision` QR code engine using `VNDetectBarcodesRequest` (`.qr` symbology)
    /// off the main actor.
    struct VisionVisualLensQrEngine: VisualLensQrEngine {
        func decodeQrPayloads(in image: VisualLensCGImageInput) async throws -> [String] {
            let cgImage = image.cgImage
            return try await Task.detached(priority: .userInitiated) {
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr]
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                try handler.perform([request])
                let observations = request.results ?? []
                return observations.compactMap { observation in
                    observation.payloadStringValue?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }.filter { !$0.isEmpty }
            }.value
        }
    }

    extension VisualLensScanner where ImageInput == VisualLensCGImageInput {
        /// Convenience factory for the default native Vision OCR + QR scanner.
        static func makeNativeVisionScanner() -> VisualLensScanner<VisualLensCGImageInput> {
            VisualLensScanner(
                ocrEngine: VisionVisualLensOcrEngine(),
                qrEngine: VisionVisualLensQrEngine()
            )
        }
    }
#endif
