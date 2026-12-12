// RadarParity.swift — Radar parity core rules, iOS shell-side mirror
// (mirror cycle 184, Android c1c850b5 "feat(chat): add slash command
// support to composer", 2026-12-05T21:53:03Z, parent 591704cf, tree
// verified from the remote compare via gh.py: 16 files, +2227/-111;
// authoritative audit: hidden_files/s474-c1c850b5-audit.md).
//
// The iOS shell so far has LoginView + SessionBridge +
// AnimeshPreferences + SignerGate — NO chat/map/radar UI exists yet,
// so this file lands the portable core rules as testable pure Swift
// units (the cycle-180/181 pattern: contract + pure units where no
// surface exists), NOT a fake UI. The live wiring — a radar/map view,
// a chat composer hook, and the session sends — is the renderer/UI
// remainder, recorded in docs/RADAR-PARITY-IOS.md.
//
// iOS parameters honoured: pure value types, Foundation only — no UI,
// no network, no entitlements, no linkpoint_base import (the shell's
// NearbyAvatar/Friend types live in the base framework; this file
// defines its own minimal radar models so it compiles in
// LinkpointCore). Every wire codec is pinned VERBATIM from the
// Lumiya-heritage pins in the s474 audit — never re-invented.
//
// UNVERIFIED-ON-APPLE: no Xcode compile here — Apple proof pending;
// the Appetize run is the Apple loop's read, not this leg's.

import Foundation

// MARK: - Chat ranges (ChatFromViewer type byte)

/// Local chat transmission range modes, mirroring Android
/// `LocalChatRange` (WorldChatBar.kt:79-87): SAY = 1, SHOUT = 2,
/// WHISPER = 0 — the `ChatFromViewer` type byte.
enum RadarChatRange: Int {
    case whisper = 0
    case say = 1
    case shout = 2
}

// MARK: - Slash commands

/// Structured Lumiya / Second Life local-chat slash-command action,
/// mirroring Android `SlashCommandAction` (WorldChatBar.kt, c1c850b5).
/// The shell parses only; the session performs the side effects.
enum SlashCommandAction: Equatable {
    case teleportLocalCoords(x: Float, y: Float, z: Float?)
    case teleportDestination(regionName: String, x: Float, y: Float, z: Float)
    case teleportHome
    case setHomeHere
    case createLandmarkHere(name: String?)
    case followResident(query: String)
    case stopAutoPilot
    case lookAtResident(query: String)
    case sendChat(message: String, chatType: Int, channel: Int)
}

/// Pure slash-command parser, mirroring Android
/// `parseViewerSlashCommand` + `parseLocalChatCommand` +
/// `parseTeleportCommandArg` (WorldChatBar.kt, c1c850b5) exactly —
/// including the fallthroughs: a command word with unexpected args
/// (`/home extra`) falls through to verbatim chat, and an unknown
/// `/word` is chat, never an error. `nil` means "nothing happened"
/// (blank line, or a command with a missing required argument) and
/// the composer keeps the text.
enum SlashCommandParser {

    static func parse(_ raw: String, range: RadarChatRange = .say) -> SlashCommandAction? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        if !trimmed.hasPrefix("/") {
            return .sendChat(message: trimmed, chatType: range.rawValue, channel: 0)
        }

        let cmdToken: String
        let argText: String
        if let spaceIdx = trimmed.firstIndex(of: " ") {
            cmdToken = String(trimmed[trimmed.index(after: trimmed.startIndex)..<spaceIdx]).lowercased()
            argText = String(trimmed[trimmed.index(after: spaceIdx)...]).trimmingCharacters(in: .whitespaces)
        } else {
            cmdToken = String(trimmed.dropFirst()).lowercased()
            argText = ""
        }

        switch cmdToken {
        case "home", "gth":
            if argText.isEmpty { return .teleportHome }
        case "sethome":
            if argText.isEmpty { return .setHomeHere }
        case "stop":
            if argText.isEmpty { return .stopAutoPilot }
        case "landmark", "lm":
            return .createLandmarkHere(name: argText.isEmpty ? nil : argText)
        case "follow":
            if argText.isEmpty { return nil }
            return .followResident(query: argText)
        case "lookat":
            if argText.isEmpty { return nil }
            return .lookAtResident(query: argText)
        case "shout":
            if argText.isEmpty { return nil }
            return .sendChat(message: argText, chatType: RadarChatRange.shout.rawValue, channel: 0)
        case "whisper":
            if argText.isEmpty { return nil }
            return .sendChat(message: argText, chatType: RadarChatRange.whisper.rawValue, channel: 0)
        case "say":
            if argText.isEmpty { return nil }
            return .sendChat(message: argText, chatType: RadarChatRange.say.rawValue, channel: 0)
        case "tp", "teleport":
            if argText.isEmpty { return nil }
            return parseTeleportCommandArg(argText)
        default:
            break
        }

