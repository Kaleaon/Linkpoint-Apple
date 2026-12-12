// Linkpoint for iOS — shared per-account Application Support file store.
//
// Centralises per-account directory resolution, path sanitization, and
// atomic file I/O under `Application Support/linkpoint/<category>/<grid>_<name>/`
// for all per-account stores in Linkpoint. Pure Foundation — no UIKit,
// SwiftUI, or `linkpoint_base` imports — so both the Xcode app target and
// SwiftPM `LinkpointCore` / `LinkpointTests` compile it cleanly.

import Foundation

/// Reusable per-account file store rooted at
/// `<root>/linkpoint/<category>/<sanitizedGrid>_<sanitizedName>/`.
struct AccountFileStore {

    /// Sanitization policy for path tokens (grid key, avatar name, file stem).
    enum SanitizationPolicy: Equatable {
        /// Keeps consecutive `_` characters intact (legacy behaviour of the
        /// twelve non-macro per-account stores).
        case preserveUnderscoreRuns
        /// Collapses consecutive `_` characters into a single `_` (matches
        /// Android `sanitizeFileToken`; used by `MacroScriptStore` and
        /// `DiagnosticsStore`).
        case collapseUnderscoreRuns
    }

    private static let allowedScalars = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "-_."))

    /// Subdirectory under `linkpoint/` (e.g. `"camera"`, `"macros"`, `"map"`).
    let category: String

    /// Policy controlling whether consecutive `_` characters are preserved or collapsed.
    let sanitizationPolicy: SanitizationPolicy

    /// Optional injected root directory (used by unit tests instead of
    /// `Application Support`). When `nil`, resolves `.applicationSupportDirectory`.
    let rootDirectory: URL?

    private let fileManager: FileManager

    init(
        category: String,
        sanitizationPolicy: SanitizationPolicy = .preserveUnderscoreRuns,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.category = category
        self.sanitizationPolicy = sanitizationPolicy
        self.rootDirectory = rootDirectory
        self.fileManager = fileManager
    }

    /// Sanitize a path token using an explicit policy.
    /// Letters, digits, `-`, `_`, and `.` survive; anything else (including
    /// `/` and `\`) becomes `_`.
    static func sanitize(_ raw: String, policy: SanitizationPolicy) -> String {
        switch policy {
        case .preserveUnderscoreRuns:
            return String(raw.unicodeScalars.map {
                allowedScalars.contains($0) ? Character($0) : "_"
            })
        case .collapseUnderscoreRuns:
            var out = ""
            var lastWasUnderscore = false
            for scalar in raw.unicodeScalars {
                let ch: Character = allowedScalars.contains(scalar) ? Character(scalar) : "_"
                if ch == "_" {
                    if lastWasUnderscore { continue }
                    lastWasUnderscore = true
                } else {
                    lastWasUnderscore = false
                }
                out.append(ch)
            }
            return out
        }
    }

    /// Sanitize a path token using this store's configured policy.
    func sanitize(_ raw: String) -> String {
        Self.sanitize(raw, policy: sanitizationPolicy)
    }

    /// Resolve `<root>/linkpoint/<category>/<sanitizedGrid>_<sanitizedName>/`.
    func directory(gridKey: String, name: String) -> URL? {
        guard let root = resolvedRootDirectory() else {
            return nil
        }
        let account = "\(sanitize(gridKey))_\(sanitize(name))"
        return root
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent(category, isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
    }

    /// Resolve a file URL inside the account's directory.
    func fileURL(fileName: String, gridKey: String, name: String) -> URL? {
        directory(gridKey: gridKey, name: name)?
            .appendingPathComponent(fileName, isDirectory: false)
    }

    /// True when the account's file exists on disk.
    func exists(fileName: String, gridKey: String, name: String) -> Bool {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return false
        }
        return fileManager.fileExists(atPath: url.path)
    }

    /// Load a UTF-8 text file, or `nil` when absent or undecodable as UTF-8.
    func loadString(fileName: String, gridKey: String, name: String) -> String? {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Atomically write a UTF-8 text file, creating parent directories as needed.
    @discardableResult
    func saveString(_ text: String, fileName: String, gridKey: String, name: String) -> Bool {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    /// Load a binary file, or `nil` when absent or unreadable.
    func loadData(fileName: String, gridKey: String, name: String) -> Data? {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return nil
        }
        return try? Data(contentsOf: url)
    }

    /// Atomically write binary data, creating parent directories as needed.
    @discardableResult
    func saveData(_ data: Data, fileName: String, gridKey: String, name: String) -> Bool {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return false
        }
        do {
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try data.write(to: url, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    /// List file names inside the account's directory. Returns `[]` when the
    /// directory does not exist (never creates the directory).
    func listFileNames(gridKey: String, name: String) -> [String] {
        guard let directory = directory(gridKey: gridKey, name: name),
              let files = try? fileManager.contentsOfDirectory(
                  at: directory, includingPropertiesForKeys: nil
              ) else {
            return []
        }
        return files.map { $0.lastPathComponent }
    }

    /// Remove a file from the account's directory. When `missingSucceeds` is
    /// `true`, returns `true` if the file already does not exist.
    @discardableResult
    func remove(
        fileName: String,
        gridKey: String,
        name: String,
        missingSucceeds: Bool = false
    ) -> Bool {
        guard let url = fileURL(fileName: fileName, gridKey: gridKey, name: name) else {
            return false
        }
        if missingSucceeds && !fileManager.fileExists(atPath: url.path) {
            return true
        }
        do {
            try fileManager.removeItem(at: url)
            return true
        } catch {
            return false
        }
    }

    private func resolvedRootDirectory() -> URL? {
        if let rootDirectory {
            return rootDirectory
        }
        return fileManager.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first
    }
}
