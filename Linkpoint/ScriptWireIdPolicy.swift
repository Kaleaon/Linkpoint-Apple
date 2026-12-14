import Foundation

// Mirror cycle 590 (iOS): ScriptAnswerYes /
// ScriptControlChange wire-ID contract.
//
// Origin: Android PR #800 (65dcc304) corrected two wire
// IDs against the official message_template.msg:
//   ScriptAnswerYes     Low 189 -> Low 132
//     NotTrusted, Unencoded, wire 0xFFFF0084
//   ScriptControlChange Low 193 -> Low 189
//     Trusted, Unencoded, wire 0xFFFF00BD
// Low 193 is RevokePermissions, and Low 189 is
// ScriptControlChange itself - so the old Android table
// answered permission prompts with the control-change
// ID and listened for control changes on the revoke ID.
//
// iOS audit at 701c712d: code search for
// ScriptAnswerYes and ScriptControlChange both return
// zero hits - this shell carries no Msg/message-ID
// table and no copy of the defect. Credited, not
// duplicated: NotificationCenterPolicy owns the
// script-permission prompt surface (permission labels,
// grant = full requested bitmask / deny = 0 via
// scriptAnswerBits, caution copy) but no wire IDs.
// This policy pins the correct IDs, their neighbours,
// body layouts, and legacy-wrong-ID rejection as test
// vectors, so live wiring (base session bridge) cannot
// re-import the Android mistake.
//
// Neighbours pinned from the same template region:
// ScriptQuestion Low 188 (inbound prompt),
// ForceScriptControlRelease Low 192 (NotTrusted,
// Unencoded, outbound), RevokePermissions Low 193
// (NotTrusted, Unencoded, outbound).
//
// Body layouts (message_template.msg):
// - ScriptAnswerYes: AgentData Single (AgentID LLUUID,
//   SessionID LLUUID) + Data Single (TaskID LLUUID,
//   ItemID LLUUID, Questions S32) = 68 bytes, Questions
//   at offset 64.
// - ScriptControlChange: Data Variable, each entry
//   TakeControls BOOL + Controls U32 + PassToAgent
//   BOOL = 6 bytes, preceded by the variable-block
//   count byte.
//
// iOS parameters (translation, not copy): touch,
// single-window, safe areas, strict lifecycle. The
// permission prompt is a sheet with 44pt Grant/Deny
// targets inside the safe area; a ScriptQuestion that
// arrives while the scene is not active is held and
// presented on activation - never auto-granted, and
// dismissing the sheet denies (bits 0), matching
// NotificationCenterPolicy. Script-captured controls
// route touch locomotion by PassToAgent: captured
// without pass-through suppresses local touch
// locomotion, captured with pass-through lets it apply
// alongside. Capture state survives backgrounding
// locally and is re-applied on foreground; nothing is
// sent from the background. No entitlement is claimed;
// the same vectors govern device and simulator slices
// (iosArm64 / iosSimulatorArm64). UNVERIFIED-ON-APPLE.

enum ScriptWireIdPolicy {
    struct Message: Equatable, Sendable {
        var name: String
        var lowNumber: UInt16
        var viewerOutbound: Bool
        var wireId: UInt32 { 0xFFFF_0000 | UInt32(lowNumber) }
        var wireBytes: [UInt8] {
            [0xFF, 0xFF, UInt8(lowNumber >> 8), UInt8(lowNumber & 0xFF)]
        }
    }

    // NotTrusted, Unencoded. Viewer -> simulator reply
    // to a ScriptQuestion permission prompt.
    static let scriptAnswerYes = Message(
        name: "ScriptAnswerYes", lowNumber: 132, viewerOutbound: true
    )
    // Inbound permission prompt the answer replies to.
    static let scriptQuestion = Message(
        name: "ScriptQuestion", lowNumber: 188, viewerOutbound: false
    )
    // Trusted, Unencoded. Simulator -> viewer notice
    // that a script took or released avatar controls.
    // Never sent by the viewer.
    static let scriptControlChange = Message(
        name: "ScriptControlChange", lowNumber: 189, viewerOutbound: false
    )
    // NotTrusted, Unencoded, outbound.
    static let forceScriptControlRelease = Message(
        name: "ForceScriptControlRelease", lowNumber: 192, viewerOutbound: true
    )
    // NotTrusted, Unencoded, outbound. This - not
    // ScriptControlChange - is Low 193.
    static let revokePermissions = Message(
        name: "RevokePermissions", lowNumber: 193, viewerOutbound: true
    )

    static let table: [Message] = [
        scriptAnswerYes, scriptQuestion, scriptControlChange,
        forceScriptControlRelease, revokePermissions,
    ]

    static func wireId(lowNumber: UInt16) -> UInt32? {
        guard lowNumber != 0 else { return nil }
        return 0xFFFF_0000 | UInt32(lowNumber)
    }

    static func classify(wireId: UInt32) -> Message? {
        table.first { $0.wireId == wireId }
    }

    // The two legacy-wrong values from the Android
    // defect, rejected in context: Low 189 as an answer
    // ID is ScriptControlChange, Low 193 as a
    // control-change ID is RevokePermissions.
    static func isValidAnswerWireId(_ wireId: UInt32) -> Bool {
        wireId == scriptAnswerYes.wireId
    }

    static func isValidControlChangeWireId(_ wireId: UInt32) -> Bool {
        wireId == scriptControlChange.wireId
    }

    // MARK: Body layouts

    static let answerBodyByteCount = 68
    static let answerQuestionsOffset = 64
    static let controlEntryByteCount = 6

    /// Variable block: count byte + 6 bytes per entry.
    /// nil for a negative count.
    static func controlChangeBodyByteCount(entryCount: Int) -> Int? {
        guard entryCount >= 0 else { return nil }
        return 1 + entryCount * controlEntryByteCount
    }

    // MARK: iOS prompt / touch routing

    static let minimumTouchTarget: Double = 44

    enum PromptRoute: Equatable, Sendable {
        case presentSheet
        case holdUntilSceneActive
    }

    /// A prompt never presents (and is never answered)
    /// from a non-active scene.
    static func promptRoute(sceneActive: Bool) -> PromptRoute {
        sceneActive ? .presentSheet : .holdUntilSceneActive
    }

    enum AnswerRoute: Equatable, Sendable {
        case send(wireId: UInt32)
        case holdUntilSceneActive
    }

    /// Grant and deny both travel as ScriptAnswerYes
    /// Low 132; only the Questions bits differ (grant =
    /// requested mask, deny/dismiss = 0, per
    /// NotificationCenterPolicy.scriptAnswerBits).
    static func answerRoute(sceneActive: Bool) -> AnswerRoute {
        sceneActive
            ? .send(wireId: scriptAnswerYes.wireId)
            : .holdUntilSceneActive
    }

    enum TouchRoute: Equatable, Sendable {
        case localLocomotion
        case suppressedByScriptCapture
        case passThroughAlongsideCapture
    }

    static func touchRoute(captured: Bool, passToAgent: Bool) -> TouchRoute {
        if !captured { return .localLocomotion }
        return passToAgent
            ? .passThroughAlongsideCapture
            : .suppressedByScriptCapture
    }
}
