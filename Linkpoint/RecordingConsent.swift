// Linkpoint for iOS — recording-consent privacy flag (U-67, mirror cycle 22).
//
// The pure-Swift mirror of the Windows session-178 spec
// (`u67-recording-consent-spec.md`, §§0–14) over design §14 U-67:
// WolfViewer's "Don't include me in other people's recordings"
// (7.2.5.113 "Space Dragon", 2026-11-25) — a privacy preference +
// a presence flag on the session. Other viewers that honour it show
// a grey shape instead of the resident, name tag hidden; the
// recorder is told how many nearby people opted out (a count, never
// names); your own screen still shows everyone.
//
// iOS parameters honoured (translation, never a copy of the
// Windows/macOS code):
// - Touch input, single-window phone/tablet form factor: the
//   toggle lives in its own Privacy sheet (there is no unified
//   Settings screen in the iOS shell yet — session 361 F361.10),
//   the same sheet-per-section pattern as Camera / Text Mode / LOD
//   / Voice moderation. Safe areas / notch are the sheet's own.
// - Sandbox: Application Support is app-private storage — the
//   per-account file never leaves the sandbox (the
//   CameraPresetStore / VoiceProcessingSettingsStore pattern).
// - No background execution: the file is read at login while the
//   app is foregrounded, written on every toggle flip while the
//   app is foregrounded; the once-per-login push happens in
//   `finishLogin`, never in the background.
// - Strict app lifecycle: the session flag is cleared with the
//   session on logout (T17) and re-pushed at the next login (T5).
//
// What this file does NOT do (the base half is unlanded):
// - No `lp_set_recording_consent` call exists yet: B8.17 has not
//   landed in linkpoint-base (remote main `f16bce33` is the U-63
//   i18n claim only), so the core has no session flag to set and
//   no `recording_consent` field on its nearby snapshot. The
//   bridge's `pushRecordingConsent()` is a labelled seam — it
//   records `.pendingBase` and pushes nothing, never faking a
//   live push. The toggle + file + count + capture rule below are
//   the local half, verified against scripted vectors only.
// - No distribution: on SL/OpenSim the flag is never sent to the
//   grid in v1 (spec D-U67-7 — no wire form exists; the
//   `AgentUpdate` state-byte carrier is refuted). The nearby
//   snapshot carries the field for the self row only (D-U67-9),
//   and until the base half lands every row is unknown (§3,
//   D-U67-8) — the count pill can only ever show 0 or 1 today.
// - No live recording leg: built-in video capture is U-73 and
//   does not exist yet, so the grey-shape rule is a render-time
//   decision function the Filament view will call while
//   capturing — never a live-view change, never a claim that a
//   recording was made.
// - No §12 open item is decided here: carrier standard (O-U67-1),
//   field/key names as pinned by the claim (O-U67-2/O-U67-3 — this
//   file RECOMMENDS `recording_consent`, the claim governs),
//   grey4 exact value (O-U67-4), WolfViewer default (O-U67-5),
//   U-43 notice link (O-U67-6).
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the bridge's `captureRenderDecisionFor`
// maps the framework's `RenderDecision` cases (`FULL` / `IMPOSTER`
// / `SILHOUETTE` / `HIDDEN`, `RenderMode.kt:86-91`) into
// `LiveRenderDecision` below; the case spellings are a
// first-Xcode-build pin. This file itself needs no framework and
// is the part that can be checked here (brace/paren scan + the
// doc's test vectors).

import Foundation

/// The recording-consent preference, in consent terms.
///
/// The toggle is framed as the opt-out ("Don't include me in other
/// people's recordings"); the stored key and the session flag are
/// framed as consent (`recording_consent`). The mapping lives HERE
/// and nowhere else — never an inline `!` at a call site (spec
/// D-U67-4, the §2.1 polarity table):
///
/// | Toggle              | Stored `recording_consent` | Self row |
/// |---------------------|----------------------------|----------|
/// | OFF (default)       | `true`                     | consents |
/// | ON (opted out)      | `false`                    | opted out |
///
/// K-U67-3: "defaults off" is the opt-out, i.e. consent defaults
/// TRUE. Inverting this would grey every Linkpoint user out of
/// every other Linkpoint user's recordings on first run.
enum RecordingConsent {

    /// Consent for a toggle position: ON (opted out) ⇔ `false`.
    static func consent(forOptOutToggle isOn: Bool) -> Bool {
        isOn ? false : true
    }

    /// Toggle position for a consent value: `false` ⇔ ON.
    static func optOutToggleIsOn(forConsent consent: Bool) -> Bool {
        consent ? false : true
    }

    /// The default: toggle OFF, consent `true`. No key is created
    /// until the first live flip (D-U67-6) — a fresh install has
    /// no file, and the absence IS the default.
    static let defaultConsent = true