        // Fallthrough: parseLocalChatCommand — a leading /<int> is a
        // channel selector, anything else is verbatim chat.
        return parseLocalChatCommandFallback(trimmed, range: range)
    }

    private static func parseLocalChatCommandFallback(_ trimmed: String, range: RadarChatRange) -> SlashCommandAction? {
        if trimmed.hasPrefix("/") {
            if let spaceIdx = trimmed.firstIndex(of: " ") {
                let channelToken = String(trimmed[trimmed.index(after: trimmed.startIndex)..<spaceIdx])
                if let channel = Int(channelToken) {
                    let body = String(trimmed[trimmed.index(after: spaceIdx)...]).trimmingCharacters(in: .whitespaces)
                    if body.isEmpty { return nil }
                    return .sendChat(message: body, chatType: range.rawValue, channel: channel)
                }
            } else if trimmed.count > 1, Int(String(trimmed.dropFirst())) != nil {
                // Bare channel prefix (e.g. "/1") with no message body
                // must not fall back to channel 0.
                return nil
            }
        }
        return .sendChat(message: trimmed, chatType: range.rawValue, channel: 0)
    }

    private static func parseTeleportCommandArg(_ argText: String) -> SlashCommandAction? {
        // 1. Full SLurl or hop:// URI first.
        if argText.range(of: "://", options: .caseInsensitive) != nil,
           let dest = SlurlParser.parseUrl(argText) {
            return .teleportDestination(
                regionName: dest.region, x: Float(dest.x), y: Float(dest.y), z: Float(dest.z))
        }

        // 2. Numeric local coordinates: "/tp 128 128 30", "/tp 128,128,30",
        // "/tp 128/128/30", or "/tp 128 128".
        let numericTokens = argText.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "/" })
            .map(String.init).filter { !$0.isEmpty }
        let numericValues = numericTokens.compactMap { Float($0) }
        if (2...3).contains(numericTokens.count), numericValues.count == numericTokens.count {
            return .teleportLocalCoords(
                x: numericValues[0], y: numericValues[1],
                z: numericValues.count > 2 ? numericValues[2] : nil)
        }

        // 3. "RegionName/x/y/z" or "RegionName/x/y".
        if argText.contains("/") {
            let slashParts = argText.split(separator: "/", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if slashParts.count >= 3,
               let maybeX = Float(slashParts[1]), let maybeY = Float(slashParts[2]) {
                let maybeZ: Float = slashParts.count > 3 ? (Float(slashParts[3]) ?? 25) : 25
                return .teleportDestination(regionName: slashParts[0], x: maybeX, y: maybeY, z: maybeZ)
            }
        }

        // 4. "RegionName x y [z]" where the trailing 2 or 3 tokens are numeric.
        let spaceTokens = argText.split(whereSeparator: \.isWhitespace).map(String.init).filter { !$0.isEmpty }
        if spaceTokens.count >= 3 {
            let last = Float(spaceTokens[spaceTokens.count - 1])
            let prev = Float(spaceTokens[spaceTokens.count - 2])
            let prev2 = spaceTokens.count >= 4 ? Float(spaceTokens[spaceTokens.count - 3]) : nil
            if let last, let prev, let prev2 {
                let regionName = spaceTokens[0..<(spaceTokens.count - 3)].joined(separator: " ")
                if !regionName.isEmpty {
                    return .teleportDestination(regionName: regionName, x: prev2, y: prev, z: last)
                }
            } else if let last, let prev {
                let regionName = spaceTokens[0..<(spaceTokens.count - 2)].joined(separator: " ")
                if !regionName.isEmpty {
                    return .teleportDestination(regionName: regionName, x: prev, y: last, z: 25)
                }
            }
        }

        // 5. Otherwise a region name at the default center (128, 128, 25).
        return .teleportDestination(regionName: argText, x: 128, y: 128, z: 25)
    }
}

// MARK: - Teleport history (Back / Forward)

// One departure/arrival snapshot in the session's Teleport Back /
// Forward navigation stack: the canonical public
// `TeleportHistoryEntry` in McpControlTeleportUiPolicy.swift
// (identical fields/labels). The duplicate internal struct that
// lived here was removed in mirror cycle 468 — it caused an
// invalid-redeclaration compile failure (Appetize run
// 48907154037); no caller mutated fields, so the public var
// contract is a drop-in for RadarParity + RadarParityTests.

/// Session-scoped Teleport Back / Forward navigation state (Lumiya /
/// Official Viewer parity), mirroring Android `TeleportHistoryState`
/// + `recordDepartureForHistory` / `teleportBack` / `teleportForward`
/// (ViewerSession.kt, c1c850b5).
struct TeleportHistoryState: Equatable {
    /// Cap on either stack (Android: `takeLast(32)`).
    static let maxEntries = 32
    /// A departure within 1 m of the last recorded one is a dedupe,
    /// not a new step — but it still clears the forward stack.
    static let dedupeDistanceMetres: Float = 1

    var backStack: [TeleportHistoryEntry] = []
    var forwardStack: [TeleportHistoryEntry] = []

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    /// Record a departure: push the snapshot, cap at 32, clear the
    /// forward stack. A dedupe (same region handle, within 1 m on
    /// every axis) clears forward only.
    mutating func recordDeparture(_ snapshot: TeleportHistoryEntry) {
        if let last = backStack.last,
           last.regionHandle == snapshot.regionHandle,
           abs(last.x - snapshot.x) < Self.dedupeDistanceMetres,
           abs(last.y - snapshot.y) < Self.dedupeDistanceMetres,
           abs(last.z - snapshot.z) < Self.dedupeDistanceMetres {
            forwardStack = []
        } else {
            backStack = Array((backStack + [snapshot]).suffix(Self.maxEntries))
            forwardStack = []
        }
    }

