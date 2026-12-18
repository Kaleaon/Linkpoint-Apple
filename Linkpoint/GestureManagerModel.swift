// Linkpoint for iOS — Pure-Swift gesture manager model, Second Life Gesture v2
// asset decoder/encoder, and list filtering/editing rules.
//
// Zero UIKit/SwiftUI/linkpoint_base imports so this file compiles and runs unit
// tests directly inside `LinkpointCore` via SwiftPM on both macOS and Linux.

import Foundation

/// Ordered step payload inside a Second Life v2 gesture asset (`LLMultiGesture`).
enum GestureStepKind: Equatable, Hashable, Sendable {
    /// Step type 0: start or stop an animation (`ANIM_FLAG_STOP = 0x1`).
    case animation(name: String, assetId: UUID, isStop: Bool)
    /// Step type 1: trigger a sound asset.
    case sound(name: String, assetId: UUID, flags: UInt32)
    /// Step type 2: speak a line of local chat.
    case chat(text: String, flags: UInt32)
    /// Step type 3: pause for `seconds` (`WAIT_FLAG_TIME = 0x1`) and/or until
    /// animations finish (`WAIT_FLAG_ALL_ANIM = 0x2`).
    case wait(seconds: Double, waitForAnimations: Bool)

    var stepTypeCode: Int {
        switch self {
        case .animation: return 0
        case .sound: return 1
        case .chat: return 2
        case .wait: return 3
        }
    }
}

/// One identifiable step in a gesture's ordered playback sequence.
struct GestureStep: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    var kind: GestureStepKind

    init(id: UUID = UUID(), kind: GestureStepKind) {
        self.id = id
        self.kind = kind
    }

    static let nullUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    static func defaultChat() -> GestureStep {
        GestureStep(kind: .chat(text: "", flags: 0))
    }

    static func defaultAnimation(name: String = "", assetId: UUID = GestureStep.nullUuid) -> GestureStep {
        GestureStep(kind: .animation(name: name, assetId: assetId, isStop: false))
    }

    static func defaultSound(name: String = "", assetId: UUID = GestureStep.nullUuid) -> GestureStep {
        GestureStep(kind: .sound(name: name, assetId: assetId, flags: 0))
    }

    static func defaultWait(seconds: Double = 1.0) -> GestureStep {
        GestureStep(kind: .wait(seconds: seconds, waitForAnimations: false))
    }
}

/// Decoded Second Life Gesture v2 asset document.
struct GestureAssetDocument: Equatable, Sendable {
    static let currentVersion = 2

    var version: Int
    var key: Int
    var mask: UInt32
    var trigger: String
    var replaceText: String
    var steps: [GestureStep]

    init(
        version: Int = GestureAssetDocument.currentVersion,
        key: Int = 0,
        mask: UInt32 = 0,
        trigger: String = "",
        replaceText: String = "",
        steps: [GestureStep] = []
    ) {
        self.version = version
        self.key = key
        self.mask = mask
        self.trigger = trigger
        self.replaceText = replaceText
        self.steps = steps
    }
}

/// Errors thrown when decoding a malformed Second Life Gesture v2 asset.
enum GestureAssetCodecError: LocalizedError, Equatable, Sendable {
    case emptyPayload
    case invalidHeader(String)
    case unsupportedVersion(Int)
    case truncatedStep(index: Int, detail: String)
    case unknownStepType(Int)

    var errorDescription: String? {
        switch self {
        case .emptyPayload:
            return "Gesture asset payload is empty."
        case .invalidHeader(let detail):
            return "Invalid gesture asset header: \(detail)"
        case .unsupportedVersion(let version):
            return "Unsupported gesture asset version \(version) (expected version 2)."
        case .truncatedStep(let index, let detail):
            return "Gesture step \(index + 1) is incomplete: \(detail)"
        case .unknownStepType(let raw):
            return "Gesture asset contains an unknown step type (\(raw))."
        }
    }
}

