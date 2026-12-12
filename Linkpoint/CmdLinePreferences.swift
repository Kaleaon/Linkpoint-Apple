// Linkpoint for iOS — CmdLine preferences (U-65, design §14).
//
// Swift-side mirror of the base `CmdLineSettings` + `CmdLine`
// (core/cmdline/CmdLine.kt, linkpoint-base remote main 679aebeb,
// local aeda00d): the chat bar as a command line, ported as a concept
// from Firestorm 7.2.5's `chatbar_as_cmdline` (copyright 2010 Modular
// Systems, a Phoenix-viewer inheritance). Every command word is a
// user-configurable string setting (Firestorm stores one setting per
// word); the shipped defaults below are Firestorm 7.2.5's
// `settings.xml` values.
//
// The entry point is the shell's chat bar: after gesture expansion and
// trim (Firestorm's order — the shell owns those steps; core trims
// defensively), `cmd_line_chat` runs, returning false = consumed (the
// line is never sent) and true = send as chat. Linkpoint's equivalent
// is `ViewerSession.sendChatLine` / `runChatCommand` — the CORE runs
// the dispatch; the shell never re-implements it. The pure parsing
// functions below (`firstWord`, `parsePosition`, `parseDice`,
// `evaluateCalc`, `parseCameraSpec`, `formatCameraSpec`) are the
// shell-side mirror of the core's pure functions, kept so the
// composer's word table, the Settings word list, and the test vectors
// agree with the core — the runtime authority stays the core via
// `sendChatLine`.
//
// v1 words (the landing order's teleport/camera/AO/bandwidth first):
// `gtp` teleport to position, `gth` teleport to height, `flr`
// teleport to ground, `tph` teleport home, `mapto` teleport to a
// region by name, `dd` draw distance, `key2name` UUID → name,
// `offertp` offer a teleport, `calc` evaluate an expression,
// `cpcampos` / `pstcampos` camera copy/paste as `pos|focus|roll`,
// `rolld` dice (default 1d6), `bw` bandwidth (clamped 50–3000),
// `cao` AO on/off, `clrchat` clear the transcript, `tp2cam` teleport
// to camera, `tp2` teleport to a person by partial name, `/touch`
// touch an object by UUID, `/siton`, `/standup`.
//
// NOT in v1 (D65.14, each recorded with its reason): `rezplat` (no
// object-rez verb exists in core), `/media` + `/music` (no
// parcel-media set verb exists in core), `/zoffset*` (no avatar
// z-offset verb exists in core), `trkpos` (no map-tracking surface
// exists in core), the take/package family (bulk inventory work), and
// camera bookmarks (they ride U-61's presets — `FSCmdLineCamBookmark`
// has no shipped default in 7.2.5, so bookmarks are unreachable from
// the chat bar there unless the user sets the word by hand; D65.9).
// A line whose first word is none of the v1 words is not a command and
// is sent as chat. Commands only intercept channel-0 lines (D65.15) —
// a command typed on another channel is sent as chat.
//
// Results report as local chat lines (Firestorm:
// `FSCommon::report_cmdline_result`; Linkpoint: the session's `system`
// line — D65.13).
//
// Viewer defaults, verbatim from the base: CmdLine ships ON
// (`enabled = true`); an empty word disables that command (the word
// can never match — the command is unreachable, same as Firestorm's
// empty `FSCmdLineCamBookmark`).
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the base data class exports its constructor
// with every parameter explicit (Kotlin default arguments do not
// cross into Swift), so `toBase()` passes every field. Kotlin Int
// maps to Swift Int32, Kotlin `Map<String, String>` crosses as a
// Swift dictionary. Enum cases cross lowerCamelCase
// (`teleportPosition`, `teleportHome`, …).
//
// TODO(first-Xcode-build): pin the `CmdLineSettings` constructor
// spelling, the `Map<String, String>` words crossing, and the
// `CmdLine.Command` case spellings against the built framework's
// generated header.

import Foundation

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64 (see SessionBridge.swift).
import linkpoint_base

/// The 20 v1 CmdLine commands, in dispatch order (first word-match
/// wins on a word collision).
enum CmdLineCommandValue: String, CaseIterable, Codable {
    case teleportPosition = "TELEPORT_POSITION"
    case teleportHeight = "TELEPORT_HEIGHT"
    case teleportGround = "TELEPORT_GROUND"
    case teleportHome = "TELEPORT_HOME"
    case teleportRegion = "TELEPORT_REGION"
    case drawDistance = "DRAW_DISTANCE"
    case uuidToName = "UUID_TO_NAME"
    case offerTeleport = "OFFER_TELEPORT"
    case calc = "CALC"
    case cameraCopy = "CAMERA_COPY"
    case cameraPaste = "CAMERA_PASTE"
    case dice = "DICE"
    case bandwidth = "BANDWIDTH"
    case animationOverride = "ANIMATION_OVERRIDE"
    case clearChat = "CLEAR_CHAT"
    case teleportToCamera = "TELEPORT_TO_CAMERA"
    case teleportToPerson = "TELEPORT_TO_PERSON"
    case touch = "TOUCH"
    case sitOn = "SIT_ON"
    case standUp = "STAND_UP"