    /// The scope line under the toggle (spec §2, always visible).
    /// The second sentence is the WolfViewer honest limit, carried
    /// verbatim (survey, session 339).
    static let scopeLine =
        "Other Linkpoint viewers that honour this show a grey shape instead of you in their recordings. " +
        "Screen-recording programs outside the viewer can't be stopped."

    /// The honest-limit sentence the recorder UI carries beside
    /// the count (spec §4, T20). Byte-identical to the WolfViewer
    /// release-notes sentence — no paraphrase, no softening.
    static let honestLimitSentence = "Other screen-recording programs can't be stopped."

    /// The count pill label (spec §4): a count, never names
    /// (D-U67-1). `N opted out nearby` — absent rows do not count,
    /// `true` rows do not count (T6, T15).
    static func countLabel(optedOutCount: Int) -> String {
        "\(optedOutCount) opted out nearby"
    }

    /// The grey the `RECORDING_OPT_OUT` reason returns when the
    /// base half lands: `jellyColor` returns `0.3f` for
    /// `DO_NOT_RENDER` / `MUTE_LIST` (`RenderMode.kt:376`, T12).
    /// The survey's "grey4" label ↔ 0.3f mapping is unverified
    /// (G-U67-1) — do not assert it matches WolfViewer's exact
    /// grey until the claim pins it.
    static let greyShapeValue: Float = 0.3
}

/// One nearby avatar's recording-consent state, as the
/// `lp_nearby_json` ride-home will carry it (spec §3). The field
/// extends each avatar object the same way the complexity field
/// does (D-B8.17.1); the base model it extends is `NearbyAvatar`
/// (`core/model/Models.kt:80`), which has no consent field today
/// (K-U67-8) — until the U-67 base half lands, every row is
/// unknown.
struct NearbyAvatarConsent: Equatable, Identifiable {
    let id: String
    let name: String?

    /// The avatar's consent, or nil when unknown. Unknown is
    /// absent, never fabricated (D-U67-8): a row whose flag we
    /// have never seen renders as unknown ("—"), never as
    /// "consents" or "opted out". The grey-shape rule treats
    /// unknown as "render normally" (B8.17 O8).
    let recordingConsent: Bool?

    /// True only when the avatar is known to have opted out
    /// (`recording_consent == false`). Absent rows never count;
    /// `true` rows never count (T6).
    var isOptedOut: Bool { recordingConsent == false }
}

/// The count over a nearby snapshot (spec §4, T6/T14/T15): rows
/// with `recording_consent == false`. On SL/OpenSim the count can
/// only ever be 0 or 1 today — the self row (D-U67-9, D-U67-11).
/// The pill does not apologise for this; the honest-limit sentence
/// beside it states the limit.
func optedOutCount(nearby: [NearbyAvatarConsent]) -> Int {
    nearby.filter { $0.isOptedOut }.count
}

/// The live render decision, mirroring the core's `RenderDecision`
/// (`RenderMode.kt:86-91`: FULL / IMPOSTER / SILHOUETTE / HIDDEN).
/// The shell mirrors the cases so the capture override can be
/// decided in pure Swift and vector-verified here; the bridge maps
/// the framework enum into this one.
enum LiveRenderDecision: Equatable {
    case full
    case imposter
    case silhouette
    case hidden
}

/// The capture-mode grey-shape rule (spec §5, D-U67-12/D-U67-13,
/// T13), decided in one place:
///
/// 1. Not capturing → the live decision, always (the live view is
///    untouched by every part of this section).
/// 2. Mute-list HIDDEN first — a blocked avatar is invisible,
///    never a jelly (`decideRender` D57.1, the mute list beats
///    everything).
/// 3. Capture-mode opt-out → SILHOUETTE — only when the avatar's
///    `recording_consent == false` (unknown renders normally).
/// 4. Self is never greyed in our own recording (D-U67-13): the
///    flag governs OTHERS' recordings of us, not our own.
/// 5. Whole avatar, attachments included (D-U67-14): the shape is
///    a substitution, never an invisibility.
func captureRenderDecision(
    live liveDecision: LiveRenderDecision,
    recordingConsent: Bool?,
    isSelf: Bool,
    isMuted: Bool,
    isCapturing: Bool
) -> LiveRenderDecision {
    guard isCapturing else { return liveDecision }
    if isMuted { return .hidden }
    if isSelf { return liveDecision }
    if recordingConsent == false { return .silhouette }
    return liveDecision
}

/// Name-tag suppression in the capture frame only (spec §5,
/// D-U67-15): while recording, an opted-out avatar's name tag is
/// hidden in the captured frame; the same avatar's name tag is
/// visible in the live view at the same moment. Live name tags
/// are ALWAYS visible (abuse-report visibility). Never self —
/// our own tag is ours to show in our own recording.
func isNameTagHiddenInCapture(
    recordingConsent: Bool?,
    isSelf: Bool,
    isCapturing: Bool
) -> Bool {
    isCapturing && !isSelf && recordingConsent == false
}