    /// One step backward. Returns the destination, or nil when the
    /// back stack is empty. NOTE (audit follow-up 3): like Android,
    /// the stacks mutate BEFORE the teleport attempt — a failed
    /// attempt still consumes the step. Recorded, not fixed here.
    mutating func stepBack(current: TeleportHistoryEntry?) -> TeleportHistoryEntry? {
        guard let target = backStack.last else { return nil }
        backStack.removeLast()
        if let current {
            forwardStack = Array((forwardStack + [current]).suffix(Self.maxEntries))
        }
        return target
    }

    /// One step forward, symmetric with `stepBack` (same
    /// mutate-before-attempt note as above).
    mutating func stepForward(current: TeleportHistoryEntry?) -> TeleportHistoryEntry? {
        guard let target = forwardStack.last else { return nil }
        forwardStack.removeLast()
        if let current {
            backStack = Array((backStack + [current]).suffix(Self.maxEntries))
        }
        return target
    }
}

// MARK: - Auto-Pilot walk-to & Follow-Avatar

/// Session-level Auto-Pilot / Follow-Avatar movement controller
/// state, mirroring Android `AutoPilotState` (Models.kt, c1c850b5).
enum AutoPilotState: Equatable {
    case idle
    case walkingTo(label: String, targetX: Float, targetY: Float, targetZ: Float, distanceMetres: Float)
    case following(targetId: UUID, targetName: String, distanceMetres: Float)
}

/// One tick's movement output: the `setMovement` arguments Android's
/// `stepAutoPilot` computes (forward/strafe/up/yaw/fly/fast).
struct AutoPilotMovement: Equatable {
    var forward: Int = 0
    var strafe: Int = 0
    var up: Int = 0
    var yaw: Float = 0
    var fly: Bool = false
    var fast: Bool = false
}

/// What one 100 ms Auto-Pilot tick does.
enum AutoPilotStepOutcome: Equatable {
    /// No Auto-Pilot session is active.
    case idle
    /// Steer with this movement; the state carries the updated distance.
    case steering(movement: AutoPilotMovement, updatedState: AutoPilotState)
    /// Walk-to reached its target — the session is now idle.
    case arrived(message: String)
    /// The followed avatar is no longer nearby — the session is idle.
    case targetGone(message: String)
}

/// Pure Auto-Pilot engine, mirroring Android `startFollowAvatar` /
/// `startAutoPilotTo` / `stopAutoPilot` / `stepAutoPilot` /
/// `setMovement` (ViewerSession.kt, c1c850b5). The session supplies
/// positions; the engine owns only the state machine and the
/// steering math, so it is testable without a session. NOTE (audit
/// follow-up 4): Auto-Pilot has no stall/timeout on Android — an
/// unreachable target is walked toward forever. Mirrored as-is;
/// a stall detector is a follow-up, not this leg.
struct AutoPilotEngine {
    /// The agent-update loop ticks Auto-Pilot every 100 ms while active.
    static let tickIntervalMs = 100
    /// Within this vertical distance the target counts as reached.
    static let arrivalVerticalTolerance: Float = 3.5
    /// Beyond this altitude difference the avatar flies, not walks.
    static let flyAltitudeThreshold: Float = 4
    /// Beyond this horizontal distance the avatar runs (fast).
    static let fastDistanceMetres: Float = 8

    private(set) var state: AutoPilotState = .idle
    private(set) var stopDistanceMetres: Float = 2.5

    /// 3D distance, mirroring Android `computeDistanceToAvatar`
    /// (raw coarse z — see the follow-up 2 note on
    /// `RadarMapGeometry.teleportToAvatarDestination`).
    static func distance(
        from myPosition: (x: Float, y: Float, z: Float),
        to target: (x: Float, y: Float, z: Float)
    ) -> Float {
        let dx = target.x - myPosition.x
        let dy = target.y - myPosition.y
        let dz = target.z - myPosition.z
        return Float(sqrt(Double(dx * dx + dy * dy + dz * dz)))
    }