/// Pure-Swift Second Life Gesture v2 text asset decoder and encoder, matching
/// `LLMultiGesture::deserialize` and `LLMultiGesture::serialize`.
enum GestureAssetCodec {
    static let animFlagStop: UInt32 = 0x1
    static let waitFlagTime: UInt32 = 0x1
    static let waitFlagAllAnim: UInt32 = 0x2
    private static let stepEofCode = 4
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    static func decode(_ data: Data) throws -> GestureAssetDocument {
        guard !data.isEmpty else {
            throw GestureAssetCodecError.emptyPayload
        }
        let rawText = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = rawText.components(separatedBy: "\n")
        guard lines.count >= 6 else {
            throw GestureAssetCodecError.invalidHeader("Expected at least 6 header lines.")
        }

        let versionLine = lines[0].trimmingCharacters(in: .whitespaces)
        guard let version = Int(versionLine) else {
            throw GestureAssetCodecError.invalidHeader("Missing version number.")
        }
        guard version == GestureAssetDocument.currentVersion else {
            throw GestureAssetCodecError.unsupportedVersion(version)
        }

        guard let key = Int(lines[1].trimmingCharacters(in: .whitespaces)) else {
            throw GestureAssetCodecError.invalidHeader("Invalid key code.")
        }
        guard let mask = UInt32(lines[2].trimmingCharacters(in: .whitespaces)) else {
            throw GestureAssetCodecError.invalidHeader("Invalid modifier mask.")
        }
        let trigger = lines[3]
        let replaceText = lines[4]
        guard let stepCount = Int(lines[5].trimmingCharacters(in: .whitespaces)), stepCount >= 0 else {
            throw GestureAssetCodecError.invalidHeader("Invalid step count.")
        }

        var cursor = 6
        var steps: [GestureStep] = []
        steps.reserveCapacity(stepCount)

        func nextLine(stepIndex: Int, field: String) throws -> String {
            guard cursor < lines.count else {
                throw GestureAssetCodecError.truncatedStep(index: stepIndex, detail: "missing \(field)")
            }
            let value = lines[cursor]
            cursor += 1
            return value
        }

        for index in 0 ..< stepCount {
            let typeLine = try nextLine(stepIndex: index, field: "step type")
                .trimmingCharacters(in: .whitespaces)
            guard let stepType = Int(typeLine) else {
                throw GestureAssetCodecError.truncatedStep(index: index, detail: "invalid step type '\(typeLine)'")
            }
            if stepType == stepEofCode {
                break
            }

            switch stepType {
            case 0:
                let animName = try nextLine(stepIndex: index, field: "animation name")
                let assetRaw = try nextLine(stepIndex: index, field: "animation asset UUID")
                    .trimmingCharacters(in: .whitespaces)
                let flagsRaw = try nextLine(stepIndex: index, field: "animation flags")
                    .trimmingCharacters(in: .whitespaces)
                let assetId = UUID(uuidString: assetRaw) ?? GestureStep.nullUuid
                let flags = UInt32(flagsRaw) ?? 0
                let isStop = (flags & animFlagStop) != 0
                steps.append(GestureStep(kind: .animation(name: animName, assetId: assetId, isStop: isStop)))

            case 1:
                let soundName = try nextLine(stepIndex: index, field: "sound name")
                let assetRaw = try nextLine(stepIndex: index, field: "sound asset UUID")
                    .trimmingCharacters(in: .whitespaces)
                let flagsRaw = try nextLine(stepIndex: index, field: "sound flags")
                    .trimmingCharacters(in: .whitespaces)
                let assetId = UUID(uuidString: assetRaw) ?? GestureStep.nullUuid
                let flags = UInt32(flagsRaw) ?? 0
                steps.append(GestureStep(kind: .sound(name: soundName, assetId: assetId, flags: flags)))

            case 2:
                let chatText = try nextLine(stepIndex: index, field: "chat text")
                let flagsRaw = try nextLine(stepIndex: index, field: "chat flags")
                    .trimmingCharacters(in: .whitespaces)
                let flags = UInt32(flagsRaw) ?? 0
                steps.append(GestureStep(kind: .chat(text: chatText, flags: flags)))

            case 3:
                let secondsRaw = try nextLine(stepIndex: index, field: "wait seconds")
                    .trimmingCharacters(in: .whitespaces)
                let flagsRaw = try nextLine(stepIndex: index, field: "wait flags")
                    .trimmingCharacters(in: .whitespaces)
                let seconds = max(0, Double(secondsRaw) ?? 0)
                let flags = UInt32(flagsRaw) ?? waitFlagTime
                let waitForAnimations = (flags & waitFlagAllAnim) != 0
                steps.append(GestureStep(kind: .wait(seconds: seconds, waitForAnimations: waitForAnimations)))

            default:
                throw GestureAssetCodecError.unknownStepType(stepType)
            }
        }

        return GestureAssetDocument(
            version: version,
            key: key,
            mask: mask,
            trigger: trigger,
            replaceText: replaceText,
            steps: steps
        )
    }