    /// The shipped default word (Firestorm 7.2.5's `settings.xml`).
    var defaultWord: String {
        switch self {
        case .teleportPosition: return "gtp"
        case .teleportHeight: return "gth"
        case .teleportGround: return "flr"
        case .teleportHome: return "tph"
        case .teleportRegion: return "mapto"
        case .drawDistance: return "dd"
        case .uuidToName: return "key2name"
        case .offerTeleport: return "offertp"
        case .calc: return "calc"
        case .cameraCopy: return "cpcampos"
        case .cameraPaste: return "pstcampos"
        case .dice: return "rolld"
        case .bandwidth: return "bw"
        case .animationOverride: return "cao"
        case .clearChat: return "clrchat"
        case .teleportToCamera: return "tp2cam"
        case .teleportToPerson: return "tp2"
        case .touch: return "/touch"
        case .sitOn: return "/siton"
        case .standUp: return "/standup"
        }
    }

    /// The usage line the core reports for a malformed command
    /// (from `ViewerSession.runChatCommand` — the shell never
    /// invents usage text).
    var usageHint: String {
        switch self {
        case .teleportPosition: return "Usage: gtp <x> <y> [z]"
        case .teleportHeight: return "Usage: gth <height>"
        case .teleportRegion: return "Usage: mapto <region name>"
        case .drawDistance: return "Usage: dd [metres] (or +n / -n for relative)"
        case .uuidToName: return "Usage: key2name <uuid>"
        case .offerTeleport: return "Usage: offertp <partial name>"
        case .calc: return "calc: <expression>"
        case .cameraPaste: return "Usage: pstcampos <x,y,z|x,y,z|roll>"
        case .dice: return "Usage: rolld [dice] [faces] (default 1d6)"
        case .bandwidth: return "Usage: bw [kbps]"
        case .animationOverride: return "Usage: cao on|off"
        case .touch: return "Usage: /touch <uuid>"
        case .teleportToPerson: return "Usage: tp2 <partial name>"
        default: return ""
        }
    }

    /// The core enum value. TODO(first-Xcode-build): pin the
    /// lowerCamelCase spellings against the generated header.
    var baseValue: linkpoint_base.CmdLine.Command {
        switch self {
        case .teleportPosition: return .teleportPosition
        case .teleportHeight: return .teleportHeight
        case .teleportGround: return .teleportGround
        case .teleportHome: return .teleportHome
        case .teleportRegion: return .teleportRegion
        case .drawDistance: return .drawDistance
        case .uuidToName: return .uuidToName
        case .offerTeleport: return .offerTeleport
        case .calc: return .calc
        case .cameraCopy: return .cameraCopy
        case .cameraPaste: return .cameraPaste
        case .dice: return .dice
        case .bandwidth: return .bandwidth
        case .animationOverride: return .animationOverride
        case .clearChat: return .clearChat
        case .teleportToCamera: return .teleportToCamera
        case .teleportToPerson: return .teleportToPerson
        case .touch: return .touch
        case .sitOn: return .sitOn
        case .standUp: return .standUp
        }
    }

    init?(base: linkpoint_base.CmdLine.Command) {
        switch base {
        case .teleportPosition: self = .teleportPosition
        case .teleportHeight: self = .teleportHeight
        case .teleportGround: self = .teleportGround
        case .teleportHome: self = .teleportHome
        case .teleportRegion: self = .teleportRegion
        case .drawDistance: self = .drawDistance
        case .uuidToName: self = .uuidToName
        case .offerTeleport: self = .offerTeleport
        case .calc: self = .calc
        case .cameraCopy: self = .cameraCopy
        case .cameraPaste: self = .cameraPaste
        case .dice: self = .dice
        case .bandwidth: self = .bandwidth
        case .animationOverride: self = .animationOverride
        case .clearChat: self = .clearChat
        case .teleportToCamera: self = .teleportToCamera
        case .teleportToPerson: self = .teleportToPerson
        case .touch: self = .touch
        case .sitOn: self = .sitOn
        case .standUp: self = .standUp
        default: return nil
        }
    }
}

/// The CmdLine settings (the per-word configuration). Split (D65.1,
/// the U-63/U-64 precedent): core owns the FORMAT, the shell owns the
/// FILE. The line format is `# linkpoint-cmdline v1` + `enabled=` +
/// one `word.<command-id>=<word>` per command. Parsing is tolerant:
/// unknown keys are ignored, a missing word falls back to its
/// Firestorm default, an empty word disables that command.
struct CmdLinePreferences: Codable, Equatable {
    var enabled: Bool
    /// Words keyed by the command id (`TELEPORT_POSITION`, …).
    var words: [String: String]

