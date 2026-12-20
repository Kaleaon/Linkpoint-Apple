// Linkpoint for iOS — per-account chat & IM transcript store
// (mirror cycle 340, Android a60b1d1c "feat(viewer): add new UI
// layout packs and movement preferences", v2.0.0.106).
//
// Swift translation of Android `ChatLogStore.kt` (blob
// 5e2ffc127fba47783de2d6144c3b14450d3e5b0a, 6,392 B, 169 lines):
// one persisted line per local-chat / 1-to-1 IM / group-chat entry,
// tab-delimited with the same escapes, in the app-private
// Application Support directory — zero permissions, per account.
//
// File layout (Android `filesDir/chat_logs/<sanitized>/transcript.log`
// in iOS form — the same `linkpoint/<area>/<account>/` shape as
// MacroScriptStore's `linkpoint/macros/<grid>_<name>/`):
//   Application Support/linkpoint/chat_logs/<sanitized accountKey>/transcript.log
// where accountKey is "<grid>_<name>" (Android `activeAccountKey()`)
// and the store sanitizes it once (D340.1).
//
// The store takes its root directory, exactly like the Android
// constructor (`ChatLogStore(File(app.filesDir, "chat_logs"))`) —
// the bridge holds the one app instance (`appStore()`), and tests
// construct their own over a temp directory (the DiskByteCache
// precedent in CacheUpdatesAndPaymentsTests).
//
// iOS parameters honoured:
// - Sandbox: Application Support is app-private — no file provider,
//   no shared container, no iCloud sync. A transcript never leaves
//   the sandbox except through the user's own explicit export
//   (ChatLogHistoryView: ShareLink text share / fileExporter save).
// - No background execution: appends happen on the bridge's polled
//   refresh (SessionBridge.refreshGroupChat), never on a timer;
//   entries arriving between refreshes are recorded at the next one
//   (the id watermark means none are lost, only delayed).
// - The store runs all file I/O on a dedicated serial `.utility`
//   `DispatchQueue` (`linkpoint.chatlog.io`, Android's `lock` +
//   `Dispatchers.IO` in iOS form): the bridge enqueues appends
//   asynchronously from `@MainActor` without blocking, the sheet
//   awaits loads/clears off the main thread, and synchronous entry
//   points route through `ioQueue.sync` for unit tests. Files are
//   capped at 4 MiB / 8,000 lines, so reads remain bounded.
//
// Decisions (D340.x — see the cycle-340 LANDING-NOTE):
// - D340.1 Codec, sanitizeKey, retention, channels/filter/export
//   are verbatim translations of the Kotlin — the two stores read
//   each other's files byte-for-byte (same escapes, same layout).
// - D340.2 `channels()` keeps Android's LinkedHashMap rule: the
//   first appearance fixes the order, a repeat key REPLACES the
//   label (a renamed group shows its latest name).
// - D340.3 The record toggle lives in UserDefaults under Android's
//   key `chat_logs_enabled`, default true (Android Prefs.kt:571).
// - D340.4 `appendBatch` opens the file once per refresh batch;
//   single `append` delegates to it. Semantics per record are
//   identical (skip blank, trim, one trim check at the end).

import Foundation
#if canImport(CoreTransferable)
    import CoreTransferable
#endif
#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif

/// One persisted local-chat, direct-IM, or group-chat transcript line.
/// Field-for-field the Android `ChatLogRecord`.
struct ChatLogRecord: Equatable, Identifiable, Sendable {
    /// Base chat-row sequence number is NOT stored (the file is
    /// append-ordered); the epoch-ms arrival time is the record's
    /// time. `timestampMs` is `ChatEntry.timestampMs`.
    let timestampMs: Int64
    /// `"local"`, `"im_<sessionId>"`, or `"group_<groupId>"`
    /// (Android ViewerHost.kt:508-541).
    let channelKey: String
    /// `"Local Chat"`, `"IM · <partner>"`, `"Group · <name>"`.
    let channelLabel: String
    let senderName: String
    let message: String
    let outgoing: Bool

    /// List identity, Android's sheet-key shape
    /// (`timestamp_channel_sender_messageHash`): render-local only
    /// — Swift's `hashValue` is seeded per process, so this is
    /// never persisted or compared across launches.
    var id: String {
        "\(timestampMs)_\(channelKey)_\(senderName)_\(message.hashValue)"
    }
}

