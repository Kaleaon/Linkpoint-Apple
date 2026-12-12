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
enum VoiceProcessingSettingsStore: AccountTextFileStore {

    /// Subdirectory under `Application Support/linkpoint/`.
    static let category = "voice"

    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-voice-processing-
    /// settings v1`), not in the name — a v2 format, if one ever
    /// lands, reuses this file.
    static let fileName = "voice-processing.txt"
}