    /// The viewer defaults — identical to `CmdLineSettings.DEFAULT`.
    static let `default` = CmdLinePreferences(
        enabled: true,
        words: Dictionary(
            uniqueKeysWithValues: CmdLineCommandValue.allCases.map { ($0.rawValue, $0.defaultWord) }
        )
    )

    /// The word for a command ("" when the command is disabled by
    /// configuration).
    func word(for command: CmdLineCommandValue) -> String {
        words[command.rawValue] ?? command.defaultWord
    }

    /// The command a word invokes, or nil when no command uses that
    /// word. Case sensitivity of the word match is OWED from the
    /// Firestorm source at claim time (G-U65-9); the shell defaults
    /// to exact (case-sensitive) match and records the alternative,
    /// never guessing.
    func commandForWord(_ word: String) -> CmdLineCommandValue? {
        CmdLineCommandValue.allCases.first { self.word(for: $0) == word }
    }

    /// The base value to push with
    /// `ViewerSession.updateCmdLineSettings`. TODO(first-Xcode-build):
    /// pin the constructor spelling and the `Map<String, String>`
    /// words crossing against the generated header.
    func toBase() -> CmdLineSettings {
        CmdLineSettings(enabled: enabled, words: words)
    }

    /// Read a base value back (e.g. after the core replaces its
    /// settings flow): the field mapping is one-to-one.
    init(base: CmdLineSettings) {
        self.enabled = base.enabled
        self.words = base.words
    }

    init(enabled: Bool, words: [String: String]) {
        self.enabled = enabled
        self.words = words
    }

    /// The settings as the core's `# linkpoint-cmdline v1` text
    /// (produced by the core's own `serialize()`), the interchange
    /// format if the user ever copies the settings to another shell.
    /// The shell's own store is the JSON below; this text is
    /// export/inspection only and is never parsed back on iOS.
    var coreFormatText: String {
        toBase().serialize()
    }

    // MARK: - Per-account persistence (UserDefaults)

    private static let prefsDomain = "cmdline"

    /// One key per account: the grid key and the avatar name the
    /// bridge logged in with. No password or token ever lives here.
    static func prefsKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored preferences for an account, or the viewer
    /// defaults when nothing was ever stored.
    static func load(gridKey: String, name: String, defaults: UserDefaults = .standard) -> CmdLinePreferences {
        AccountUserDefaults.loadJSON(
            CmdLinePreferences.self,
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaultValue: .default,
            defaults: defaults
        )
    }

    /// Store these preferences for an account.
    func save(gridKey: String, name: String, defaults: UserDefaults = .standard) {
        AccountUserDefaults.saveJSON(
            self,
            domain: Self.prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
    }
}

// MARK: - Pure parsing mirrors (core `CmdLine` object)

//
// These mirror the core's pure functions exactly — same inputs, same
// outputs, same edge cases — so the composer's word table, the
// Settings word list, and the test vectors agree with the core. The
// runtime authority stays the core via `sendChatLine`; nothing here
// dispatches a command.

enum CmdLineParsing {
    /// The first word of a trimmed line ("" for a blank line).
    static func firstWord(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "" }
        return trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
    }

    /// Everything after the first word, trimmed.
    static func argsAfter(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let first = firstWord(trimmed)
        guard !first.isEmpty else { return "" }
        return String(trimmed.dropFirst(first.count)).trimmingCharacters(in: .whitespaces)
    }

    /// Parses "x y [z]" (z optional) — the `gtp` argument shape.
    /// A missing z is NaN, exactly as the core's `parsePosition`.
    static func parsePosition(_ args: String) -> (Float, Float, Float)? {
        let parts = args.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard (2 ... 3).contains(parts.count) else { return nil }
        guard let x = Float(parts[0]), let y = Float(parts[1]) else { return nil }
        let z: Float
        if parts.count == 3 {
            guard let parsed = Float(parts[2]) else { return nil }
            z = parsed
        } else {
            z = Float.nan
        }
        return (x, y, z)
    }

    /// Parses "[dice] [faces]" — `rolld` defaults to 1d6. Dice 1..100,
    /// faces 2..1000.
    static func parseDice(_ args: String) -> (dice: Int, faces: Int)? {
        let parts = args.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard parts.count <= 2 else { return nil }
        let dice: Int
        if parts.isEmpty {
            dice = 1
        } else {
            guard let parsed = Int(parts[0]) else { return nil }
            dice = parsed
        }
        let faces: Int
        if parts.count == 2 {
            guard let parsed = Int(parts[1]) else { return nil }
            faces = parsed
        } else {
            faces = 6
        }
        guard (1 ... 100).contains(dice), (2 ... 1000).contains(faces) else { return nil }
        return (dice, faces)
    }