/// Outcome of a global-cap reclaim (Android `PurgeResult`).
struct ChatLogReclaimResult: Equatable, Sendable {
    var filesTrimmed: Int = 0
    var bytesFreed: Int64 = 0
}

/// The per-account transcript file store. Pure file I/O — no base
/// calls, no session needed, so the history sheet can load a past
/// account's log after logout (the file keeps it; the bridge only
/// appends while a session is live).
struct ChatLogStore: Sendable {
    /// The "all channels" key, verbatim from Android.
    static let channelAll = "all"
    /// The local-chat channel key, verbatim from Android.
    static let channelLocal = "local"

    /// 4 MiB per account, verbatim from Android
    /// (`DEFAULT_CHAT_LOG_MAX_BYTES`).
    static let defaultMaxLogBytes: Int64 = 4 * 1024 * 1024
    /// 1 MiB per account on constrained devices (Android
    /// `CONSTRAINED_CHAT_LOG_MAX_BYTES`, session 1493).
    static let constrainedMaxLogBytes: Int64 = 1 * 1024 * 1024
    /// 8,000 retained lines, verbatim from Android
    /// (`MAX_RETAINED_LINES`).
    private static let maxRetainedLines = 8_000
    /// 16 MiB across every account directory (Android
    /// `DEFAULT_CHAT_LOG_GLOBAL_MAX_BYTES`, cycle 732): the
    /// per-account cap alone let N accounts hold N x 4 MiB.
    static let defaultMaxGlobalLogBytes: Int64 = 16 * 1024 * 1024
    /// 4 MiB across every account on constrained devices
    /// (Android `CONSTRAINED_CHAT_LOG_GLOBAL_MAX_BYTES`).
    static let constrainedMaxGlobalLogBytes: Int64 = 4 * 1024 * 1024

    /// The store root: `.../linkpoint/chat_logs` (Android's
    /// `File(filesDir, "chat_logs")`). One sanitized account
    /// directory per account lives under it.
    let rootDir: URL

    /// Lock-held effective caps, shared by every copy of
    /// this struct value so a tier update through one copy
    /// is seen by all (session 1493; the s1492
    /// `DiagnosticsStore` lock-held-cap pattern). Copies
    /// already share `ioQueue`; the caps now share too.
    private final class CapBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storedMaxLogBytes: Int64
        private var storedMaxGlobalLogBytes: Int64

        init(maxLogBytes: Int64, maxGlobalLogBytes: Int64) {
            storedMaxLogBytes = max(0, maxLogBytes)
            storedMaxGlobalLogBytes = max(0, maxGlobalLogBytes)
        }

        var maxLogBytes: Int64 {
            lock.lock()
            defer { lock.unlock() }
            return storedMaxLogBytes
        }

        var maxGlobalLogBytes: Int64 {
            lock.lock()
            defer { lock.unlock() }
            return storedMaxGlobalLogBytes
        }