    /// Walk (or fly if the altitude differs significantly) to local
    /// region coordinates. Mirrors Android `startAutoPilotTo`:
    /// coords clamped to the region, z defaults to the avatar's
    /// altitude, stop distance clamped 0.8...10 m.
    mutating func startWalkingTo(
        x: Float, y: Float, z: Float?,
        label: String?,
        from myPosition: (x: Float, y: Float, z: Float),
        stopDistanceMetres: Float = 2.0
    ) {
        let tx = min(max(x, 0), 256)
        let ty = min(max(y, 0), 256)
        let tz = min(max(z ?? myPosition.z, 0), 4096)
        let destLabel = label.map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty ? nil : $0 } ?? "(\(Int(tx)), \(Int(ty)))"
        self.stopDistanceMetres = min(max(stopDistanceMetres, 0.8), 10)
        state = .walkingTo(
            label: destLabel, targetX: tx, targetY: ty, targetZ: tz,
            distanceMetres: Self.distance(from: myPosition, to: (tx, ty, tz)))
    }

    /// Follow a nearby avatar. Returns false (and stays idle) when
    /// the target cannot be resolved — the caller passes nil for
    /// `targetPosition` when neither the scene nor the coarse list
    /// has the avatar (Android: notice "Resident is not nearby to
    /// follow"). The display name falls back to "Resident" when the
    /// caller has none and the name is blank or "—".
    @discardableResult
    mutating func startFollowing(
        targetId: UUID, targetName: String?,
        targetPosition: (x: Float, y: Float, z: Float)?,
        from myPosition: (x: Float, y: Float, z: Float),
        stopDistanceMetres: Float = 2.5
    ) -> Bool {
        guard let targetPosition else { return false }
        let resolvedName = targetName.map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty || $0 == "—" ? nil : $0 } ?? "Resident"
        self.stopDistanceMetres = min(max(stopDistanceMetres, 1), 10)
        state = .following(
            targetId: targetId, targetName: resolvedName,
            distanceMetres: Self.distance(from: myPosition, to: targetPosition))
        return true
    }

    /// Cancel any active Auto-Pilot session and halt movement,
    /// mirroring Android `stopAutoPilot`.
    mutating func stop() {
        state = .idle
    }

    /// Manual movement cancels Auto-Pilot — mirrors the
    /// `setMovement(..., fromAutoPilot: false)` guard: any non-zero
    /// manual input while a session is active ends it.
    mutating func noteManualMovement(forward: Int, strafe: Int, up: Int, turn: Int) {
        if (forward != 0 || strafe != 0 || up != 0 || turn != 0), state != .idle {
            state = .idle
        }
    }

    /// A teleport cancels Auto-Pilot (Android: `sendTeleportRequest`
    /// clears it before sending).
    mutating func noteTeleport() {
        state = .idle
    }

    /// One 100 ms tick, mirroring Android `stepAutoPilot` (called
    /// from `agentUpdateLoop` while active). `targetPosition` is the
    /// followed avatar's resolved position this tick (scene, else
    /// coarse) — nil means the avatar is gone. `latestTargetName`
    /// refreshes the followed name when the session knows a better one.
    mutating func step(
        myPosition: (x: Float, y: Float, z: Float),
        bodyYaw: Float,
        targetPosition: (x: Float, y: Float, z: Float)? = nil,
        latestTargetName: String? = nil
    ) -> AutoPilotStepOutcome {
        switch state {
        case .idle:
            return .idle
        case .walkingTo(let label, let tx, let ty, let tz, _):
            let (dx, dy, dz, horiz, total) = deltas(from: myPosition, to: (tx, ty, tz))
            let yaw: Float = horiz > 0.05 ? Float(atan2(Double(dy), Double(dx))) : bodyYaw
            let updated = AutoPilotState.walkingTo(
                label: label, targetX: tx, targetY: ty, targetZ: tz, distanceMetres: total)
            state = updated
            if horiz <= stopDistanceMetres && abs(dz) <= Self.arrivalVerticalTolerance {
                state = .idle
                return .arrived(message: "Arrived at \(label)")
            }
            return .steering(movement: steering(dx: dx, dy: dy, dz: dz, horizDist: horiz, yaw: yaw), updatedState: updated)
        case .following(let targetId, let targetName, _):
            guard let targetPosition else {
                state = .idle
                return .targetGone(message: "\(targetName) is no longer nearby")
            }
            let (dx, dy, dz, horiz, total) = deltas(from: myPosition, to: targetPosition)
            let yaw: Float = horiz > 0.05 ? Float(atan2(Double(dy), Double(dx))) : bodyYaw
            let updated = AutoPilotState.following(
                targetId: targetId,
                targetName: latestTargetName ?? targetName,
                distanceMetres: total)
            state = updated
            if horiz <= stopDistanceMetres && abs(dz) <= Self.arrivalVerticalTolerance {
                // Within follow distance: face the target and pause
                // walking until they move again.
                return .steering(
                    movement: AutoPilotMovement(forward: 0, strafe: 0, up: 0, yaw: yaw, fly: false, fast: false),
                    updatedState: updated)
            }
            return .steering(movement: steering(dx: dx, dy: dy, dz: dz, horizDist: horiz, yaw: yaw), updatedState: updated)
        }
    }

    private func deltas(
        from myPosition: (x: Float, y: Float, z: Float),
        to target: (x: Float, y: Float, z: Float)
    ) -> (dx: Float, dy: Float, dz: Float, horizDist: Float, totalDist: Float) {
        let dx = target.x - myPosition.x
        let dy = target.y - myPosition.y
        let dz = target.z - myPosition.z
        let horiz = Float(hypot(Double(dx), Double(dy)))
        return (dx, dy, dz, horiz, Self.distance(from: myPosition, to: target))
    }

    private func steering(dx: Float, dy: Float, dz: Float, horizDist: Float, yaw: Float) -> AutoPilotMovement {
        let shouldFly = abs(dz) > Self.flyAltitudeThreshold
        let up: Int
        if shouldFly && dz > 2 {
            up = 1
        } else if shouldFly && dz < -2 {
            up = -1
        } else {
            up = 0
        }
        return AutoPilotMovement(
            forward: horizDist > stopDistanceMetres ? 1 : 0,
            strafe: 0,
            up: up,
            yaw: yaw,
            fly: shouldFly,
            fast: horizDist > Self.fastDistanceMetres)
    }
}

