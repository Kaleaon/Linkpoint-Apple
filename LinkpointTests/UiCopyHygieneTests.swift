import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Regression guardrails for user-facing copy hygiene across the localized
/// SwiftUI screens and `Localizable.xcstrings`, plus payment pay-price
/// availability gating.
final class UiCopyHygieneTests: XCTestCase {
    private static let optOutMarker = "// linkpoint-copy-opt-out:"
    private static let viewConformancePattern = #":\s*(?:any\s+)?View\b"#

    private static let requiredLocalizationKeys: [String] = [
        "streaming.status.footer",
        "streaming.network.bandwidth_note",
        "streaming.network.cache_budget_note",
        "streaming.network.footer",
        "streaming.cache.status_note",
        "streaming.cache.store_note",
        "streaming.cache.footer",
        "streaming.ondemand.limit_note",
        "streaming.ondemand.availability_note",
        "streaming.ondemand.scope_note",
        "streaming.ondemand.footer",
        "streaming.capabilities.summary",
        "streaming.capabilities.tick_prefix",
        "streaming.capabilities.tick_detail",
        "streaming.capabilities.footer",
        "streaming.budget.unavailable",
        "streaming.ondemand.unavailable",
        "settings.graphics.engine.footer",
        "settings.graphics.adaptive.enabled_detail",
        "settings.graphics.adaptive.disabled_detail",
        "settings.graphics.adaptive.footer",
        "settings.graphics.lod.description",
        "settings.graphics.haptics.unavailable",
        "settings.graphics.mesh_avatars.footer",
        "settings.graphics.aurora.footer",
        "diagnostics.reports.queue_status",
        "diagnostics.reports.auto_send_note",
        "world.placeholder.coming_soon",
        "director.capture.description",
        "director.keyframe.first_locked",
        "director.keyframe.lock_note",
        "director.keyframe.no_lock_note",
        "director.track.focus_note",
        "director.track.isolation_note",
        "director.recorder.capture_note",
        "director.recorder.privacy_note",
        "camera.editor.footer",
        "camera.pose.footer",
        "camera.mode.footer",
        "camera.presets.storage_footer",
        "camera.script_readout.footer",
        "payment.object.unavailable",
        "payment.object.load_failed",
        "payment.transfer.disabled",
    ]