        /// Store clamped caps; report which ones lowered so
        /// the caller enforces only on a lower (Android
        /// `updateMaxLogBytes`).
        func update(
            maxLogBytes: Int64,
            maxGlobalLogBytes: Int64
        ) -> (perAccountLowered: Bool, globalLowered: Bool) {
            lock.lock()
            defer { lock.unlock() }
            let clamped = max(0, maxLogBytes)
            let clampedGlobal = max(0, maxGlobalLogBytes)
            let lowered = (
                perAccountLowered: clamped < storedMaxLogBytes,
                globalLowered: clampedGlobal < storedMaxGlobalLogBytes
            )
            storedMaxLogBytes = clamped
            storedMaxGlobalLogBytes = clampedGlobal
            return lowered
        }
    }

    private let capBox: CapBox

    /// Effective per-account byte ceiling; non-positive
    /// disables the oversize trim.
    var maxLogBytes: Int64 { capBox.maxLogBytes }

    /// Global byte ceiling across all account transcripts;
    /// non-positive disables global enforcement (Android's
    /// `maxGlobalLogBytes <= 0` rule). Injectable for tests.
    var maxGlobalLogBytes: Int64 { capBox.maxGlobalLogBytes }

    /// Dedicated serial utility queue for every file operation
    /// (Android's `lock` + `Dispatchers.IO` in iOS form): guarantees
    /// strict FIFO ordering across appends, trims, reads, and clears
    /// without blocking `@MainActor` or the cooperative thread pool.
    private let ioQueue = DispatchQueue(label: "linkpoint.chatlog.io", qos: .utility)

    /// Optional test hook invoked on `ioQueue` before each file op
    /// with `(operationName, Thread.isMainThread)`.
    private let onQueueOperation: (@Sendable (String, Bool) -> Void)?

    init(
        rootDir: URL,
        maxLogBytes: Int64 = ChatLogStore.defaultMaxLogBytes,
        maxGlobalLogBytes: Int64 = ChatLogStore.defaultMaxGlobalLogBytes,
        onQueueOperation: (@Sendable (String, Bool) -> Void)? = nil
    ) {
        self.rootDir = rootDir
        capBox = CapBox(
            maxLogBytes: maxLogBytes,
            maxGlobalLogBytes: maxGlobalLogBytes
        )
        self.onQueueOperation = onQueueOperation
    }

    /// Update the per-account and global ceilings in place
    /// (Android `updateMaxLogBytes`, session 1493): clamp at
    /// zero, and enforce immediately when either cap lowers
    /// — oversize transcripts trim to the retained-line
    /// window, then the global ceiling reclaims oldest
    /// inactive lines with no account protected. Raising a
    /// cap never resurrects trimmed lines.
    func updateMaxLogBytes(
        _ newMaxLogBytes: Int64,
        maxGlobalLogBytes newMaxGlobalLogBytes: Int64
    ) {
        let lowered = capBox.update(
            maxLogBytes: newMaxLogBytes,
            maxGlobalLogBytes: newMaxGlobalLogBytes
        )
        guard lowered.perAccountLowered || lowered.globalLowered else {
            return
        }
        ioQueue.sync {
            if lowered.perAccountLowered {
                for file in discoverTranscriptFiles() {
                    trimIfOversized(fileURL: file.url)
                }
            }
            if lowered.globalLowered || lowered.perAccountLowered {
                enforceGlobalCap(protectedAccountKey: nil)
            }
        }
    }

    /// The app's store: Application Support/linkpoint/chat_logs.
    /// Nil when the device reports no Application Support directory
    /// (then the bridge treats logging as unavailable, never as an
    /// error — loads read empty, appends no-op).
    static func appStore() -> ChatLogStore? {
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else {
            return nil
        }
        return ChatLogStore(rootDir: support
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("chat_logs", isDirectory: true))
    }

    /// The account's transcript directory:
    /// `<rootDir>/<sanitized accountKey>/`.
    func transcriptDirectory(accountKey: String) -> URL {
        let candidate = rootDir.appendingPathComponent(
            Self.sanitizeKey(accountKey), isDirectory: true
        )
        if AccountFileStore.isContained(candidate, within: rootDir) {
            return candidate
        }
        return rootDir.appendingPathComponent("default", isDirectory: true)
    }

    /// The account's transcript file URL.
    func transcriptURL(accountKey: String) -> URL {
        transcriptDirectory(accountKey: accountKey)
            .appendingPathComponent("transcript.log", isDirectory: false)
    }

    /// Append one record. Blank-after-trim messages are skipped
    /// (Android `append`); the message is stored trimmed.
    func append(accountKey: String, record: ChatLogRecord) {
        appendBatch(accountKey: accountKey, records: [record])
    }

    /// Append a batch (one refresh worth) in a single file open.
    /// Per-record semantics are `append`'s; the oversize trim runs
    /// once at the end, not once per line.
    func appendBatch(accountKey: String, records: [ChatLogRecord]) {
        guard !records.isEmpty else { return }
        ioQueue.sync {
            performAppendBatch(accountKey: accountKey, records: records)
        }
    }

    /// Enqueue a batch append onto the serial utility queue without
    /// blocking the caller. Preserves strict FIFO ordering with
    /// subsequent `appendBatchAsync`, `loadAllAsync`, and `clearAsync`
    /// calls.
    func enqueueAppendBatch(accountKey: String, records: [ChatLogRecord]) {
        guard !records.isEmpty else { return }
        ioQueue.async {
            performAppendBatch(accountKey: accountKey, records: records)
        }
    }

    /// Append a batch asynchronously on the serial utility queue.
    func appendBatchAsync(accountKey: String, records: [ChatLogRecord]) async {
        guard !records.isEmpty else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            ioQueue.async {
                performAppendBatch(accountKey: accountKey, records: records)
                continuation.resume()
            }
        }
    }

    /// Load every stored record for the account, in file order
    /// (oldest first). A missing file is an empty log, never an
    /// error; an unreadable file reads as empty (Android's
    /// `getOrDefault(emptyList())`).
    func loadAll(accountKey: String) -> [ChatLogRecord] {
        ioQueue.sync {
            performLoadAll(accountKey: accountKey)
        }
    }

    /// Load every stored record asynchronously on the serial utility
    /// queue.
    func loadAllAsync(accountKey: String) async -> [ChatLogRecord] {
        await withCheckedContinuation { (continuation: CheckedContinuation<[ChatLogRecord], Never>) in
            ioQueue.async {
                let records = performLoadAll(accountKey: accountKey)
                continuation.resume(returning: records)
            }
        }
    }

    /// Delete the account's transcript file. A missing file is a
    /// no-op (Android `clear`).
    func clear(accountKey: String) {
        ioQueue.sync {
            performClear(accountKey: accountKey)
        }
    }

    /// Delete the account's transcript file asynchronously on the
    /// serial utility queue.
    func clearAsync(accountKey: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            ioQueue.async {
                performClear(accountKey: accountKey)
                continuation.resume()
            }
        }
    }

    /// Total transcript bytes across every account directory
    /// under the root (Android `totalBytesOnDisk`).
    func totalBytesOnDisk() -> Int64 {
        ioQueue.sync { performTotalBytesOnDisk() }
    }

    /// Reclaim up to `bytesToFree` by trimming the oldest lines
    /// from inactive accounts' transcripts, oldest-modified
    /// first (Android `reclaimBytes`: inactive accounts first,
    /// the active segment is never deleted — here the protected
    /// account's file is never touched and every trimmed file
    /// keeps at least its newest line).
    func reclaimBytes(
        bytesToFree: Int64,
        protectedAccountKey: String? = nil
    ) -> ChatLogReclaimResult {
        guard bytesToFree > 0 else { return ChatLogReclaimResult() }
        return ioQueue.sync {
            performReclaimBytes(
                bytesToFree: bytesToFree,
                protectedAccountKey: protectedAccountKey
            )
        }
    }

    /// Queue-bound append implementation. Must execute on `ioQueue`.
    private func performAppendBatch(accountKey: String, records: [ChatLogRecord]) {
        onQueueOperation?("append", Thread.isMainThread)
        let lines = records.compactMap { record -> String? in
            let clean = record.message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return nil }
            return Self.encodeRecord(ChatLogRecord(
                timestampMs: record.timestampMs,
                channelKey: record.channelKey,
                channelLabel: record.channelLabel,
                senderName: record.senderName,
                message: clean,
                outgoing: record.outgoing
            ))
        }
        guard !lines.isEmpty else { return }
        let url = transcriptURL(accountKey: accountKey)
        let directory = transcriptDirectory(accountKey: accountKey)
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            let text = lines.joined(separator: "\n") + "\n"
            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(text.utf8))
            } else {
                try text.write(to: url, atomically: true, encoding: .utf8)
            }
            trimIfOversized(fileURL: url)
            enforceGlobalCap(protectedAccountKey: accountKey)
        } catch {
            // A failed append is silent by design (Android's
            // appendText throws the same way into the IO scope):
            // the transcript is a convenience copy — the live
            // chat flow in the core is untouched, and the next
            // refresh retries with a fresh watermark advance.
            return
        }
    }

    /// Queue-bound full-file load implementation. Must execute on `ioQueue`.
    private func performLoadAll(accountKey: String) -> [ChatLogRecord] {
        onQueueOperation?("load", Thread.isMainThread)
        let url = transcriptURL(accountKey: accountKey)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return Self.linesOf(text).compactMap { Self.decodeRecord($0) }
    }

    /// Queue-bound delete implementation. Must execute on `ioQueue`.
    private func performClear(accountKey: String) {
        onQueueOperation?("clear", Thread.isMainThread)
        let url = transcriptURL(accountKey: accountKey)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Split file text into lines the way the Kotlin `readLines` /
    /// `useLines` calls do: a trailing newline terminates the last
    /// line, it is not an empty line of its own.
    private static func linesOf(_ text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    /// When the file passes the per-account ceiling, keep
    /// only the last 8,000 lines (Android `trimIfOversized`).
    /// Must execute on `ioQueue`.
    private func trimIfOversized(fileURL: URL) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? NSNumber,
              maxLogBytes > 0,
              size.int64Value > maxLogBytes,
              let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        let kept = Array(Self.linesOf(text).suffix(Self.maxRetainedLines))
        try? kept.joined(separator: "\n").appending("\n")
            .write(to: fileURL, atomically: true, encoding: .utf8)
    }

    /// One account transcript on disk, for global accounting.
    private struct TranscriptFile {
        let url: URL
        let sizeBytes: Int64
        let modifiedAt: Date
    }

    /// Every `<root>/<account>/transcript.log` present. Must
    /// execute on `ioQueue`.
    private func discoverTranscriptFiles() -> [TranscriptFile] {
        let children = (try? FileManager.default.contentsOfDirectory(
            at: rootDir, includingPropertiesForKeys: nil
        )) ?? []
        var files: [TranscriptFile] = []
        for child in children {
            let url = child.appendingPathComponent("transcript.log", isDirectory: false)
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = attrs[.size] as? NSNumber else { continue }
            files.append(TranscriptFile(
                url: url,
                sizeBytes: max(0, size.int64Value),
                modifiedAt: (attrs[.modificationDate] as? Date) ?? .distantPast
            ))
        }
        return files
    }

    private func performTotalBytesOnDisk() -> Int64 {
        discoverTranscriptFiles().reduce(Int64(0)) { total, file in
            let (sum, overflow) = total.addingReportingOverflow(file.sizeBytes)
            return overflow ? Int64.max : sum
        }
    }

    /// After an append, trim inactive transcripts back under the
    /// global ceiling; the appending account is protected, so
    /// the total may stay over the cap when it alone exceeds it
    /// (its own 4 MiB trim still applies). Must execute on
    /// `ioQueue`.
    private func enforceGlobalCap(protectedAccountKey: String?) {
        guard maxGlobalLogBytes > 0 else { return }
        let overflow = performTotalBytesOnDisk() - maxGlobalLogBytes
        guard overflow > 0 else { return }
        _ = performReclaimBytes(
            bytesToFree: overflow,
            protectedAccountKey: protectedAccountKey
        )
    }

    private func performReclaimBytes(
        bytesToFree: Int64,
        protectedAccountKey: String?
    ) -> ChatLogReclaimResult {
        guard bytesToFree > 0 else { return ChatLogReclaimResult() }
        let protectedDir = protectedAccountKey.map {
            transcriptDirectory(accountKey: $0).standardizedFileURL.path
        }
        let candidates = discoverTranscriptFiles()
            .filter {
                $0.url.deletingLastPathComponent().standardizedFileURL.path != protectedDir
            }
            .sorted {
                if $0.modifiedAt != $1.modifiedAt {
                    return $0.modifiedAt < $1.modifiedAt
                }
                return $0.url.path < $1.url.path
            }
        var filesTrimmed = 0
        var bytesFreed: Int64 = 0
        for candidate in candidates {
            if bytesFreed >= bytesToFree { break }
            guard let text = try? String(contentsOf: candidate.url, encoding: .utf8)
            else { continue }
            let lines = Self.linesOf(text)
            guard lines.count > 1 else { continue }
            var dropCount = 0
            var freedHere: Int64 = 0
            while dropCount < lines.count - 1,
                  bytesFreed + freedHere < bytesToFree {
                freedHere += Int64(lines[dropCount].utf8.count) + 1
                dropCount += 1
            }
            guard dropCount > 0 else { continue }
            let kept = Array(lines.dropFirst(dropCount))
            do {
                try kept.joined(separator: "\n").appending("\n")
                    .write(to: candidate.url, atomically: true, encoding: .utf8)
            } catch {
                continue
            }
            filesTrimmed += 1
            bytesFreed += freedHere
        }
        return ChatLogReclaimResult(filesTrimmed: filesTrimmed, bytesFreed: bytesFreed)
    }

    // MARK: - Key + codec (verbatim from ChatLogStore.kt)

    /// Lowercase, `[^a-z0-9._-]` → `_`, blank or dot-only → `"default"`
    /// (Android `sanitizeKey`). Non-ASCII folds to `_` — the
    /// regex admits ASCII only, so a grid or name with accents
    /// lands in the same sanitized bucket on both platforms.
    static func sanitizeKey(_ raw: String) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespaces).lowercased()
        var out = ""
        out.reserveCapacity(lowered.count)
        for scalar in lowered.unicodeScalars {
            let v = scalar.value
            if (v >= 97 && v <= 122) || (v >= 48 && v <= 57)
                || v == 46 || v == 95 || v == 45 {
                out.unicodeScalars.append(scalar)
            } else {
                out.append("_")
            }
        }
        if out.trimmingCharacters(in: CharacterSet(charactersIn: ".")).isEmpty {
            return "default"
        }
        return out
    }

    /// Escape one field: `\` → `\\`, tab → `\t`, newline → `\n`,
    /// carriage return stripped (Android `esc`).
    private static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "\\": out += "\\\\"
            case "\t": out += "\\t"
            case "\n": out += "\\n"
            case "\r": break
            default: out.append(ch)
            }
        }
        return out
    }

    /// Unescape one field (Android `unesc`): `\t` / `\n` / `\\`
    /// decode; any other `\x` drops the backslash and keeps `x`
    /// (pinned by test — the two codecs must agree on foreign
    /// files, not just on their own output); a trailing lone
    /// backslash stays literal.
    private static func unescape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        var index = s.startIndex
        while index < s.endIndex {
            let ch = s[index]
            if ch == "\\" {
                let next = s.index(after: index)
                if next < s.endIndex {
                    switch s[next] {
                    case "\\": out.append("\\")
                    case "t": out.append("\t")
                    case "n": out.append("\n")
                    default: out.append(s[next])
                    }
                    index = s.index(after: next)
                } else {
                    out.append(ch)
                    index = next
                }
            } else {
                out.append(ch)
                index = s.index(after: index)
            }
        }
        return out
    }

    /// Encode one record as a tab-delimited line of 6 fields
    /// (Android `encodeRecord`).
    static func encodeRecord(_ record: ChatLogRecord) -> String {
        "\(record.timestampMs)\t\(escape(record.channelKey))\t\(escape(record.channelLabel))\t\(escape(record.senderName))\t\(record.outgoing ? "1" : "0")\t\(escape(record.message))"
    }

    /// Decode one line, or nil when it is blank, has fewer than 6
    /// fields, or the timestamp is not a number (Android
    /// `decodeRecord`). Fields past the 6th are ignored, exactly
    /// as Kotlin's `parts[5]` ignores them. A leading `+` on the
    /// timestamp is accepted (Kotlin `toLongOrNull` accepts it;
    /// Swift's `Int64(_:)` does not).
    static func decodeRecord(_ line: String) -> ChatLogRecord? {
        if line.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
        guard parts.count >= 6 else { return nil }
        let tsText = parts[0].hasPrefix("+") ? String(parts[0].dropFirst()) : String(parts[0])
        guard let ts = Int64(tsText) else { return nil }
        return ChatLogRecord(
            timestampMs: ts,
            channelKey: unescape(String(parts[1])),
            channelLabel: unescape(String(parts[2])),
            senderName: unescape(String(parts[3])),
            message: unescape(String(parts[5])),
            outgoing: parts[4] == "1"
        )
    }

    /// Ordered list of distinct channels (`key` to display label)
    /// present in `records` (Android `channels`): "All" first, then
    /// first-appearance order; a blank label falls back to the key;
    /// a repeat key REPLACES the label (a renamed group shows its
    /// latest name) but keeps its first-appearance position.
    static func channels(
        records: [ChatLogRecord],
        allLabel: String = "All"
    ) -> [(key: String, label: String)] {
        var result: [(key: String, label: String)] = [(key: channelAll, label: allLabel)]
        var indexByKey: [String: Int] = [channelAll: 0]
        for record in records where !record.channelKey.isEmpty {
            let label = record.channelLabel.isEmpty ? record.channelKey : record.channelLabel
            if let index = indexByKey[record.channelKey] {
                result[index].label = label
            } else {
                indexByKey[record.channelKey] = result.count
                result.append((key: record.channelKey, label: label))
            }
        }
        return result
    }

    /// Pure case-insensitive search and channel filter over loaded
    /// records (Android `filter`): the query matches message,
    /// sender, or channel label; the channel gate is exact, or
    /// `"all"` for every channel.
    static func filter(
        records: [ChatLogRecord],
        query: String,
        channelKey: String = channelAll
    ) -> [ChatLogRecord] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        let matchAllChannels = channelKey == channelAll
        if matchAllChannels && trimmedQuery.isEmpty {
            return records
        }
        if trimmedQuery.isEmpty {
            return records.filter { $0.channelKey == channelKey }
        }
        return records.filter { record in
            if !matchAllChannels && record.channelKey != channelKey {
                return false
            }
            return record.message.range(of: trimmedQuery, options: .caseInsensitive) != nil
                || record.senderName.range(of: trimmedQuery, options: .caseInsensitive) != nil
                || record.channelLabel.range(of: trimmedQuery, options: .caseInsensitive) != nil
        }
    }

    private static let exportDateFormatterLock = NSLock()
    private static let exportDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    /// Format filtered records as a clean UTF-8 plain-text
    /// transcript for export/sharing (Android
    /// `formatPlainTextExport`): the header is byte-identical
    /// (including the em dash), timestamps are `yyyy-MM-dd
    /// HH:mm:ss` in the device time zone (Android's
    /// `SimpleDateFormat` default), outgoing lines sign as `You`.
    static func formatPlainTextExport(
        records: [ChatLogRecord],
        accountLabel: String,
        channelLabel: String = "All Channels",
        authorYou: String = "You"
    ) -> String {
        let header = "# Linkpoint Chat Log — \(accountLabel) (\(channelLabel))\n# Entries: \(records.count)\n\n"
        var text = ""
        text.reserveCapacity(header.utf8.count + records.count * 96)
        text += header
        guard !records.isEmpty else { return text }

        exportDateFormatterLock.lock()
        defer { exportDateFormatterLock.unlock() }
        exportDateFormatter.timeZone = .current
        for record in records {
            let ts = exportDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(record.timestampMs) / 1000))
            let sender = record.senderName.isEmpty
                ? "Unknown" : record.senderName
            let dir = ChatLogChannelLabelPolicy.exportAuthor(
                outgoing: record.outgoing,
                senderName: sender
            ) { _ in authorYou }
            text += "[\(ts)] [\(record.channelLabel)] \(dir): \(record.message)\n"
        }
        return text
    }
}