// MARK: - Friends, rights, and wire codecs

/// Standard Second Life / OpenSimulator friend permission bitmask,
/// mirroring Android `FriendRights` (Models.kt, c1c850b5).
enum RadarFriendRights {
    static let online = 1
    static let map = 2
    static let modify = 4
    static let all = online | map | modify

    /// Clamp a mask to the three defined bits (Android:
    /// `grantFriendRights` masks with `ONLINE or MAP or MODIFY`).
    static func clamped(_ mask: Int) -> Int { mask & all }
}

/// A friend entry for the rights-echo rules. The shell's live friend
/// list lives in the base framework; this is the minimal model the
/// pure `ChangeUserRights` mapping needs.
struct RadarFriend: Equatable {
    let id: UUID
    var name: String?
    var rightsGiven: Int
    var rightsHas: Int
}

enum RadarFriendList {
    /// Apply an incoming `ChangeUserRights` echo to a friend list,
    /// mirroring Android's handler (ViewerSession.kt, c1c850b5):
    /// a pair whose agent is us updates `rightsGiven`; a pair whose
    /// agent is the friend updates `rightsHas`; any other pair naming
    /// the friend updates `rightsGiven`.
    static func applyingChangeUserRights(
        _ friends: [RadarFriend],
        agentId: UUID,
        messageAgentId: UUID,
        rights: [(relatedId: UUID, mask: Int)]
    ) -> [RadarFriend] {
        friends.map { friend in
            var given = friend.rightsGiven
            var has = friend.rightsHas
            for (relatedId, mask) in rights {
                if messageAgentId == agentId && relatedId == friend.id {
                    given = mask
                } else if messageAgentId == friend.id && relatedId == agentId {
                    has = mask
                } else if relatedId == friend.id {
                    given = mask
                }
            }
            if given != friend.rightsGiven || has != friend.rightsHas {
                return RadarFriend(id: friend.id, name: friend.name, rightsGiven: given, rightsHas: has)
            }
            return friend
        }
    }
}

/// One outgoing message: its 32-bit id (`0xFFFF0000 | low`) and its
/// little-endian body, mirroring Android `Outgoing` (Messages.kt).
struct RadarOutgoingMessage: Equatable {
    let id: UInt32
    let body: Data
}

/// Little-endian field writer, mirroring Android `WireWriter`
/// (Wire.kt): u32/s32/f32 little-endian, UUIDs as 16 raw bytes most
/// significant first, `str1` = u8 length (including the NUL) +
/// UTF-8 bytes + NUL. Shared by the builders and the tests, so the
/// tests can assert field-by-field exactly as Android's SocialTest does.
struct RadarWireWriter {
    private(set) var bytes: [UInt8] = []

    mutating func u8(_ v: Int) { bytes.append(UInt8(v & 0xFF)) }
    mutating func u16(_ v: Int) {
        bytes.append(UInt8(v & 0xFF))
        bytes.append(UInt8((v >> 8) & 0xFF))
    }
    mutating func u32(_ v: UInt32) {
        for shift in stride(from: 0, through: 24, by: 8) {
            bytes.append(UInt8((v >> shift) & 0xFF))
        }
    }
    mutating func s32(_ v: Int32) { u32(UInt32(bitPattern: v)) }
    mutating func f32(_ v: Float) { s32(Int32(bitPattern: v.bitPattern)) }
    mutating func uuid(_ v: UUID) {
        // UUIDs travel as 16 raw bytes, most significant first
        // (uuid_t is RFC 4122 network order — the same bytes Java's
        // UUID writes most-significant-bits first).
        let t = v.uuid
        bytes += [t.0, t.1, t.2, t.3, t.4, t.5, t.6, t.7, t.8, t.9, t.10, t.11, t.12, t.13, t.14, t.15]
    }
    mutating func vec3(_ x: Float, _ y: Float, _ z: Float) { f32(x); f32(y); f32(z) }
    mutating func str1(_ s: String) {
        var b = Array(s.utf8)
        b.append(0)
        precondition(b.count <= 255, "Text too long")
        u8(b.count)
        bytes += b
    }
}

/// Little-endian field reader, mirroring Android `WireReader`
/// (Wire.kt). Returns nil on truncated data instead of throwing.
struct RadarWireReader {
    private let bytes: [UInt8]
    private(set) var offset = 0

    init(_ data: Data) { bytes = [UInt8](data) }
    init(bytes: [UInt8]) { self.bytes = bytes }

    var remaining: Int { bytes.count - offset }

