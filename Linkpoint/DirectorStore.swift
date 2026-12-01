// Linkpoint for iOS — Director track file store (U-66, design §14).
//
// The per-account Director track files. The shell owns the file,
// the core owns the format (D66.5, the `linkpoint-pose`
// precedent): each file holds the JSON encoding of the core's
// `linkpoint-director` v1 map (DirectorPersistence.swift).
// One file per track, per account:
// `linkpoint/director/<grid>_<name>/<track>.director.json`.
//
// iOS parameters honoured:
// - Sandbox: Application Support is app-private storage — no file
//   provider, no shared container, no iCloud sync. A track file is
//   the user's own file on this device; it never leaves the
//   sandbox except through the user's own explicit export (not
//   built here).
// - One file per account, per track: the same account-directory
//   shape as the camera preset / macro script stores.
// - File names are sanitized: the account pieces come from the
//   grid key and the avatar name, and the track name is user
//   text, so a hostile or mistaken value (path separators, `..`)
//   must never escape the account directory.
// - No background execution: the file is read at login while the
//   app is foregrounded, and written on every track edit while
//   the app is foregrounded.
// - Load is all-or-nothing: a corrupt file returns nil and the
//   file is left untouched — the caller keeps its own track, and
//   a bad file can never silently replace a good one.

import Foundation

/// The per-account Director track files. Pure file I/O — no base
/// calls, no session needed, so the sheet can list tracks before
/// any login (publishing / playback need a session).
enum DirectorStore {

    /// The file suffix inside the account directory. The format
    /// version lives inside the file (`"format":
    /// "linkpoint-director", "version": 1), not in the name — a
    /// v2 format, if one ever lands, reuses these files.
    static let fileSuffix = ".director.json"

    /// The account's track directory:
    /// Application Support/linkpoint/director/<grid>_<name>/.
    /// The name is sanitized the same way as the file name.
    static func trackDirectory(gridKey: String, name: String) -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("director", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// The file URL for a track of this name in this account.
    static func trackURL(trackName: String, gridKey: String, name: String) -> URL? {
        trackDirectory(gridKey: gridKey, name: name)?
            .appendingPathComponent("\(sanitize(trackName))\(fileSuffix)", isDirectory: false)
    }

    /// True when the account has a file for a track of this name.
    static func exists(trackName: String, gridKey: String, name: String) -> Bool {
        guard let url = trackURL(trackName: trackName, gridKey: gridKey, name: name) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// The account's saved track names (the file stems, in
    /// alphabetical order). An empty list when there is no
    /// directory yet — no directory is created by listing.
    static func trackNames(gridKey: String, name: String) -> [String] {
        guard let directory = trackDirectory(gridKey: gridKey, name: name) else {
            return []
        }
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        ) else {
            return []
        }
        return files
            .map { $0.lastPathComponent }
            .filter { $0.hasSuffix(fileSuffix) }
            .map { String($0.dropLast(fileSuffix.count)) }
            .sorted()
    }

    /// Load a track from the account's file, or nil when there is
    /// no file, the file cannot be decoded as UTF-8, or the record
    /// is malformed (wrong format, unknown version, bad keyframe).
    /// A corrupt file is left untouched — the caller keeps its own
    /// track.
    static func load(trackName: String, gridKey: String, name: String) -> DirectorTrackValue? {
        guard let url = trackURL(trackName: trackName, gridKey: gridKey, name: name),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return DirectorPersistence.loadTrackJSON(text)
    }

    /// Save a track as the account's file, creating the account
    /// directory when needed. The file name follows the track's
    /// own name, sanitized — a track renamed in the sheet saves
    /// under its new name (the old file is the caller's to delete).
    /// Returns false when the save failed (no Application Support
    /// directory, unserializable track, or the write threw) — the
    /// bridge reports it instead of pretending the save landed.
    @discardableResult
    static func save(_ track: DirectorTrackValue, gridKey: String, name: String) -> Bool {
        guard let json = DirectorPersistence.saveTrackJSON(track),
              let url = trackURL(trackName: track.name, gridKey: gridKey, name: name),
              let directory = trackDirectory(gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            try json.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// Delete a track's file. Returns false when there was no file
    /// or the delete threw — the bridge reports it instead of
    /// pretending the delete landed.
    @discardableResult
    static func delete(trackName: String, gridKey: String, name: String) -> Bool {
        guard let url = trackURL(trackName: trackName, gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            return false
        }
    }

    /// The shared sanitizer: letters/digits/`-_.` survive, anything
    /// else (including `/` and `\`) becomes `_`. This is what stops
    /// a grid key, avatar name or track name like `../../x` from
    /// escaping the account directory.
    static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }
}