    /// Banned internal tracking codes, milestone/chunk labels, commit hashes,
    /// non-iOS platform references, internal protocol/library identifiers,
    /// stale chat claims, and debug readouts that must never appear in
    /// user-facing UI strings or `Localizable.xcstrings`.
    private static let bannedPatterns: [(label: String, pattern: String)] = [
        // Internal developer/collector terms
        ("Joe-gated", #"(?i)Joe-gated"#),
        ("Joe's order", #"(?i)Joe's order"#),
        ("Internal collector name Tinker", #"\bTinker\b"#),
        ("Internal host Vercel", #"\bVercel\b"#),
        ("pay-price request verb", #"(?i)pay-price request verb"#),

        // Ticket & spec IDs
        ("NET-series ticket", #"\bNET-\d+-[A-Z]+\b"#),
        ("K/D/O-U ticket tag", #"\b[DKO]-U\d+-(?:IOS-)?\d+\b"#),
        ("U-series spec tag", #"\bU-\d{2,3}\b"#),
        ("B-series ticket tag", #"\bB\d+\.\d+\b"#),
        ("D-series spec tag", #"\bD\d{2,3}(?:\.\d+)?\b"#),
        ("O-series ticket tag", #"\bO\d{3}(?:[.-]\d+)?\b"#),
        ("Internal spec section reference", #"(?i)(?:spec|spéc\.)\s*§\s*\d|仕様§\d"#),

        // Milestone, chunk & internal core/bridge phrasing
        ("Release milestone tag", #"\bM[0-9]\b"#),
        ("Chunk/milestone planning jargon", #"(?i)\b(?:next chunk|later chunk|later milestone)\b"#),
        ("Mirror cycle / seed jargon", #"(?i)mirror cycle|cycle-\d+|linux-seed|linkpoint-pc"#),
        ("Login milestone placeholder", #"(?i)this cycle is the login milestone"#),
        ("Shared viewer core phrasing", #"(?i)\bshared (?:viewer )?core\b"#),
        ("Native view landing phrasing", #"(?i)once its native iOS view lands"#),
        ("Bridge/core verb phrasing", #"(?i)\b(?:bridge|core) verbs?\b"#),

        // Commit hashes
        ("Commit hash reference", #"(?i)\b(?:base|android|pc|core|commit|rev)\s+[0-9a-f]{7,40}\b"#),
        ("Legacy commit hash", #"(?i)\b(?:be19cf5b|c6c98df0|679aebeb|a60b1d1c)\b"#),

        // Non-iOS platform references
        ("Android platform reference", #"(?i)\bAndroid\b"#),
        ("OpenGL / OpenGL ES reference", #"(?i)\bOpenGL(?:\s*ES)?\b"#),
        ("GLES reference", #"\bGLES\b"#),
        ("LWJGL reference", #"(?i)\bLWJGL\b"#),
        ("PC shell reference", #"(?i)\bPC shell\b"#),
        ("Lumiya reference", #"(?i)\bLumiya\b"#),
        ("Mobile .filamat reference", #"(?i)\.filamat\b"#),

        // Internal protocol, library & method names
        ("LEAP getCamera protocol", #"\bLEAP\s+getCamera\b"#),
        ("ObjectUpdate packet name", #"\bObjectUpdate\b"#),
        ("linkpoint_base / linkpoint-base", #"(?i)\blinkpoint[_-]base\b"#),
        ("NewFileAgentInventory capability", #"\bNewFileAgentInventory\b"#),
        ("SimStats internal surface", #"\bSimStats\b"#),
        ("Ktheme internal name", #"\bKtheme\b"#),
        ("Internal bridge method name", #"\b(?:copyTaskInventory|wearFolderOutfitItems|removeTaskInventoryItem|buyObjectAsync)\b"#),
        ("C-ABI streaming/motion symbol", #"\blp_(?:streaming|motion)_[a-z_]+\b"#),
        ("CameraFloaterSliderRanges", #"CameraFloaterSliderRanges"#),
        ("mThirdPersonHeadOffset", #"mThirdPersonHeadOffset"#),
        ("RenderVolumeLODFactor", #"RenderVolumeLODFactor"#),

        // Internal screen codes
        ("Internal screen numeric code", #"(?i)(?:Diagnostics|LOGIN|Settings|Paramètres)\s*[·•-]\s*\d{4}\b"#),

        // Stale chat & debug-only strings
        ("Stale no-chat-screen claim", #"(?i)(?:no chat screen|has no chat|future vue de chat|チャット画面実装時)"#),
        ("Debug unstamped attempt string", #"(?i)unstamped \(core\)"#),
    ]

    private static var repoRootURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    // MARK: - Tests

    func testLocalizableCatalogHasNoBannedJargonAndContainsRequiredKeys() throws {
        let catalogURL = Self.repoRootURL.appendingPathComponent("Linkpoint/Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let raw = try JSONSerialization.jsonObject(with: data)
        guard let root = raw as? [String: Any],
              let strings = root["strings"] as? [String: Any] else {
            XCTFail("Localizable.xcstrings must contain a top-level 'strings' dictionary")
            return
        }

        for key in Self.requiredLocalizationKeys {
            guard let entry = strings[key] as? [String: Any],
                  let localizations = entry["localizations"] as? [String: Any],
                  let en = localizations["en"] as? [String: Any],
                  let unit = en["stringUnit"] as? [String: Any],
                  let value = unit["value"] as? String,
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                XCTFail("Missing or empty English localization for required key '\(key)'")
                continue
            }
            let matches = Self.findBannedMatches(in: value)
            XCTAssertTrue(
                matches.isEmpty,
                "Key '\(key)' contains banned engineering jargon: \(matches.joined(separator: ", "))"
            )
        }

        var violations: [String] = []
        for (key, valueObj) in strings {
            guard let entry = valueObj as? [String: Any],
                  let localizations = entry["localizations"] as? [String: Any] else {
                continue
            }
            for (lang, locObj) in localizations {
                guard let loc = locObj as? [String: Any],
                      let unit = loc["stringUnit"] as? [String: Any],
                      let text = unit["value"] as? String else {
                    continue
                }
                let matches = Self.findBannedMatches(in: text)
                if !matches.isEmpty {
                    violations.append("\(key) [\(lang)]: \(matches.joined(separator: ", "))")
                }
            }
        }
        XCTAssertTrue(
            violations.isEmpty,
            "Localizable.xcstrings contains banned engineering jargon:\n\(violations.joined(separator: "\n"))"
        )
    }

    func testAffectedSwiftUIViewsHaveNoBannedJargonInUserStrings() throws {
        let catalogURL = Self.repoRootURL.appendingPathComponent("Linkpoint/Localizable.xcstrings")
        let catalogData = try Data(contentsOf: catalogURL)
        let catalogRoot = try JSONSerialization.jsonObject(with: catalogData) as? [String: Any]
        let catalogStrings = (catalogRoot?["strings"] as? [String: Any]) ?? [:]

        let viewFiles = try Self.discoverSwiftUIViewFiles()
        XCTAssertGreaterThanOrEqual(
            viewFiles.count,
            90,
            "Expected dynamic SwiftUI view discovery to scan all Linkpoint/*.swift View files (found \(viewFiles.count))"
        )

        var violations: [String] = []
        var missingKeys: [String] = []

        for relativePath in viewFiles {
            let fileURL = Self.repoRootURL.appendingPathComponent(relativePath)
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            let filteredSource = Self.removeOptedOutLines(from: source)
            let stripped = Self.stripComments(from: filteredSource)

            if relativePath == "Linkpoint/LoginView.swift" {
                XCTAssertFalse(
                    stripped.contains("loginScreenTitle"),
                    "LoginView.swift must not render loginScreenTitle in production UI"
                )
            }

            for literal in Self.extractStringLiterals(from: stripped) {
                let matches = Self.findBannedMatches(in: literal)
                if !matches.isEmpty {
                    violations.append("\(relativePath): \(matches.joined(separator: ", ")) in \"\(literal)\"")
                }
            }

            for key in Self.extractReferencedLocalizationKeys(from: stripped) where catalogStrings[key] == nil {
                missingKeys.append("\(relativePath): missing localization key '\(key)'")
            }
        }

        XCTAssertTrue(
            violations.isEmpty,
            "SwiftUI views contain banned engineering jargon in user strings:\n\(violations.joined(separator: "\n"))"
        )
        XCTAssertTrue(
            missingKeys.isEmpty,
            "SwiftUI views reference keys missing from Localizable.xcstrings:\n\(missingKeys.joined(separator: "\n"))"
        )
    }

    func testScannerDetectsBannedJargonSamples() {
        let samples = [
            "Live L$ transfers are Joe-gated — nothing moved.",
            "Diagnostics · 5020, card [NET-03-STRM]",
            "Mirroring linkpoint-pc be19cf5b slice 5.",
            "Captures the live camera at the playhead time (D66.24).",
            "LOGIN · 4010",
            "See mThirdPersonHeadOffset and CameraFloaterSliderRanges.",
            "Reports are sent to Tinker via Vercel.",
            "C-ABI proposal lp_streaming_json",
            "Matches ownerId, never fromId (K-U65-7).",
            "Answers the dialog button by label (K-U65-8).",
            "Macros run with AllowAll until U-42 lands.",
            "Saved for this account (B8.17).",
            "Client-side AO (D261).",
            "Motion Smoothing (M2 — Coming with 3D View)",
            "On-device hosting arrives in the next chunk.",
            "Frustum culling is a later chunk.",
            "The 3D world viewport lands in a later milestone.",
            "Live since base 679aebeb and Android a60b1d1c.",
            "iOS has no Android-style foreground service.",
            "The LWJGL/OpenGL bridge belongs to the PC shell.",
            "OpenGL ES (Lumiya) with GLES 3.0 fallback.",
            "Compiles into mobile .filamat binaries.",
            "Camera read-out (LEAP getCamera)",
            "Objects arrive via ObjectUpdate traffic.",
            "Requires pending linkpoint_base copyTaskInventory support.",
            "This region does not advertise NewFileAgentInventory.",
            "The shared core has no SimStats surface yet.",
            "High-contrast theme arrives with the Ktheme mint.",
            "Not yet available in the shared viewer core on iOS.",
            "This destination will appear once its native iOS view lands.",
            "This shell has no chat screen yet.",
            "Attempt — unstamped (core)",
            "Settings · 4030 NETWORK (spec §5.3)",
            "Live controller highlights (O-U74-IOS-3).",
        ]
        for sample in samples {
            XCTAssertFalse(
                Self.findBannedMatches(in: sample).isEmpty,
                "Expected banned-jargon scanner to flag sample: \(sample)"
            )
        }
    }

    func testOptOutCommentExemptsSingleLineWithReason() {
        let source = """
        struct SampleView: View {
            var body: some View {
                VStack {
                    Text("M3 Expressive") // linkpoint-copy-opt-out: Material 3 Expressive product name
                    Text("Coming in M2")
                }
            }
        }
        """
        let filtered = Self.removeOptedOutLines(from: source)
        let literals = Self.extractStringLiterals(from: Self.stripComments(from: filtered))
        XCTAssertFalse(literals.contains("M3 Expressive"))
        XCTAssertTrue(literals.contains("Coming in M2"))
        XCTAssertFalse(Self.findBannedMatches(in: "Coming in M2").isEmpty)
    }

    func testTeleportProgressViewGatesAttemptDebugTextUnderDebug() throws {
        let fileURL = Self.repoRootURL.appendingPathComponent("Linkpoint/TeleportProgressView.swift")
        let source = try String(contentsOf: fileURL, encoding: .utf8)
        let pattern = #"(?s)#if\s+DEBUG\b.*?TeleportProgressLogic\.attemptDebugText\(for:\s*session\).*?#endif"#
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(source.startIndex ..< source.endIndex, in: source)
        XCTAssertNotNil(
            regex.firstMatch(in: source, range: range),
            "TeleportProgressView.swift must gate TeleportProgressLogic.attemptDebugText(for: session) inside #if DEBUG"
        )
    }

    func testPaymentPayPriceOutcomeGatingHidesRetryForPendingCoreVerb() {
        let objId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let payPrice = ObjectPayPrice(
            objectId: objId,
            defaultPayPrice: 10,
            rawButtons: [5, 10, 20, 50]
        )

        let pendingPresentation = LindenPaymentModalDefaults.payPricePresentation(for: .pendingCoreVerb)
        XCTAssertEqual(pendingPresentation, .unavailable)
        XCTAssertFalse(pendingPresentation.showsRetryAction)

        let failedPresentation = LindenPaymentModalDefaults.payPricePresentation(for: .loadFailed(reason: "timeout"))
        XCTAssertEqual(failedPresentation, .loadFailed)
        XCTAssertTrue(failedPresentation.showsRetryAction)

        let loadedPresentation = LindenPaymentModalDefaults.payPricePresentation(for: .loaded(payPrice))
        XCTAssertEqual(loadedPresentation, .loaded(payPrice))
        XCTAssertFalse(loadedPresentation.showsRetryAction)
    }

    // MARK: - Helpers

    /// Dynamically discovers all `Linkpoint/*.swift` files declaring a SwiftUI
    /// `View` conformance (`:\s*(?:any\s+)?View\b`), mirroring
    /// `scripts/check-theme-typography.py`.
    private static func discoverSwiftUIViewFiles() throws -> [String] {
        let linkpointDir = Self.repoRootURL.appendingPathComponent("Linkpoint")
        let urls = try FileManager.default.contentsOfDirectory(
            at: linkpointDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        let viewRegex = try NSRegularExpression(pattern: Self.viewConformancePattern)
        var discovered: [String] = []
        for url in urls where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            let range = NSRange(source.startIndex ..< source.endIndex, in: source)
            if viewRegex.firstMatch(in: source, range: range) != nil {
                discovered.append("Linkpoint/\(url.lastPathComponent)")
            }
        }
        return discovered.sorted()
    }

    /// Removes lines carrying an explicit single-line opt-out comment with a
    /// non-empty reason (`// linkpoint-copy-opt-out: <reason>`).
    private static func removeOptedOutLines(from source: String) -> String {
        source
            .components(separatedBy: "\n")
            .map { line -> String in
                guard let markerRange = line.range(of: Self.optOutMarker) else {
                    return line
                }
                let reason = line[markerRange.upperBound...].trimmingCharacters(in: .whitespaces)
                return reason.isEmpty ? line : ""
            }
            .joined(separator: "\n")
    }

    private static func findBannedMatches(in text: String) -> [String] {
        var found: [String] = []
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        for (label, pattern) in bannedPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            if regex.firstMatch(in: text, range: range) != nil {
                found.append(label)
            }
        }
        return found
    }

    private enum ScanMode {
        case code(parenDepth: Int)
        case string
    }

    /// Removes Swift `//` and nested `/* ... */` comments while preserving string
    /// literals and interpolated expressions.
    private static func stripComments(from source: String) -> String {
        let chars = Array(source)
        let count = chars.count
        var i = 0
        var out = ""
        out.reserveCapacity(count)
        var stack: [ScanMode] = [.code(parenDepth: 0)]

        while i < count {
            let c = chars[i]
            switch stack[stack.count - 1] {
            case .code(let depth):
                if c == "/" && i + 1 < count && chars[i + 1] == "/" {
                    i += 2
                    while i < count && chars[i] != "\n" {
                        i += 1
                    }
                    if i < count {
                        out.append("\n")
                        i += 1
                    }
                } else if c == "/" && i + 1 < count && chars[i + 1] == "*" {
                    i += 2
                    var commentDepth = 1
                    while i < count && commentDepth > 0 {
                        if chars[i] == "/" && i + 1 < count && chars[i + 1] == "*" {
                            commentDepth += 1
                            i += 2
                        } else if chars[i] == "*" && i + 1 < count && chars[i + 1] == "/" {
                            commentDepth -= 1
                            i += 2
                        } else {
                            if chars[i] == "\n" { out.append("\n") }
                            i += 1
                        }
                    }
                } else if c == "\"" {
                    out.append(c)
                    stack.append(.string)
                    i += 1
                } else if c == "(" {
                    out.append(c)
                    stack[stack.count - 1] = .code(parenDepth: depth + 1)
                    i += 1
                } else if c == ")" {
                    out.append(c)
                    if depth == 0 && stack.count > 1 {
                        stack.removeLast()
                    } else if depth > 0 {
                        stack[stack.count - 1] = .code(parenDepth: depth - 1)
                    }
                    i += 1
                } else {
                    out.append(c)
                    i += 1
                }
            case .string:
                if c == "\\" && i + 1 < count {
                    let next = chars[i + 1]
                    out.append(c)
                    out.append(next)
                    if next == "(" {
                        stack.append(.code(parenDepth: 0))
                    }
                    i += 2
                } else if c == "\"" {
                    out.append(c)
                    stack.removeLast()
                    i += 1
                } else {
                    out.append(c)
                    i += 1
                }
            }
        }
        return out
    }

    /// Extracts all double-quoted string literal segments from comment-stripped Swift code.
    private static func extractStringLiterals(from code: String) -> [String] {
        let chars = Array(code)
        let count = chars.count
        var i = 0
        var stack: [ScanMode] = [.code(parenDepth: 0)]
        var currentSegments: [String] = []
        var results: [String] = []

        while i < count {
            let c = chars[i]
            switch stack[stack.count - 1] {
            case .code(let depth):
                if c == "\"" {
                    stack.append(.string)
                    currentSegments.append("")
                    i += 1
                } else if c == "(" {
                    stack[stack.count - 1] = .code(parenDepth: depth + 1)
                    i += 1
                } else if c == ")" {
                    if depth == 0 && stack.count > 1 {
                        stack.removeLast()
                    } else if depth > 0 {
                        stack[stack.count - 1] = .code(parenDepth: depth - 1)
                    }
                    i += 1
                } else {
                    i += 1
                }
            case .string:
                if c == "\\" && i + 1 < count {
                    let next = chars[i + 1]
                    if next == "(" {
                        stack.append(.code(parenDepth: 0))
                    } else if !currentSegments.isEmpty {
                        currentSegments[currentSegments.count - 1].append(next)
                    }
                    i += 2
                } else if c == "\"" {
                    if let finished = currentSegments.popLast() {
                        results.append(finished)
                    }
                    stack.removeLast()
                    i += 1
                } else {
                    if !currentSegments.isEmpty {
                        currentSegments[currentSegments.count - 1].append(c)
                    }
                    i += 1
                }
            }
        }
        return results
    }

    private static func extractReferencedLocalizationKeys(from code: String) -> [String] {
        let pattern = #"(?:LocalizedStringKey|String\(localized:)\s*\(?\s*"([^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(code.startIndex ..< code.endIndex, in: code)
        return regex.matches(in: code, range: range).compactMap { match in
            guard let keyRange = Range(match.range(at: 1), in: code) else { return nil }
            return String(code[keyRange])
        }
    }
}