    mutating func u8() -> UInt8? {
        guard remaining >= 1 else { return nil }
        defer { offset += 1 }
        return bytes[offset]
    }
    mutating func u16() -> UInt16? {
        guard remaining >= 2 else { return nil }
        let v = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        offset += 2
        return v
    }
    mutating func u32() -> UInt32? {
        guard remaining >= 4 else { return nil }
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(bytes[offset + i]) << (8 * i) }
        offset += 4
        return v
    }
    mutating func s32() -> Int32? { u32().map { Int32(bitPattern: $0) } }
    mutating func f32() -> Float? { s32().map { Float(bitPattern: UInt32(bitPattern: $0)) } }
    mutating func uuid() -> UUID? {
        guard remaining >= 16 else { return nil }
        let b = Array(bytes[offset..<(offset + 16)])
        offset += 16
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
    mutating func vec3() -> (x: Float, y: Float, z: Float)? {
        guard let x = f32(), let y = f32(), let z = f32() else { return nil }
        return (x, y, z)
    }
    mutating func str1() -> String? {
        guard let n = u8(), remaining >= Int(n) else { return nil }
        var raw = Array(bytes[offset..<(offset + Int(n))])
        offset += Int(n)
        while raw.last == 0 { raw.removeLast() }
        return String(bytes: raw, encoding: .utf8)
    }
}

/// Radar wire codecs, pinned VERBATIM from the s474 audit's
/// Lumiya-heritage pins (Messages.kt / Wire.kt, c1c850b5). The live
/// send path is the base framework's once its surface exists — these
/// builders/decoders are the contract the shell side must match, and
/// the byte-exact tests are the proof. No codec is invented here.
enum RadarWire {
    /// Low message numbers as full 32-bit ids (`0xFFFF0000 | low`).
    static let terminateFriendshipId: UInt32 = 0xFFFF_012C // Low 300
    static let grantUserRightsId: UInt32 = 0xFFFF_0140 // Low 320
    static let changeUserRightsId: UInt32 = 0xFFFF_0141 // Low 321
    static let createInventoryItemId: UInt32 = 0xFFFF_0131 // Low 305
    static let setStartLocationRequestId: UInt32 = 0xFFFF_0144 // Low 324
    /// Low 267 — constant only. Android added it to Wire.kt but
    /// shipped NO decoder/handler (audit follow-up 1): a landmark's
    /// synthetic item is never reconciled with the sim's real item
    /// id until an inventory refresh. Recorded, not fixed here.
    static let updateCreateInventoryItemId: UInt32 = 0xFFFF_010B

    /// Terminate a friendship (`TerminateFriendship`, Low 300):
    /// AgentData (agentId + sessionId) + ExFriendID.
    static func terminateFriendship(agentId: UUID, sessionId: UUID, exFriendId: UUID) -> RadarOutgoingMessage {
        var w = RadarWireWriter()
        w.uuid(agentId); w.uuid(sessionId); w.uuid(exFriendId)
        return RadarOutgoingMessage(id: terminateFriendshipId, body: Data(w.bytes))
    }

    /// Decode an incoming `TerminateFriendship`: AgentID, then the
    /// SessionID is skipped only when 32+ bytes remain (the sender
    /// always writes it; the conditional skip is Android's decoder).
    static func decodeTerminateFriendship(_ body: Data) -> (agentId: UUID, exFriendId: UUID)? {
        var r = RadarWireReader(body)
        guard let agent = r.uuid() else { return nil }
        if r.remaining >= 32 { _ = r.uuid() }
        guard let ex = r.uuid() else { return nil }
        return (agent, ex)
    }

    /// Grant or revoke online/map/modify rights for a friend
    /// (`GrantUserRights`, Low 320): AgentData + u8(1) + friendId +
    /// s32(mask). The mask is written as passed — the caller clamps
    /// it with `RadarFriendRights.clamped`, as Android's
    /// `grantFriendRights` does before calling the builder.
    static func grantUserRights(agentId: UUID, sessionId: UUID, friendId: UUID, rightsMask: Int) -> RadarOutgoingMessage {
        var w = RadarWireWriter()
        w.uuid(agentId); w.uuid(sessionId); w.u8(1); w.uuid(friendId); w.s32(Int32(rightsMask))
        return RadarOutgoingMessage(id: grantUserRightsId, body: Data(w.bytes))
    }

    /// Decode an incoming `ChangeUserRights` (Low 321): AgentID +
    /// u8 count + (uuid, s32) pairs.
    static func decodeChangeUserRights(_ body: Data) -> (agentId: UUID, rights: [(relatedId: UUID, mask: Int)])? {
        var r = RadarWireReader(body)
        guard let agent = r.uuid(), let count = r.u8() else { return nil }
        var rights: [(UUID, Int)] = []
        for _ in 0..<count {
            guard let id = r.uuid(), let mask = r.s32() else { return nil }
            rights.append((id, Int(mask)))
        }
        return (agent, rights)
    }

    /// Set the resident's Home start location
    /// (`SetStartLocationRequest`, Low 324): AgentData + str1
    /// simName + u32 locationId + vec3 position + vec3 lookAt.
    /// LocationID defaults to 1 (Home).
    static func setStartLocationRequest(
        agentId: UUID, sessionId: UUID,
        simName: String,
        position: (x: Float, y: Float, z: Float),
        lookAt: (x: Float, y: Float, z: Float) = (1, 0, 0),
        locationId: UInt32 = 1
    ) -> RadarOutgoingMessage {
        var w = RadarWireWriter()
        w.uuid(agentId); w.uuid(sessionId)
        w.str1(String(simName.prefix(254)))
        w.u32(locationId)
        w.vec3(position.x, position.y, position.z)
        w.vec3(lookAt.x, lookAt.y, lookAt.z)
        return RadarOutgoingMessage(id: setStartLocationRequestId, body: Data(w.bytes))
    }

