// Linkpoint for iOS — language-preference file store (U-63, mirror cycle 24).
//
// The per-account language-preference file. The shell owns the
// file, the core owns the format (D56.5 pattern): the file holds
// the `# linkpoint-language-preference v1` text the core's
// `LanguagePreference.serialize()` / `parse()` define — the
// bridge writes the core's own `languagePreferenceText()` when a
// session is live, and the Swift mirror's `serialize()` /
// `parse()` when it is not (same bytes, verified by the
// round-trip vectors in docs/I18N-IOS.md).
//
// iOS parameters honoured (the VoiceProcessingSettingsStore
// pattern):
// - Sandbox: Application Support is app-private storage — no file
//   provider, no shared container, no iCloud sync. A settings
//   file is the user's own file on this device; it never leaves
//   the sandbox except through the user's own explicit export
//   (not built here).
// - One file per account: `linkpoint/language/<grid>_<name>/` —
//   the same account-directory shape as the camera preset /
//   voice-processing / recording-consent stores.
// - File names are sanitized: the account pieces come from the
//   grid key and the avatar name, so a hostile or mistaken value
//   (path separators, `..`) must never escape the account
//   directory.
// - No background execution: the file is read at login while the
//   app is foregrounded, and written on every settings edit while
//   the app is foregrounded.

import Foundation

/// The per-account language-preference file. Pure file I/O —
/// no base calls, no session needed, so the settings view can
/// load and save before any login (the apply itself needs a
/// session).
enum LanguagePreferenceStore: AccountTextFileStore {

    /// Subdirectory under `Application Support/linkpoint/`.
    static let category = "language"

    /// The file name inside the account directory. The format
    /// version lives inside the file (`#
    /// linkpoint-language-preference v1`), not in the name — a
    /// v2 format, if one ever lands, reuses this file.
    static let fileName = "language-preference.txt"
}
