// VisualLensModels.swift — Pure-Swift models, normalized crop geometry,
// pairing payload parsing, and SLURL/ViewerUri/QR action extraction for
// Hybrid Visual Lens (`LinkpointCore`).

import Foundation

/// Image source used for a Visual Lens recognition pass.
enum VisualLensSourceKind: String, Equatable, Hashable, Sendable {
    /// Direct uncompressed RGBA8 prim-face texture decoded from `SharedRenderResourcePool`.
    case primTexture
    /// Cropped RGBA viewport snapshot captured via `captureFrozenViewportFrame`.
    case viewportCrop
}

/// Reason a prim-face scan fell back to viewport snapshot capture instead of direct texture read.
enum VisualLensFallbackReason: String, Equatable, Hashable, Sendable {
    case none
    case noTextureEntry
    case blankOrNullTexture
    case sharedMediaFace
    case nonStandardUv
    case animatedTexture
    case textureUnavailable
}

/// Drag handle targeted during an interactive viewport crop gesture.
enum VisualLensCropDragHandle: Equatable, Hashable, Sendable {
    case none
    case move
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
}

/// Integer pixel crop bounds validated against a target image's dimensions.
struct PixelCropBounds: Equatable, Hashable, Sendable {
    let left: Int
    let top: Int
    let width: Int
    let height: Int
}

/// Normalized crop rectangle in `[0, 1]` viewport coordinates (`left < right`, `top < bottom`).
struct NormalizedCropRect: Equatable, Hashable, Sendable {
    static let minSpan: Float = 0.08
    static let nudgeStep: Float = 0.04
    static let resizeStep: Float = 0.04
    static let defaultRect = NormalizedCropRect(left: 0.14, top: 0.20, right: 0.86, bottom: 0.72)

    let left: Float
    let top: Float
    let right: Float
    let bottom: Float

    var width: Float {
        max(0, right - left)
    }

    var height: Float {
        max(0, bottom - top)
    }

    /// Returns a clamped copy guaranteed to stay within `[0, 1]` with at least `minSpan` size.
    func clamped() -> NormalizedCropRect {
        let safeL = Self.clamp(left, min: 0, max: 1 - Self.minSpan)
        let safeT = Self.clamp(top, min: 0, max: 1 - Self.minSpan)
        let safeR = Self.clamp(right, min: safeL + Self.minSpan, max: 1)
        let safeB = Self.clamp(bottom, min: safeT + Self.minSpan, max: 1)
        return NormalizedCropRect(left: safeL, top: safeT, right: safeR, bottom: safeB)
    }

    /// Translates the rectangle by `(dx, dy)` while preserving its width and height inside `[0, 1]`.
    func translated(dx: Float, dy: Float) -> NormalizedCropRect {
        let w = Self.clamp(width, min: Self.minSpan, max: 1)
        let h = Self.clamp(height, min: Self.minSpan, max: 1)
        let newLeft = Self.clamp(left + dx, min: 0, max: 1 - w)
        let newTop = Self.clamp(top + dy, min: 0, max: 1 - h)
        return NormalizedCropRect(
            left: newLeft,
            top: newTop,
            right: min(1, newLeft + w),
            bottom: min(1, newTop + h)
        )
    }

    /// Nudges the clamped crop frame by `(dx, dy)`.
    func nudged(dx: Float, dy: Float) -> NormalizedCropRect {
        clamped().translated(dx: dx, dy: dy).clamped()
    }

    /// Resizes the crop frame around its center by `(deltaWidth, deltaHeight)`.
    func resized(deltaWidth: Float, deltaHeight: Float) -> NormalizedCropRect {
        let norm = clamped()
        let centerX = (norm.left + norm.right) / 2
        let centerY = (norm.top + norm.bottom) / 2
        let newWidth = Self.clamp(norm.width + deltaWidth, min: Self.minSpan, max: 1)
        let newHeight = Self.clamp(norm.height + deltaHeight, min: Self.minSpan, max: 1)
        return Self.centeredAround(
            centerX: centerX,
            centerY: centerY,
            boxWidth: newWidth,
            boxHeight: newHeight
        )
    }

    /// Expands both dimensions symmetrically around the center.
    func expanded(step: Float = NormalizedCropRect.resizeStep) -> NormalizedCropRect {
        resized(deltaWidth: step * 2, deltaHeight: step * 2)
    }

    /// Shrinks both dimensions symmetrically around the center.
    func shrunk(step: Float = NormalizedCropRect.resizeStep) -> NormalizedCropRect {
        resized(deltaWidth: -step * 2, deltaHeight: -step * 2)
    }