    /// Create an inventory item (`CreateInventoryItem`, Low 305) —
    /// e.g. a Landmark (`assetType = 3, invType = 3`). Field order:
    /// CallbackID / FolderID / TransactionID / NextOwnerMask /
    /// Type / InvType / WearableType / Name / Description.
    static func createInventoryItem(
        agentId: UUID, sessionId: UUID,
        folderId: UUID,
        transactionId: UUID = UUID(),
        callbackId: UInt32 = 0,
        nextOwnerMask: UInt32 = 0x0008_E000,
        assetType: Int = 3,
        invType: Int = 3,
        wearableType: Int = 0,
        name: String,
        description: String = ""
    ) -> RadarOutgoingMessage {
        var w = RadarWireWriter()
        w.uuid(agentId); w.uuid(sessionId)
        w.u32(callbackId)
        w.uuid(folderId); w.uuid(transactionId)
        w.u32(nextOwnerMask)
        w.u8(assetType & 0xFF); w.u8(invType & 0xFF); w.u8(wearableType & 0xFF)
        w.str1(String(name.prefix(254)))
        w.str1(String(description.prefix(254)))
        return RadarOutgoingMessage(id: createInventoryItemId, body: Data(w.bytes))
    }
}

// MARK: - Teleport requests (IM dialog 26)

/// Teleport-request offers, mirroring Android `PendingOffer.
/// TeleportRequest` + `requestTeleport` / `acceptOffer` /
/// `declineOffer` (Models.kt + ViewerSession.kt, c1c850b5).
enum RadarTeleportRequest {
    /// `ImDialog.TELEPORT_REQUEST = 26` (0x1a) — confirmed against
    /// Lumiya `SLChatEvent.IM_TELEPORT_REQUEST`.
    static let dialog = 26

    /// A request always carries a fresh session UUID (Android:
    /// `sessionIdForIm = UUID.randomUUID()` per request).
    static func freshSessionId() -> UUID { UUID() }

    /// The offer id is the IM session id when non-zero, else a fresh
    /// UUID (Android's `offerId` rule).
    static func offerId(forSessionId sessionId: UUID) -> UUID {
        sessionId == UUID(uuidString: "00000000-0000-0000-0000-000000000000")! ? UUID() : sessionId
    }
}

/// An incoming teleport request: another resident asks us to send
/// them a teleport offer (`StartLure`).
struct TeleportRequestOffer: Equatable {
    let id: UUID
    let fromName: String
    let text: String
    let fromId: UUID

    /// What accepting / refusing does on the wire. Accepting sends a
    /// lure (`offerTeleport`); refusing sends NO packet — a refusal
    /// needs none (Android `declineOffer` for TeleportRequest).
    enum Resolution: Equatable {
        /// Accept: send a lure to `fromId`.
        case sendLure
        /// Refuse: send nothing, just drop the offer.
        case noPacket
    }

    func accept() -> Resolution { .sendLure }
    func refuse() -> Resolution { .noPacket }
}

// MARK: - Map / radar coordinate mapping

/// A nearby avatar for radar hit-testing. The shell's live nearby
/// list is `linkpoint_base.NearbyAvatar`; this minimal model keeps
/// the pure geometry independent of the base framework.
struct RadarNearbyAvatar: Equatable {
    let id: UUID
    let name: String?
    /// Region metres; x/y are coarse ints, z is quantised to 4 m.
    let x: Int
    let y: Int
    let z: Int
}

/// Map-tile and radar-canvas coordinate mapping, mirroring Android
/// `MapScreenAccessibility.tileTapToLocalCoords` /
/// `regionHandleForGrid` (MapScreen.kt) and
/// `RadarAccessibility.regionCoordsToCanvasOffset` /
/// `canvasOffsetToRegionCoords` / `hitTestAvatarOnCanvas`
/// (PeopleScreens.kt, c1c850b5). North is +Y, so every canvas Y is
/// flipped: north sits at the top.
enum RadarMapGeometry {
    static let regionSizeMetres: Float = 256

    /// Convert a tap offset inside a map tile to clamped local region
    /// coordinates (1..254). Y is flipped (north at top).
    static func tileTapToLocalCoords(tapX: Float, tapY: Float, tileWidth: Float, tileHeight: Float) -> (x: Float, y: Float) {
        let w = max(tileWidth, 1)
        let h = max(tileHeight, 1)
        let localX = min(max(tapX / w * regionSizeMetres, 1), 254)
        let localY = min(max((1 - tapY / h) * regionSizeMetres, 1), 254)
        return (localX, localY)
    }

    /// A 64-bit region handle from grid coordinates. Delegates to the
    /// existing `MinimapGeometry.regionHandle` — the formula
    /// `(gridX*256 shl 32) | (gridY*256)` is the standard LL handle
    /// and must exist in exactly one place.
    static func regionHandle(gridX: Int, gridY: Int) -> Int64 {
        MinimapGeometry.regionHandle(gridX: gridX, gridY: gridY)
    }

    /// Map region coordinates to a radar canvas offset (north up).
    static func regionCoordsToCanvasOffset(regionX: Float, regionY: Float, canvasWidth: Float, canvasHeight: Float) -> (x: Float, y: Float) {
        let u = min(max(regionX / regionSizeMetres, 0), 1)
        let v = 1 - min(max(regionY / regionSizeMetres, 0), 1)
        return (u * canvasWidth, v * canvasHeight)
    }