    static func encode(_ document: GestureAssetDocument) -> Data {
        var lines: [String] = []
        lines.append("\(GestureAssetDocument.currentVersion)")
        lines.append("\(document.key)")
        lines.append("\(document.mask)")
        lines.append(sanitizeSingleLine(document.trigger))
        lines.append(sanitizeSingleLine(document.replaceText))
        lines.append("\(document.steps.count)")

        for step in document.steps {
            switch step.kind {
            case .animation(let name, let assetId, let isStop):
                lines.append("0")
                lines.append(sanitizeSingleLine(name))
                lines.append(assetId.uuidString.lowercased())
                lines.append("\(isStop ? animFlagStop : 0)")

            case .sound(let name, let assetId, let flags):
                lines.append("1")
                lines.append(sanitizeSingleLine(name))
                lines.append(assetId.uuidString.lowercased())
                lines.append("\(flags)")

            case .chat(let text, let flags):
                lines.append("2")
                lines.append(sanitizeSingleLine(text))
                lines.append("\(flags)")

            case .wait(let seconds, let waitForAnimations):
                let clampedSeconds = seconds.isFinite ? max(0, seconds) : 0
                var flags: UInt32 = 0
                if clampedSeconds > 0 || !waitForAnimations {
                    flags |= waitFlagTime
                }
                if waitForAnimations {
                    flags |= waitFlagAllAnim
                }
                lines.append("3")
                lines.append(String(format: "%.2f", locale: posixLocale, clampedSeconds))
                lines.append("\(flags)")
            }
        }

        let serialized = lines.joined(separator: "\n") + "\n"
        return Data(serialized.utf8)
    }

    private static func sanitizeSingleLine(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }
}

/// Active-state filter mode in `GesturesView`.
enum GestureListFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case activeOnly

    var id: String { rawValue }
}

/// Pure filtering, sanitization, and save-gating rules for the gestures manager and editor.
enum GestureManagerLogic {
    static let maxGestureNameLength = 63

    static func filter(
        _ gestures: [TextModeGesture],
        searchQuery: String,
        filter: GestureListFilter
    ) -> [TextModeGesture] {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return gestures.filter { gesture in
            if filter == .activeOnly && !gesture.isActive {
                return false
            }
            guard !trimmedQuery.isEmpty else { return true }
            return gesture.name.localizedCaseInsensitiveContains(trimmedQuery)
                || gesture.trigger.localizedCaseInsensitiveContains(trimmedQuery)
                || gesture.replaceText.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    static func sanitizedGestureName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "New Gesture" : trimmed
        return String(base.prefix(maxGestureNameLength))
    }

    static func canSave(
        isCreate: Bool,
        name: String,
        canOwnerModify: Bool,
        isSaving: Bool,
        isLoading: Bool,
        hasRequiredCapability: Bool
    ) -> Bool {
        guard !isSaving, !isLoading, hasRequiredCapability else { return false }
        if !isCreate && !canOwnerModify {
            return false
        }
        return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func moveStep(
        in steps: inout [GestureStep],
        fromIndex: Int,
        toIndex: Int
    ) {
        guard steps.indices.contains(fromIndex),
              steps.indices.contains(toIndex),
              fromIndex != toIndex else {
            return
        }
        let item = steps.remove(at: fromIndex)
        steps.insert(item, at: toIndex)
    }
}