/// Chat bubbles stay in the capture frame (D-U67-15): they are
/// chat content, not identity, and suppressing them would hide
/// conversation. Only the name tag is suppressed.
func isChatBubbleShownInCapture() -> Bool { true }

/// The result of a session-flag push attempt (spec §2.2). There is
/// no core function to call until B8.17 lands — `.pendingBase`
/// is the honest answer while the session exists, never a faked
/// success.
enum RecordingConsentPushResult: Equatable {
    /// No session exists — nothing to push to (T4 pre-login).
    case noSession
    /// A session exists but the core has no `lp_set_recording_
    /// consent` yet (B8.17 unlanded) — the stored value is
    /// re-pushed at the next login once the call exists.
    case pendingBase
    /// The stored value was pushed once via the core action.
    case pushed
}

/// The per-account recording-consent file. The shell owns the
/// file, the core owns the session flag (D-U67-5, B8.17 O3): the
/// value persists per account in this store under key
/// `recording_consent`, scoped by the account slug — the same
/// scoping the login profiles use. If the store cannot scope
/// per-account, the claim session adds a dedicated per-account
/// file and records it; an identity-bound preference is never
/// silently shared per-machine.
///
/// Format (shell-defined v1 — the claim pins the key name,
/// O-U67-3; this file RECOMMENDS `recording_consent`, the claim
/// governs if it pins otherwise):
/// ```
/// # linkpoint-recording-consent v1
/// recording_consent=true
/// ```
/// A missing file is the default (consent `true`, toggle OFF);
/// a file that cannot be decoded as UTF-8, or whose key is
/// absent/unparseable, fails safe to the default — a bad file can
/// never silently opt the user out. No file is written while the
/// toggle is disabled (D-U67-6) — the file appears the first time
/// the toggle is live and flipped.
enum RecordingConsentStore {

    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-recording-
    /// consent v1`), not in the name — a v2 format, if one ever
    /// lands, reuses this file.
    static let fileName = "recording-consent.txt"

    /// The settings key, as recommended to the B8.17 claim
    /// (spec §2.1, O-U67-3).
    static let settingsKey = "recording_consent"

    /// The file header line.
    static let fileHeader = "# linkpoint-recording-consent v1"

    /// The account's privacy directory:
    /// Application Support/linkpoint/privacy/<grid>_<name>/.
    /// The name is sanitized the same way as the file name.
    static func settingsDirectory(gridKey: String, name: String) -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("privacy", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// The account's settings file URL.
    static func settingsURL(gridKey: String, name: String) -> URL? {
        settingsDirectory(gridKey: gridKey, name: name)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// True when the account has a settings file on disk.
    static func exists(gridKey: String, name: String) -> Bool {
        guard let url = settingsURL(gridKey: gridKey, name: name) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Load the account's stored consent, or nil when there is no
    /// file (the bridge then uses the default — consent `true`).
    /// A file that cannot be decoded as UTF-8, or whose key is
    /// absent/unparseable, is treated as absent: the default
    /// stands, never a silent opt-out.
    static func load(gridKey: String, name: String) -> Bool? {
        guard let url = settingsURL(gridKey: gridKey, name: name),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return consent(from: text)
    }

    /// Parse the v1 file text. Returns nil when the key is absent
    /// or unparseable — the caller treats nil as the default.
    /// Tolerant: unknown lines are ignored, so a future v1
    /// extension never breaks an old reader.
    static func consent(from text: String) -> Bool? {
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix(settingsKey + "=") else { continue }
            let value = String(line.dropFirst(settingsKey.count + 1))
                .trimmingCharacters(in: .whitespaces).lowercased()
            if value == "true" { return true }
            if value == "false" { return false }
            return nil
        }
        return nil
    }

    /// Serialize a consent value as v1 file text.
    static func serialize(consent: Bool) -> String {
        "\(fileHeader)\n\(settingsKey)=\(consent ? "true" : "false")\n"
    }

    /// Save a consent value as the account's settings file,
    /// creating the account directory when needed. Returns false
    /// when the save failed (no Application Support directory, or
    /// the write threw) — the bridge reports it instead of
    /// pretending the save landed.
    @discardableResult
    static func save(_ consent: Bool, gridKey: String, name: String) -> Bool {
        guard let url = settingsURL(gridKey: gridKey, name: name),
              let directory = settingsDirectory(gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            try serialize(consent: consent).write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// The shared sanitizer: letters/digits/`-_.` survive, anything
    /// else (including `/` and `\`) becomes `_`. This is what stops
    /// a grid key or avatar name like `../../x` from escaping the
    /// account directory.
    static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }
}