    /// Applies a normalized drag delta `(dx, dy)` for a specific drag handle.
    func applyingDrag(handle: VisualLensCropDragHandle, dx: Float, dy: Float) -> NormalizedCropRect {
        let norm = clamped()
        let span = Self.minSpan
        switch handle {
        case .none:
            return norm
        case .move:
            return norm.translated(dx: dx, dy: dy).clamped()
        case .topLeft:
            return NormalizedCropRect(
                left: Self.clamp(norm.left + dx, min: 0, max: norm.right - span),
                top: Self.clamp(norm.top + dy, min: 0, max: norm.bottom - span),
                right: norm.right,
                bottom: norm.bottom
            ).clamped()
        case .topRight:
            return NormalizedCropRect(
                left: norm.left,
                top: Self.clamp(norm.top + dy, min: 0, max: norm.bottom - span),
                right: Self.clamp(norm.right + dx, min: norm.left + span, max: 1),
                bottom: norm.bottom
            ).clamped()
        case .bottomLeft:
            return NormalizedCropRect(
                left: Self.clamp(norm.left + dx, min: 0, max: norm.right - span),
                top: norm.top,
                right: norm.right,
                bottom: Self.clamp(norm.bottom + dy, min: norm.top + span, max: 1)
            ).clamped()
        case .bottomRight:
            return NormalizedCropRect(
                left: norm.left,
                top: norm.top,
                right: Self.clamp(norm.right + dx, min: norm.left + span, max: 1),
                bottom: Self.clamp(norm.bottom + dy, min: norm.top + span, max: 1)
            ).clamped()
        }
    }

    /// Converts normalized coordinates into integer pixel bounds `(left, top, width, height)`.
    func toPixelBounds(imageWidth: Int, imageHeight: Int) -> PixelCropBounds {
        let w = max(imageWidth, 1)
        let h = max(imageHeight, 1)
        let norm = clamped()
        let pxLeft = min(max(Int((norm.left * Float(w)).rounded()), 0), w - 1)
        let pxTop = min(max(Int((norm.top * Float(h)).rounded()), 0), h - 1)
        let pxRight = min(max(Int((norm.right * Float(w)).rounded()), pxLeft + 1), w)
        let pxBottom = min(max(Int((norm.bottom * Float(h)).rounded()), pxTop + 1), h)
        return PixelCropBounds(
            left: pxLeft,
            top: pxTop,
            width: max(pxRight - pxLeft, 1),
            height: max(pxBottom - pxTop, 1)
        )
    }

    /// Builds a crop frame centered around normalized `(centerX, centerY)`.
    static func centeredAround(
        centerX: Float,
        centerY: Float,
        boxWidth: Float = 0.56,
        boxHeight: Float = 0.44
    ) -> NormalizedCropRect {
        let w = clamp(boxWidth, min: minSpan, max: 1)
        let h = clamp(boxHeight, min: minSpan, max: 1)
        let cx = clamp(centerX, min: 0, max: 1)
        let cy = clamp(centerY, min: 0, max: 1)
        let left = clamp(cx - w / 2, min: 0, max: 1 - w)
        let top = clamp(cy - h / 2, min: 0, max: 1 - h)
        return NormalizedCropRect(
            left: left,
            top: top,
            right: min(1, left + w),
            bottom: min(1, top + h)
        )
    }

    private static func clamp(_ value: Float, min minValue: Float, max maxValue: Float) -> Float {
        guard value.isFinite else { return minValue }
        return Swift.min(Swift.max(value, minValue), maxValue)
    }
}

/// Recognized `linkpoint://pair/...` QR pairing payload.
enum VisualLensPairingPayload: Equatable, Hashable, Sendable {
    case localRegion(host: String, port: Int?)
    case mcpClient(endpoint: String)
    case routineTrigger(routineId: String)
    case generic(path: String)

    var displaySummary: String {
        switch self {
        case .localRegion(let host, let port):
            if let port {
                return "\(host):\(port)"
            }
            return host
        case .mcpClient(let endpoint):
            return endpoint
        case .routineTrigger(let routineId):
            return routineId
        case .generic(let path):
            return path
        }
    }
}

