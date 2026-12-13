// Linkpoint for iOS — camera preset file store (U-61, design §14).
//
// The per-account camera preset file. The shell owns the file, the
// core owns the format (D56.5 pattern): the file holds the
// `# linkpoint-camera-presets v1` text the core's
// `CameraPresetSettings.serialize()` / `parse()` define — the bridge
// writes the core's own `cameraPresetSettingsText()` when a session
// is live, and the Swift mirror's `serialize()` / `parse()` when it
// is not (same bytes, verified by the round-trip vectors in
// docs/CAMERA-PRESETS-IOS.md).
//
// iOS parameters honoured:
// - Sandbox: Application Support is app-private storage — no file
//   provider, no shared container, no iCloud sync. A preset file is
//   the user's own file on this device; it never leaves the sandbox
//   except through the user's own explicit export (not built here).
// - One file per account: `linkpoint/camera/<grid>_<name>/` —
//   the same account-directory shape as the macro script store.
// - File names are sanitized: the account pieces come from the grid
//   key and the avatar name, so a hostile or mistaken value (path
//   separators, `..`) must never escape the account directory.
// - No background execution: the file is read at login while the app
//   is foregrounded, and written on every preset edit while the app
//   is foregrounded.

import Foundation

/// The per-account camera preset file. Pure file I/O — no base
/// calls, no session needed, so the picker can load and save
/// presets before any login (the apply/save/delete verbs themselves
/// need a session).
enum CameraPresetStore: AccountTextFileStore {

    /// Subdirectory under `Application Support/linkpoint/`.
    static let category = "camera"

    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-camera-presets
    /// v1`), not in the name — a v2 format, if one ever lands,
    /// reuses this file.
    static let fileName = "camera-presets.txt"

    /// The account's preset directory:
    /// Application Support/linkpoint/camera/<grid>_<name>/.
    static func presetDirectory(gridKey: String, name: String) -> URL? {
        settingsDirectory(gridKey: gridKey, name: name)
    }

    /// The account's preset file URL.
    static func presetURL(gridKey: String, name: String) -> URL? {
        settingsURL(gridKey: gridKey, name: name)
    }
}
