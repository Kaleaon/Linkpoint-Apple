// DisplayScaleAuditTests.swift — Static regression guard ensuring deprecated
// `UIScreen.main` lookups never return to `Linkpoint/` and that Metal viewport
// views retain scene-aware display-scale refresh hooks.

import Foundation
import XCTest

final class DisplayScaleAuditTests: XCTestCase {
    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func linkpointDirectory() -> URL {
        repoRoot().appendingPathComponent("Linkpoint", isDirectory: true)
    }

    private func allLinkpointSwiftSources() throws -> [(name: String, content: String)] {
        let dir = linkpointDirectory()
        let entries = try FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        return try entries
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { (name: $0.lastPathComponent, content: try String(contentsOf: $0, encoding: .utf8)) }
    }

    /// Strips `//` line comments and nested `/* ... */` block comments from Swift
    /// source while preserving line breaks so reported line numbers stay exact.
    static func stripComments(from source: String) -> String {
        var result = ""
        result.reserveCapacity(source.count)

        let chars = Array(source)
        let count = chars.count
        var index = 0
        var blockCommentDepth = 0
        var inLineComment = false
        var inString = false

        while index < count {
            let current = chars[index]
            let next: Character? = (index + 1 < count) ? chars[index + 1] : nil

            if inLineComment {
                if current == "\n" {
                    inLineComment = false
                    result.append("\n")
                }
                index += 1
                continue
            }

            if blockCommentDepth > 0 {
                if current == "/", next == "*" {
                    blockCommentDepth += 1
                    index += 2
                    continue
                }
                if current == "*", next == "/" {
                    blockCommentDepth -= 1
                    index += 2
                    continue
                }
                if current == "\n" {
                    result.append("\n")
                }
                index += 1
                continue
            }

            if inString {
                result.append(current)
                if current == "\\", let escaped = next {
                    result.append(escaped)
                    index += 2
                    continue
                }
                if current == "\"" {
                    inString = false
                }
                index += 1
                continue
            }

            if current == "/", next == "/" {
                inLineComment = true
                index += 2
                continue
            }

            if current == "/", next == "*" {
                blockCommentDepth = 1
                index += 2
                continue
            }

            if current == "\"" {
                inString = true
            }

            result.append(current)
            index += 1
        }

        return result
    }

    static func findDeprecatedUIScreenMainCalls(
        in sources: [(name: String, content: String)]
    ) -> [String] {
        var violations: [String] = []
        for source in sources {
            let stripped = stripComments(from: source.content)
            let lines = stripped.components(separatedBy: .newlines)
            for (index, line) in lines.enumerated() where line.contains("UIScreen.main") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                violations.append("\(source.name):\(index + 1): \(trimmed)")
            }
        }
        return violations
    }

    func testNoDeprecatedUIScreenMainCallsInLinkpointSources() throws {
        let sources = try allLinkpointSwiftSources()
        XCTAssertFalse(sources.isEmpty, "Expected Linkpoint/*.swift sources to be discovered")

        let violations = Self.findDeprecatedUIScreenMainCalls(in: sources)
        XCTAssertTrue(
            violations.isEmpty,
            "Found deprecated UIScreen.main usage(s) in Linkpoint/: \(violations.joined(separator: "; "))"
        )
    }

    func testScannerDetectsActiveCallsAndIgnoresComments() {
        let sample = """
        // UIScreen.main.scale in line comment is allowed
        /* UIScreen.main.scale in block comment is allowed */
        let good = window?.windowScene?.screen.scale ?? 2.0 // UIScreen.main
        let bad = UIScreen.main.scale
        """
        let violations = Self.findDeprecatedUIScreenMainCalls(
            in: [(name: "Sample.swift", content: sample)]
        )
        XCTAssertEqual(violations, ["Sample.swift:4: let bad = UIScreen.main.scale"])
    }

    func testMetalHostViewsRegisterForDisplayScaleTraitChanges() throws {
        let requiredFiles = [
            "FilamentMetalView.swift",
            "WorldAccessibility.swift",
            "FilamentWorldRenderEngine.swift",
        ]
        for fileName in requiredFiles {
            let url = linkpointDirectory().appendingPathComponent(fileName)
            let content = try String(contentsOf: url, encoding: .utf8)
            XCTAssertTrue(
                content.contains("registerForTraitChanges([UITraitDisplayScale.self])"),
                "\(fileName) must register for UITraitDisplayScale changes"
            )
            XCTAssertTrue(
                content.contains("override func didMoveToWindow()"),
                "\(fileName) must override didMoveToWindow() to refresh scale on window attachment"
            )
        }
    }
}
