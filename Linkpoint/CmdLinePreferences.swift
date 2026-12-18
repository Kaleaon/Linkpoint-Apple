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
struct CmdLinePreferences: Codable, Equatable, AccountJSONPreferences {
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

    static let prefsDomain = "cmdline"
}