/// Parses `linkpoint://pair/...` QR pairing URIs.
enum VisualLensPairingParser {
    static func parse(_ rawUri: String) -> VisualLensPairingPayload? {
        let trimmed = rawUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("linkpoint://pair/") else {
            return nil
        }
        guard let components = URLComponents(string: trimmed) else {
            return nil
        }
        let segments = components.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        guard let kind = segments.first?.lowercased() else {
            return nil
        }
        let queryMap = Dictionary(
            (components.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") },
            uniquingKeysWith: { first, _ in first }
        )
        switch kind {
        case "local-region", "localregion", "region":
            let host = queryMap["host"]
                ?? (segments.count > 1 ? segments[1] : "")
            guard !host.isEmpty else { return nil }
            let port = queryMap["port"].flatMap(Int.init)
            return .localRegion(host: host, port: port)
        case "mcp", "mcp-client":
            let endpoint = queryMap["url"]
                ?? queryMap["endpoint"]
                ?? (segments.count > 1 ? segments.dropFirst().joined(separator: "/") : "")
            guard !endpoint.isEmpty else { return nil }
            return .mcpClient(endpoint: endpoint)
        case "routine", "routine-trigger":
            let routineId = queryMap["id"]
                ?? (segments.count > 1 ? segments[1] : "")
            guard !routineId.isEmpty else { return nil }
            return .routineTrigger(routineId: routineId)
        default:
            return .generic(path: segments.joined(separator: "/"))
        }
    }
}

/// Actionable link or QR item extracted by Visual Lens.
enum VisualLensActionItem: Equatable, Hashable, Identifiable, Sendable {
    case slurl(rawUri: String, destination: SlurlDestination, fromQr: Bool)
    case viewerUri(rawUri: String, uri: ViewerUri, fromQr: Bool)
    case webUrl(rawUri: String, url: String, fromQr: Bool)
    case pairing(rawUri: String, payload: VisualLensPairingPayload)
    case plainQr(text: String)

    var id: String {
        switch self {
        case .slurl(let rawUri, _, let fromQr):
            return "slurl:\(fromQr ? "qr" : "ocr"):\(rawUri.lowercased())"
        case .viewerUri(let rawUri, _, let fromQr):
            return "viewerUri:\(fromQr ? "qr" : "ocr"):\(rawUri.lowercased())"
        case .webUrl(_, let url, let fromQr):
            return "web:\(fromQr ? "qr" : "ocr"):\(url.lowercased())"
        case .pairing(let rawUri, _):
            return "pairing:\(rawUri.lowercased())"
        case .plainQr(let text):
            return "qr:\(text.lowercased())"
        }
    }

    var displayValue: String {
        switch self {
        case .slurl(let rawUri, _, _):
            return rawUri
        case .viewerUri(let rawUri, _, _):
            return rawUri
        case .webUrl(let rawUri, _, _):
            return rawUri
        case .pairing(let rawUri, _):
            return rawUri
        case .plainQr(let text):
            return text
        }
    }

    var isFromQr: Bool {
        switch self {
        case .slurl(_, _, let fromQr),
             .viewerUri(_, _, let fromQr),
             .webUrl(_, _, let fromQr):
            return fromQr
        case .pairing, .plainQr:
            return true
        }
    }
}

/// Identifies an on-device Visual Lens recognition engine that failed during a scan pass.
enum VisualLensEngineFailure: String, Equatable, Hashable, Sendable {
    case ocr
    case qr
}

/// Categorizes why a Visual Lens scan failed instead of producing a result.
enum VisualLensScanFailureReason: String, Equatable, Hashable, Sendable {
    case captureFailed
    case cropFailed
    case enginesFailed
}

/// Merged result from concurrent on-device OCR and QR decoding.
struct VisualLensScanResult: Equatable, Sendable {
    let extractedText: String
    let qrPayloads: [String]
    let actionItems: [VisualLensActionItem]
    let sourceKind: VisualLensSourceKind
    let fallbackReason: VisualLensFallbackReason

    init(
        extractedText: String,
        qrPayloads: [String],
        actionItems: [VisualLensActionItem],
        sourceKind: VisualLensSourceKind,
        fallbackReason: VisualLensFallbackReason = .none
    ) {
        self.extractedText = extractedText
        self.qrPayloads = qrPayloads
        self.actionItems = actionItems
        self.sourceKind = sourceKind
        self.fallbackReason = fallbackReason
    }

    var hasAnyContent: Bool {
        !extractedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !qrPayloads.isEmpty
            || !actionItems.isEmpty
    }
}

/// Typed outcome returned by `VisualLensScanner`.
enum VisualLensScanOutcome: Equatable, Sendable {
    case content(result: VisualLensScanResult, failedEngines: Set<VisualLensEngineFailure> = [])
    case empty(
        sourceKind: VisualLensSourceKind,
        fallbackReason: VisualLensFallbackReason = .none,
        failedEngines: Set<VisualLensEngineFailure> = []
    )
    case failure(
        sourceKind: VisualLensSourceKind,
        fallbackReason: VisualLensFallbackReason = .none,
        failedEngines: Set<VisualLensEngineFailure> = [.ocr, .qr]
    )

