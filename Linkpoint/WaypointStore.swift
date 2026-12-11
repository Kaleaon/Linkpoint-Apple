// Linkpoint for iOS — per-account waypoint file (U-79, design §14).
//
// The waypoint's per-account store (spec §6.6, D-U79-11 proposal):
// one waypoint per account, written on set/clear, in the
// `# linkpoint-camera-presets v1` shape — a small versioned text
// file under the shell's per-account store.
//
// FILE + FORMAT PINNED HERE (the brief's target):
// - File: Application Support/linkpoint/map/<grid>_<name>/waypoint.txt
//   — the same account-directory shape as the camera preset store
//   (`linkpoint/camera/<grid>_<name>/`) and the macro script store.
// - Format: `# linkpoint-waypoint v1` (header line, version inside
//   the file, not in the name — a v2 format, if one ever lands,
//   reuses this file), then one `key=value` line per field:
//   `handle`, `region`, `x`, `y`, `z`, `source`, `sender`,
//   `type`, `created`.
// - The format is SHELL-OWNED: no base `Waypoint` /
//   `WaypointStore` exists (zero hits in base commonMain at
//   base-seed HEAD 9ab9dd4 — do NOT invent a base format). If the
//   U-79 base claim lands a core format, this file migrates to it
//   and this store becomes a thin reader (the camera-preset
//   D56.5 pattern: shell owns the file, core owns the format).
//
// CLAIM-DECIDES (O353.5, G-U79-4): the claim decides whether M2
// ships the waypoint persisted or session-only — until it does,
// the §6.6 proposal (persist per account) is what this store
// implements. If the claim decides session-only, flip
// `isPersistenceEnabled` to false and the bridge keeps the
// waypoint in memory only; the file + format stay pinned for the
// later decision. The waypoint is never persisted to a shared or
// grid-visible store — a waypoint is self-only unless shared (§11).
//
// iOS parameters honoured (same as CameraPresetStore):
// - Sandbox: Application Support is app-private storage — no file
//   provider, no shared container, no iCloud sync. A waypoint
//   file is the user's own file on this device; it never leaves
//   the sandbox except through the user's own explicit export
//   (not built here).
// - One file per account: `linkpoint/map/<grid>_<name>/`.
// - File names are sanitized: the account pieces come from the
//   grid key and the avatar name, so a hostile or mistaken value
//   (path separators, `..`) must never escape the account
//   directory.
// - No background execution: the file is read at login while the
//   app is foregrounded, and written on every set/clear while the
//   app is foregrounded.
// - Load is all-or-nothing: a malformed record returns nil and
//   applies nothing — the caller keeps its own (empty) waypoint
//   (the DirectorPersistence precedent).
//
// UNVERIFIED-ON-APPLE: no Xcode compile here — Apple proof pending.

import Foundation