/// The record toggle (Android `Prefs.chatLogsEnabled`, Prefs.kt:571):
/// viewer-wide `UserDefaults`, key `chat_logs_enabled`, default
/// true. The bridge reads it on every refresh; the history sheet
/// is the only writer today.
enum ChatLogPreferences {
    static let enabledKey = "chat_logs_enabled"

    static func isEnabled(defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: enabledKey) == nil { return true }
        return defaults.bool(forKey: enabledKey)
    }

    static func setEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledKey)
    }
}

#if canImport(CoreTransferable)
    /// Lazy `Transferable` wrapper for sharing a filtered chat transcript via
    /// `ShareLink`. Plain-text export formatting does not run during SwiftUI
    /// `body` evaluation — it runs on demand inside `ProxyRepresentation` only
    /// when the user invokes Share.
    struct ChatLogExportTransferable: Transferable, Sendable, Equatable {
        let records: [ChatLogRecord]
        let accountLabel: String
        let channelLabel: String
        var authorYou: String = "You"

        /// Format the transcript on demand using `ChatLogStore.formatPlainTextExport`.
        func exportPlainText() -> String {
            ChatLogStore.formatPlainTextExport(
                records: records,
                accountLabel: accountLabel,
                channelLabel: channelLabel,
                authorYou: authorYou
            )
        }

        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .plainText) { item in
                Data(item.exportPlainText().utf8)
            }
            ProxyRepresentation(exporting: { item in
                item.exportPlainText()
            })
        }
    }
#endif