    func toScanState() -> VisualLensScanState {
        switch self {
        case .content(let result, let failedEngines):
            return .content(result: result, failedEngines: failedEngines)
        case .empty(let sourceKind, let fallbackReason, let failedEngines):
            return .empty(
                sourceKind: sourceKind,
                fallbackReason: fallbackReason,
                failedEngines: failedEngines
            )
        case .failure(let sourceKind, let fallbackReason, _):
            return .error(
                sourceKind: sourceKind,
                fallbackReason: fallbackReason,
                reason: .enginesFailed
            )
        }
    }
}

/// Typed UI state machine for the active Visual Lens scan pass.
enum VisualLensScanState: Equatable, Sendable {
    case loading(sourceKind: VisualLensSourceKind, fallbackReason: VisualLensFallbackReason = .none)
    case content(result: VisualLensScanResult, failedEngines: Set<VisualLensEngineFailure> = [])
    case empty(
        sourceKind: VisualLensSourceKind,
        fallbackReason: VisualLensFallbackReason = .none,
        failedEngines: Set<VisualLensEngineFailure> = []
    )
    case error(
        sourceKind: VisualLensSourceKind,
        fallbackReason: VisualLensFallbackReason = .none,
        reason: VisualLensScanFailureReason
    )

    var sourceKind: VisualLensSourceKind {
        switch self {
        case .loading(let sourceKind, _),
             .empty(let sourceKind, _, _),
             .error(let sourceKind, _, _):
            return sourceKind
        case .content(let result, _):
            return result.sourceKind
        }
    }

    var fallbackReason: VisualLensFallbackReason {
        switch self {
        case .loading(_, let reason),
             .empty(_, let reason, _),
             .error(_, let reason, _):
            return reason
        case .content(let result, _):
            return result.fallbackReason
        }
    }
}

/// Transient status notice displayed in the Visual Lens sheet with an optional copyable URI.
struct VisualLensStatusNotice: Equatable, Sendable {
    let message: String
    let copyableUri: String?

    init(message: String, copyableUri: String? = nil) {
        self.message = message
        self.copyableUri = copyableUri
    }
}

/// Entry target that opened the Visual Lens session from the 3D world UI.
enum VisualLensSessionTarget: Equatable {
    case primSign(pick: WorldPickResult, displayName: String, faceIndex: Int)
    case viewportLens
}

/// Extracts and deduplicates actionable SLURLs, `ViewerUri` links, pairing payloads,
/// web URLs, and plain QR values from OCR text and decoded QR strings.
enum VisualLensLinkExtractor {
    static func extractActions(
        ocrText: String,
        qrPayloads: [String]
    ) -> [VisualLensActionItem] {
        var actions: [VisualLensActionItem] = []
        var seenKeys = Set<String>()

        for rawQr in qrPayloads {
            let trimmed = rawQr.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let normalizedKey = trimmed.lowercased()
            guard seenKeys.insert(normalizedKey).inserted else { continue }

            if let pairing = VisualLensPairingParser.parse(trimmed) {
                actions.append(.pairing(rawUri: trimmed, payload: pairing))
            } else if let destination = SlurlParser.parseUrl(trimmed) {
                actions.append(.slurl(rawUri: trimmed, destination: destination, fromQr: true))
            } else if let viewerUri = SlurlParser.parseViewerUri(trimmed) {
                actions.append(.viewerUri(rawUri: trimmed, uri: viewerUri, fromQr: true))
            } else if let webUrl = validatedWebUrl(trimmed) {
                actions.append(.webUrl(rawUri: trimmed, url: webUrl, fromQr: true))
            } else {
                actions.append(.plainQr(text: trimmed))
            }
        }

        if !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            for span in InlineChatLinkParser.parse(ocrText) {
                let trimmedUri = span.url.trimmingCharacters(in: .whitespacesAndNewlines)
                let normalizedKey = trimmedUri.lowercased()
                guard !trimmedUri.isEmpty, seenKeys.insert(normalizedKey).inserted else {
                    continue
                }
                switch span.kind {
                case .slurl:
                    if let destination = span.slurl ?? SlurlParser.parseUrl(trimmedUri) {
                        actions.append(
                            .slurl(rawUri: trimmedUri, destination: destination, fromQr: false)
                        )
                    }
                case .viewerUri(let uri):
                    actions.append(.viewerUri(rawUri: trimmedUri, uri: uri, fromQr: false))
                case .web:
                    actions.append(.webUrl(rawUri: trimmedUri, url: trimmedUri, fromQr: false))
                }
            }
        }

        return actions
    }

    private static func validatedWebUrl(_ candidate: String) -> String? {
        let lower = candidate.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else {
            return nil
        }
        if case .valid(let url, _, _) = NotificationCenterPolicy.validateLoadURL(candidate) {
            return url
        }
        return nil
    }
}