    /// Convert a tap on the radar canvas to clamped region
    /// coordinates (0..256).
    static func canvasOffsetToRegionCoords(tapX: Float, tapY: Float, canvasWidth: Float, canvasHeight: Float) -> (x: Float, y: Float) {
        let w = max(canvasWidth, 1)
        let h = max(canvasHeight, 1)
        let rx = min(max(tapX / w * regionSizeMetres, 0), regionSizeMetres)
        let ry = min(max((1 - tapY / h) * regionSizeMetres, 0), regionSizeMetres)
        return (rx, ry)
    }

    /// Find the nearest avatar dot within `hitRadiusPx` of a canvas
    /// tap, or nil if none was hit. Ties go to the later avatar
    /// (Android's `dist <= bestDist`).
    static func hitTestAvatarOnCanvas(
        tapX: Float, tapY: Float,
        canvasWidth: Float, canvasHeight: Float,
        nearby: [RadarNearbyAvatar], hitRadiusPx: Float
    ) -> RadarNearbyAvatar? {
        var best: RadarNearbyAvatar?
        var bestDist = hitRadiusPx
        for avatar in nearby {
            let pos = regionCoordsToCanvasOffset(
                regionX: Float(avatar.x), regionY: Float(avatar.y),
                canvasWidth: canvasWidth, canvasHeight: canvasHeight)
            let dist = Float(hypot(Double(pos.x - tapX), Double(pos.y - tapY)))
            if dist <= bestDist {
                bestDist = dist
                best = avatar
            }
        }
        return best
    }

    /// Teleport-to-avatar destination: the target's position with a
    /// 1.5 m personal-space offset toward the viewer's current
    /// position, clamped to 1..255 (z 1..4095). The target position
    /// is scene precision when the avatar is within draw distance,
    /// else the coarse radar position. NOTE (audit follow-up 2):
    /// Android's coarse branch uses `tz = max(coarseZ, myZ)` — a
    /// user flying above the target teleports to their own altitude
    /// above the target, then falls. Mirrored as-is via
    /// `targetIsCoarse`; the fix (target z or terrain height) is a
    /// follow-up, not this leg.
    static func teleportToAvatarDestination(
        target: (x: Float, y: Float, z: Float),
        myPosition: (x: Float, y: Float, z: Float),
        targetIsCoarse: Bool
    ) -> (x: Float, y: Float, z: Float) {
        let tz = targetIsCoarse ? max(target.z, myPosition.z) : target.z
        let dx = myPosition.x - target.x
        let dy = myPosition.y - target.y
        let len = hypot(Double(dx), Double(dy))
        let offsetX: Float = len > 0.1 ? Float(Double(dx) / len) * 1.5 : -1.5
        let offsetY: Float = len > 0.1 ? Float(Double(dy) / len) * 1.5 : 0
        return (
            min(max(target.x + offsetX, 1), 255),
            min(max(target.y + offsetY, 1), 255),
            min(max(tz, 1), 4095)
        )
    }
}

// MARK: - Set Home / Landmark parameters

/// Parameter builders for Set Home Here and Create Landmark Here,
/// mirroring Android `setHomeHere` / `createLandmarkHere`
/// (ViewerSession.kt, c1c850b5). The session owns the send; these
/// functions own only the defaults and the name rules.
enum RadarHomeLandmark {
    /// Sane defaults when the session has no region position yet.
    static let defaultPosition: (x: Float, y: Float, z: Float) = (128, 128, 30)

    /// Set-Home parameters: nil when there is no region or the
    /// region name is blank (Android returns false). LookAt comes
    /// from the body yaw: (cos yaw, sin yaw, 0).
    static func setHomeParameters(
        regionName: String?,
        position: (x: Float, y: Float, z: Float)?,
        bodyYaw: Float
    ) -> (simName: String, position: (x: Float, y: Float, z: Float), lookAt: (x: Float, y: Float, z: Float))? {
        guard let simName = regionName, !simName.isEmpty else { return nil }
        let pos = position ?? defaultPosition
        return (
            simName,
            pos,
            (Float(cos(Double(bodyYaw))), Float(sin(Double(bodyYaw))), 0)
        )
    }

    /// Landmark name: the custom name when given, else
    /// "Parcel, Region (x, y, z)" when a parcel name is known, else
    /// "Region (x, y, z)". The caller passes "Region" as the region
    /// name when the session has none (Android's fallback).
    static func landmarkName(customName: String?, parcelName: String?, regionName: String, x: Int, y: Int, z: Int) -> String {
        if let custom = customName?.trimmingCharacters(in: .whitespaces), !custom.isEmpty {
            return custom
        }
        let coords = "(\(x), \(y), \(z))"
        if let parcel = parcelName, !parcel.isEmpty {
            return "\(parcel), \(regionName) \(coords)"
        }
        return "\(regionName) \(coords)"
    }

    /// Landmark description: "Region (x, y, z)".
    static func landmarkDescription(regionName: String, x: Int, y: Int, z: Int) -> String {
        "\(regionName) (\(x), \(y), \(z))"
    }
}
