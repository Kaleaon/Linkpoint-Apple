// Linkpoint for iOS — voice-processing settings file store (U-62, mirror cycle 18).
//
// The per-account voice-processing settings file. The shell owns the
// file, the core owns the format (D56.5 pattern): the file holds the
// `# linkpoint-voice-processing-settings v1` text the core's
// `VoiceProcessingSettings.serialize()` / `parse()` define — the
// bridge writes the core's own `voiceProcessingSettingsText()` when a
// session is live, and the Swift mirror's `serialize()` / `parse()`
// when it is not (same bytes, verified by the round-trip vectors in
// docs/VOICE-MODERATION-IOS.md).
//
// iOS parameters honoured (the CameraPresetStore pattern):
// - Sandbox: Application Support is app-private storage — no file
//   provider, no shared container, no iCloud sync. A settings file
//   is the user's own file on this device; it never leaves the
//   sandbox except through the user's own explicit export (not
//   built here).
// - One file per account: `linkpoint/voice/<grid>_<name>/` — the
//   same account-directory shape as the camera preset store.
// - File names are sanitized: the account pieces come from the grid
//   key and the avatar name, so a hostile or mistaken value (path
//   separators, `..`) must never escape the account directory.
// - No background execution: the file is read at login while the app
//   is foregrounded, and written on every settings edit while the
//   app is foregrounded.

import Foundation

/// The per-account voice-processing settings file. Pure file I/O —
/// no base calls, no session needed, so the settings view can load
/// and save before any login (the apply itself needs a session).
enum VoiceProcessingSettingsStore {

    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-voice-processing-
    /// settings v1`), not in the name — a v2 format, if one ever
    /// lands, reuses this file.
    static let fileName = "voice-processing.txt"

    /// The account's voice directory:
    /// Application Support/linkpoint/voice/<grid>_<name>/.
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
            .appendingPathComponent("voice", isDirectory: true)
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

    /// Load the account's settings file text, or nil when there is
    /// no file (the bridge then uses the viewer defaults). A file
    /// that cannot be decoded as UTF-8 is treated as absent — the
    /// core parser works on text, and a binary file is never a
    /// settings file.
    static func load(gridKey: String, name: String) -> String? {
        guard let url = settingsURL(gridKey: gridKey, name: name) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Save settings text as the account's settings file, creating
    /// the account directory when needed. Returns false when the
    /// save failed (no Application Support directory, or the write
    /// threw) — the bridge reports it instead of pretending the
    /// save landed.
    @discardableResult
    static func save(_ text: String, gridKey: String, name: String) -> Bool {
        guard let url = settingsURL(gridKey: gridKey, name: name),
              let directory = settingsDirectory(gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            try text.write(to: url, atomically: true, encoding: .utf8)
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
