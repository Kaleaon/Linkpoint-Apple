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
enum CameraPresetStore {

    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-camera-presets
    /// v1`), not in the name — a v2 format, if one ever lands,
    /// reuses this file.
    static let fileName = "camera-presets.txt"

    /// The account's preset directory:
    /// Application Support/linkpoint/camera/<grid>_<name>/.
    /// The name is sanitized the same way as the file name.
    static func presetDirectory(gridKey: String, name: String) -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("camera", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// The account's preset file URL.
    static func presetURL(gridKey: String, name: String) -> URL? {
        presetDirectory(gridKey: gridKey, name: name)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// True when the account has a preset file on disk.
    static func exists(gridKey: String, name: String) -> Bool {
        guard let url = presetURL(gridKey: gridKey, name: name) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Load the account's preset file text, or nil when there is no
    /// file (the bridge then uses the viewer defaults). A file that
    /// cannot be decoded as UTF-8 is treated as absent — the core
    /// parser works on text, and a binary file is never a preset
    /// file.
    static func load(gridKey: String, name: String) -> String? {
        guard let url = presetURL(gridKey: gridKey, name: name) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Save preset text as the account's preset file, creating the
    /// account directory when needed. Returns false when the save
    /// failed (no Application Support directory, or the write threw)
    /// — the bridge reports it instead of pretending the save
    /// landed.
    @discardableResult
    static func save(_ text: String, gridKey: String, name: String) -> Bool {
        guard let url = presetURL(gridKey: gridKey, name: name),
              let directory = presetDirectory(gridKey: gridKey, name: name) else {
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
