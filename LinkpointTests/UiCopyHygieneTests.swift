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

    private static let affectedSwiftUIViewFiles: [String] = [
        "Linkpoint/AssetStreamingView.swift",
        "Linkpoint/GraphicsSettingsView.swift",
        "Linkpoint/DiagnosticsViews.swift",
        "Linkpoint/LoginView.swift",
        "Linkpoint/LinkpointApp.swift",
        "Linkpoint/DirectorViews.swift",
        "Linkpoint/CameraView.swift",
        "Linkpoint/LindenPaymentModal.swift",
    ]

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

    /// Banned internal tracking codes, commit hashes, developer/collector names,
    /// C-ABI proposals, and internal Swift/C++ symbols that must never appear in
    /// user-facing UI strings.
    private static let bannedPatterns: [(label: String, pattern: String)] = [
        ("Joe-gated", #"(?i)Joe-gated"#),
        ("Joe's order", #"(?i)Joe's order"#),
        ("NET-03-STRM", #"NET-03-STRM"#),
        ("U-69 ticket tag", #"\b[DKO]-U69-\d+\b"#),
        ("U-series spec tag", #"\bU-(?:66|67|68|69|73)\b"#),
        ("be19cf5b commit hash", #"(?i)\bbe19cf5b\b"#),
        ("c6c98df0 commit hash", #"(?i)\bc6c98df0\b"#),
        ("O116/O115/O181 ticket", #"\bO(?:115|116)\.\d+\b|\bO181-\d+\b"#),
        ("D66/D77 spec tag", #"\bD(?:66|77)\.\d+\b"#),
        ("C-ABI streaming/motion symbol", #"\blp_(?:streaming|motion)_[a-z_]+\b"#),
        ("CameraFloaterSliderRanges", #"CameraFloaterSliderRanges"#),
        ("mThirdPersonHeadOffset", #"mThirdPersonHeadOffset"#),
        ("RenderVolumeLODFactor", #"RenderVolumeLODFactor"#),
        ("LOGIN · 4010", #"LOGIN\s*·\s*4010"#),
        ("Internal collector name Tinker", #"\bTinker\b"#),
        ("Internal host Vercel", #"\bVercel\b"#),
        ("pay-price request verb", #"(?i)pay-price request verb"#),
        ("mirror cycle / seed jargon", #"(?i)mirror cycle|cycle-28|linux-seed|linkpoint-pc"#),
        ("login milestone placeholder", #"(?i)this cycle is the login milestone"#),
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

        var violations: [String] = []
        var missingKeys: [String] = []

        for relativePath in Self.affectedSwiftUIViewFiles {
            let fileURL = Self.repoRootURL.appendingPathComponent(relativePath)
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            let stripped = Self.stripComments(from: source)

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

            for key in Self.extractReferencedLocalizationKeys(from: stripped) {
                if catalogStrings[key] == nil {
                    missingKeys.append("\(relativePath): missing localization key '\(key)'")
                }
            }
        }

        XCTAssertTrue(
            violations.isEmpty,
            "Affected SwiftUI views contain banned engineering jargon in user strings:\n\(violations.joined(separator: "\n"))"
        )
        XCTAssertTrue(
            missingKeys.isEmpty,
            "Affected SwiftUI views reference keys missing from Localizable.xcstrings:\n\(missingKeys.joined(separator: "\n"))"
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
        ]
        for sample in samples {
            XCTAssertFalse(
                Self.findBannedMatches(in: sample).isEmpty,
                "Expected banned-jargon scanner to flag sample: \(sample)"
            )
        }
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

    private static func findBannedMatches(in text: String) -> [String] {
        var found: [String] = []
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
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
        let range = NSRange(code.startIndex..<code.endIndex, in: code)
        return regex.matches(in: code, range: range).compactMap { match in
            guard let keyRange = Range(match.range(at: 1), in: code) else { return nil }
            return String(code[keyRange])
        }
    }
}