    /// Evaluates an arithmetic expression: numbers, `+ - * /`,
    /// parentheses, unary minus. Nil on any error (bad syntax,
    /// division by zero, empty). Firestorm's `calc` uses a full
    /// expression evaluator (Cryogenic Blitz); this is the small core
    /// equivalent — functions, variables and `%` are not supported,
    /// and that limit is recorded.
    static func evaluateCalc(_ expression: String) -> Double? {
        var parser = CalcParser(text: expression)
        guard let value = parser.parseExpression(), parser.atEnd() else { return nil }
        return value
    }

    /// Formats a calc result: integral values print without a fraction.
    static func formatNumber(_ value: Double) -> String {
        if value == floor(value) && abs(value) < 1e15 {
            return String(Int64(value))
        }
        // Swift prints 2.5 as "2.5"; Kotlin's Double.toString agrees
        // on the plain decimal forms the vectors use.
        return String(value)
    }

    /// A camera copy/paste spec: `x,y,z|x,y,z|roll` (Firestorm's
    /// `pos|focus|roll`). Roll is always 0 in Linkpoint's camera model
    /// (U-61's `CameraState` has no roll — its `lookAt` never rolls),
    /// so `cpcampos` reports 0 and `pstcampos` ignores the roll
    /// component; both are recorded, not silently dropped.
    static func parseCameraSpec(_ spec: String) -> (position: (Float, Float, Float), focus: (Float, Float, Float), roll: Float)? {
        let parts = spec.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { return nil }
        func vec(_ s: String) -> (Float, Float, Float)? {
            let p = s.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
            guard p.count == 3,
                  let x = Float(p[0]), let y = Float(p[1]), let z = Float(p[2])
            else { return nil }
            return (x, y, z)
        }
        guard let position = vec(parts[0]), let focus = vec(parts[1]) else { return nil }
        guard let roll = Float(parts[2].trimmingCharacters(in: .whitespaces)) else { return nil }
        return (position, focus, roll)
    }

    static func formatCameraSpec(
        position: (Float, Float, Float), focus: (Float, Float, Float), roll: Float = 0
    ) -> String {
        func fmt(_ v: (Float, Float, Float)) -> String {
            "\(formatFloat(v.0)),\(formatFloat(v.1)),\(formatFloat(v.2))"
        }
        return "\(fmt(position))|\(fmt(focus))|\(formatFloat(roll))"
    }

    private static func formatFloat(_ v: Float) -> String {
        let s = String(describing: v)
        return s.hasSuffix(".0") ? String(s.dropLast(2)) : s
    }
}

/// Recursive-descent calc parser — the Swift mirror of the core's
/// private `CalcParser` (same grammar, same failure modes).
private struct CalcParser {
    let text: [Character]
    var pos: Int = 0

    init(text: String) {
        self.text = Array(text)
    }

    func atEnd() -> Bool {
        var p = self
        p.skipWs()
        return p.pos >= p.text.count
    }

    mutating func skipWs() {
        while pos < text.count && text[pos].isWhitespace { pos += 1 }
    }

    mutating func parseExpression() -> Double? {
        guard var value = parseTerm() else { return nil }
        while true {
            skipWs()
            if pos < text.count && text[pos] == "+" {
                pos += 1
                guard let term = parseTerm() else { return nil }
                value += term
            } else if pos < text.count && text[pos] == "-" {
                pos += 1
                guard let term = parseTerm() else { return nil }
                value -= term
            } else {
                return value
            }
        }
    }

    private mutating func parseTerm() -> Double? {
        guard var value = parseFactor() else { return nil }
        while true {
            skipWs()
            if pos < text.count && text[pos] == "*" {
                pos += 1
                guard let factor = parseFactor() else { return nil }
                value *= factor
            } else if pos < text.count && text[pos] == "/" {
                pos += 1
                guard let divisor = parseFactor(), divisor != 0 else { return nil }
                value /= divisor
            } else {
                return value
            }
        }
    }

    private mutating func parseFactor() -> Double? {
        skipWs()
        guard pos < text.count else { return nil }
        let c = text[pos]
        switch c {
        case "(":
            pos += 1
            guard let value = parseExpression() else { return nil }
            skipWs()
            guard pos < text.count && text[pos] == ")" else { return nil }
            pos += 1
            return value
        case "-":
            pos += 1
            guard let value = parseFactor() else { return nil }
            return -value
        case "+":
            pos += 1
            return parseFactor()
        default:
            guard c.isNumber || c == "." else { return nil }
            let start = pos
            while pos < text.count && (text[pos].isNumber || text[pos] == ".") { pos += 1 }
            return Double(String(text[start ..< pos]))
        }
    }
}
