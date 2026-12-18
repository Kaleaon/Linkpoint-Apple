// Linkpoint for Apple — Pure-Swift Second Life LLMultiGesture v2 codec.
//
// Foundation-only value types and codec compiled into `LinkpointCore`
// (SwiftPM) as well as the Xcode app targets so parsing, serialization,
// step capping, wait clamping, and single-line sanitization are unit-tested
// without UIKit or `linkpoint_base`.
//
// Mirrors `Linkpoint-Android/core/src/main/kotlin/app/linkpoint/core/tools/GestureEngine.kt`.

import Foundation

/// One step inside a decoded Second Life gesture asset (`AssetType = 21`).
enum GestureStep: Equatable, Hashable, Sendable {
    case animation(name: String, assetId: UUID, stop: Bool = false)
    case sound(name: String, assetId: UUID)
    case chat(text: String)
    case wait(waitSeconds: Float, waitForAnimations: Bool = false, waitForTime: Bool = true)
}

/// A decoded Second Life `LLMultiGesture` asset (version 2).
struct GestureAsset: Equatable, Hashable, Sendable {
    var version: Int = GestureAssetCodec.version
    var key: Int = 0
    var mask: Int = 0
    var trigger: String = ""
    var replaceWith: String = ""
    var steps: [GestureStep] = []
}

/// Pure-Swift Second Life `LLMultiGesture` v2 parser and serializer.
enum GestureAssetCodec {
    static let version = 2
    static let maxSteps = 64
    static let maxWaitSeconds: Float = 30.0
    static let animFlagStop = 0x01
    static let waitFlagTime = 0x01
    static let waitFlagAllAnim = 0x02
    static let nullUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// Sanitizes single-line header and step text fields so embedded CR/LF
    /// characters cannot corrupt the line-delimited `LLMultiGesture` v2 format.
    static func sanitizeSingleLine(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Clamps a wait duration to `[0, maxWaitSeconds]`, mapping non-finite
    /// values (`NaN`, `±infinity`) to `0`.
    static func clampWaitSeconds(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), maxWaitSeconds)
    }

    /// Serializes a `GestureAsset` into the official Second Life
    /// `LLMultiGesture` v2 UTF-8 text payload, enforcing the 64-step cap,
    /// `0...30` wait-second clamping, and single-line text sanitization while
    /// preserving `asset.key` and `asset.mask`.
    static func serialize(_ asset: GestureAsset) -> Data {
        let normalizedSteps = asset.steps.filter { step in
            if case .chat(let text) = step {
                return !sanitizeSingleLine(text).isEmpty
            }
            return true
        }.prefix(maxSteps)

        var output = ""
        output.reserveCapacity(256)
        output += "\(version)\n"
        output += "\(asset.key)\n"
        output += "\(asset.mask)\n"
        output += "\(sanitizeSingleLine(asset.trigger))\n"
        output += "\(sanitizeSingleLine(asset.replaceWith))\n"
        output += "\(normalizedSteps.count)\n"

        for step in normalizedSteps {
            switch step {
            case .animation(let name, let assetId, let stop):
                let flags = stop ? animFlagStop : 0
                output += "0\n"
                output += "\(sanitizeSingleLine(name))\n"
                output += "\(assetId.uuidString.lowercased())\n"
                output += "\(flags)\n"
            case .sound(let name, let assetId):
                output += "1\n"
                output += "\(sanitizeSingleLine(name))\n"
                output += "\(assetId.uuidString.lowercased())\n"
                output += "0\n"
            case .chat(let text):
                output += "2\n"
                output += "\(sanitizeSingleLine(text))\n"
                output += "0\n"
            case .wait(let waitSeconds, let waitForAnimations, let waitForTime):
                let clamped = clampWaitSeconds(waitSeconds)
                let flags = (waitForTime ? waitFlagTime : 0)
                    | (waitForAnimations ? waitFlagAllAnim : 0)
                let encodedSeconds: Float = (flags == 0) ? 0 : clamped
                output += "3\n"
                output += "\(encodedSeconds)\n"
                output += "\(flags)\n"
            }
        }
        return Data(output.utf8)
    }

    /// Parses raw UTF-8 `LLMultiGesture` v2 bytes into a `GestureAsset`, or
    /// returns `nil` if the header is truncated or lacks a valid integer version.
    static func parse(_ rawData: Data) -> GestureAsset? {
        guard let text = String(data: rawData, encoding: .utf8) else { return nil }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count >= 6 else { return nil }

        guard let version = Int(lines[0].trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        let key = Int(lines[1].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let mask = Int(lines[2].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let trigger = lines[3].trimmingCharacters(in: .whitespacesAndNewlines)
        let replaceWith = lines[4].trimmingCharacters(in: .whitespacesAndNewlines)
        let rawCount = Int(lines[5].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let count = min(max(rawCount, 0), maxSteps)

        var idx = 6
        var steps: [GestureStep] = []
        steps.reserveCapacity(count)

        for _ in 0 ..< count {
            guard idx < lines.count,
                  let stepType = Int(lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)) else {
                break
            }
            idx += 1

            switch stepType {
            case 0: // Animation
                guard idx + 2 < lines.count else { idx = lines.count; break }
                let animName = lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                let animUuidStr = lines[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                let flagsStr = lines[idx + 2].trimmingCharacters(in: .whitespacesAndNewlines)
                idx += 3
                let animId = UUID(uuidString: animUuidStr) ?? nullUuid
                let flags = Int(flagsStr) ?? 0
                steps.append(.animation(name: animName, assetId: animId, stop: (flags & animFlagStop) != 0))

            case 1: // Sound
                guard idx + 2 < lines.count else { idx = lines.count; break }
                let soundName = lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                let soundUuidStr = lines[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                idx += 3 // skip flags line
                let soundId = UUID(uuidString: soundUuidStr) ?? nullUuid
                steps.append(.sound(name: soundName, assetId: soundId))

            case 2: // Chat
                guard idx + 1 < lines.count else { idx = lines.count; break }
                let chatText = lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                idx += 2 // skip flags line
                if !chatText.isEmpty {
                    steps.append(.chat(text: chatText))
                }

            case 3: // Wait
                guard idx + 1 < lines.count else { idx = lines.count; break }
                let waitStr = lines[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                let flagsStr = lines[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                idx += 2
                let rawWait = Float(waitStr) ?? 0
                let waitSec = clampWaitSeconds(rawWait)
                let flags = Int(flagsStr) ?? 0
                let waitForAnimations = (flags & waitFlagAllAnim) != 0
                let waitForTime = (flags & waitFlagTime) != 0 || (flags == 0 && waitSec > 0)
                steps.append(.wait(
                    waitSeconds: waitSec,
                    waitForAnimations: waitForAnimations,
                    waitForTime: waitForTime
                ))

            default:
                idx = lines.count
            }
        }

        return GestureAsset(
            version: version,
            key: key,
            mask: mask,
            trigger: trigger,
            replaceWith: replaceWith,
            steps: steps
        )
    }
}