/// The per-account waypoint file. Pure file I/O — no base calls,
/// no session needed to load or save, so the bridge can load the
/// waypoint at login and save it on set/clear.
enum WaypointStore {
    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-waypoint v1`),
    /// not in the name — a v2 format, if one ever lands, reuses
    /// this file.
    static let fileName = "waypoint.txt"

    /// The format header (first line of the file).
    static let formatHeader = "# linkpoint-waypoint v1"

    /// The claim-decides gate (O353.5, G-U79-4): the §6.6
    /// proposal persists the waypoint per account; if the claim
    /// decides session-only, flip this to false. The bridge
    /// checks this flag before every load/save — it never reads
    /// or writes the file when the flag is off.
    static let isPersistenceEnabled = true

    /// The account's waypoint directory:
    /// Application Support/linkpoint/map/<grid>_<name>/.
    /// The name is sanitized the same way as the file name.
    static func waypointDirectory(gridKey: String, name: String) -> URL? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("map", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// The account's waypoint file URL.
    static func waypointURL(gridKey: String, name: String) -> URL? {
        waypointDirectory(gridKey: gridKey, name: name)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// Whether a waypoint file exists for the account.
    static func exists(gridKey: String, name: String) -> Bool {
        guard let url = waypointURL(gridKey: gridKey, name: name) else {
            return false
        }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Load the account's waypoint. A missing file returns nil
    /// (no waypoint set — not an error). A malformed file returns
    /// nil too (fail-safe parse — the caller keeps its own empty
    /// waypoint; the bad file is left in place for inspection,
    /// never silently rewritten).
    static func load(gridKey: String, name: String) -> MinimapWaypoint? {
        guard isPersistenceEnabled else { return nil }
        guard let url = waypointURL(gridKey: gridKey, name: name),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        return parse(text)
    }

    /// Save the account's waypoint. Creates the account directory
    /// when needed. Returns false when the file cannot be written
    /// (the in-memory waypoint is unaffected — the caller keeps
    /// it and reports the failure).
    @discardableResult
    static func save(_ waypoint: MinimapWaypoint, gridKey: String, name: String) -> Bool {
        guard isPersistenceEnabled else { return false }
        guard let url = waypointURL(gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try serialize(waypoint).write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// Clear the account's waypoint file. Returns true when the
    /// file is gone — including when it never existed.
    @discardableResult
    static func clear(gridKey: String, name: String) -> Bool {
        guard isPersistenceEnabled else { return false }
        guard let url = waypointURL(gridKey: gridKey, name: name) else {
            return false
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return true
        }
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch {
            return false
        }
    }

    /// Serialize one waypoint to the v1 text format.
    static func serialize(_ waypoint: MinimapWaypoint) -> String {
        var lines = [formatHeader]
        lines.append("handle=\(waypoint.regionHandle)")
        if let region = waypoint.regionName {
            lines.append("region=\(escape(region))")
        }
        lines.append("x=\(waypoint.x)")
        lines.append("y=\(waypoint.y)")
        lines.append("z=\(waypoint.z)")
        lines.append("source=\(waypoint.source.fileWord)")
        if let sender = waypoint.sender {
            lines.append("sender=\(escape(sender))")
        }
        if let type = waypoint.pingType {
            lines.append("type=\(escape(type))")
        }
        lines.append("created=\(waypoint.createdAtMs)")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Parse the v1 text format. All-or-nothing: any missing or
    /// malformed required field (`handle`, `x`, `y`, `z`,
    /// `source`, `created`, or a wrong header) returns nil.
    /// Unknown keys are ignored (forward compatibility — a v1
    /// reader never chokes on a v2 file's extra lines, it just
    /// refuses the header).
    static func parse(_ text: String) -> MinimapWaypoint? {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first, first == formatHeader else {
            return nil
        }
        var fields: [String: String] = [:]
        for line in lines.dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let equals = trimmed.firstIndex(of: "=") else { return nil }
            let key = String(trimmed[..<equals])
            let value = String(trimmed[trimmed.index(after: equals)...])
            fields[key] = value
        }
        guard let handleText = fields["handle"], let handle = Int64(handleText),
              let xText = fields["x"], let x = Double(xText),
              let yText = fields["y"], let y = Double(yText),
              let zText = fields["z"], let z = Double(zText),
              let sourceWord = fields["source"], let source = WaypointSource.from(fileWord: sourceWord),
              let createdText = fields["created"], let created = Int64(createdText) else {
            return nil
        }
        // Region-local metres are 0–256 on a region; a waypoint
        // outside that range is a corrupt file, not a waypoint.
        // (A cross-region waypoint still carries ITS region's
        // local coords — same range.)
        guard (0 ... 256).contains(x), (0 ... 256).contains(y) else {
            return nil
        }
        return MinimapWaypoint(
            regionHandle: handle,
            regionName: fields["region"].map(unescape),
            x: x, y: y, z: z,
            source: source,
            sender: fields["sender"].map(unescape),
            pingType: fields["type"].map(unescape),
            createdAtMs: created
        )
    }

    /// Escape a free-text value for one `key=value` line: the
    /// value never contains a newline or `=` at the start, so a
    /// hostile or mistaken name cannot smuggle a second field
    /// into the file.
    private static func escape(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "=", with: "\\=")
    }

    private static func unescape(_ raw: String) -> String {
        var out = ""
        var escaped = false
        for char in raw {
            if escaped {
                switch char {
                case "n": out.append("\n")
                case "=": out.append("=")
                case "\\": out.append("\\")
                default: out.append(char)
                }
                escaped = false
            } else if char == "\\" {
                escaped = true
            } else {
                out.append(char)
            }
        }
        if escaped { out.append("\\") }
        return out
    }

    /// Sanitize an account piece (grid key / avatar name) for a
    /// path component — the CameraPresetStore rule, verbatim:
    /// alphanumerics + `-_.`, everything else becomes `_`.
    static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
    }
}
