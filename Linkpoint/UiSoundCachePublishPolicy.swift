// Linkpoint for iOS — local UI-sound cache publish policy.
//
// Mirror cycle 736: Android LocalUiSounds (contract B of the
// c735 Android leg) made its WAV cache writes atomic — PCM
// synthesis stays outside the cache lock, while prune +
// temp-write + rename publish run inside one lock as a single
// unit, and a duplicate sound pool is released only when it is
// not the instance just chosen. iOS has no local UI-sound
// cache yet (InWorldSoundPcmCache is the in-memory decoded-PCM
// LRU for in-world sounds, a different store), so this is the
// decision contract in iOS parameters: pure value state for
// the single-window touch shell, no file or audio side effects
// here. Session 1499 adds the host store below
// (UiSoundCacheStore: sandbox cache directory, prune-once,
// atomic publish, strict WAV reuse); the synthesiser and
// AVAudioPlayer pool remain follow-ups. Nothing here
// invents protocol behaviour.
//
// Contract (Android LocalUiSounds, post-c735 contract B):
// - Synthesis is expensive and runs OUTSIDE the publish lock,
//   so a slow render never blocks another publish. Two
//   attempts for the same effect may therefore synthesise
//   concurrently; that wasted work is accepted deliberately
//   and the last atomic rename wins.
// - Prune and publish share ONE lock and one atomic section:
//   prune (once, on the first publish) then temp-write then
//   rename-over-destination, so a concurrent prune can never
//   delete a half-written or just-renamed entry. The temp
//   name is unique per attempt so concurrent writers never
//   collide on the temp path.
// - A duplicate pool instance is released only when it exists
//   and is not identical (===) to the chosen instance;
//   releasing the chosen pool would silence the sound about
//   to play.
// - iOS lifecycle: an attempt cancelled before it enters the
//   atomic section abandons without pruning or publishing
//   (backgrounding mid-synthesis leaves the cache untouched);
//   once inside the section it completes — the section is
//   short and must not be left half-published.

import Foundation

/// One ordered step of a cache publish attempt. The host
/// executes steps in order; only `pruneOnce`, `writeTemp` and
/// `renamePublish` run inside the publish lock.
enum UiSoundCachePublishStep: Equatable {
    case synthesizeOutsideLock
    case acquirePublishLock
    case pruneOnce
    case writeTemp(uniqueName: String)
    case renamePublish
    case releasePublishLock
}

/// Why a publish attempt did not publish.
enum UiSoundCachePublishAbandonment: Equatable {
    /// Cancelled (e.g. app backgrounded) before entering the
    /// atomic section; cache left untouched.
    case cancelledBeforeLock
}

/// Decision for one publish attempt.
enum UiSoundCachePublishDecision: Equatable {
    case publish(steps: [UiSoundCachePublishStep], generation: Int)
    case abandoned(UiSoundCachePublishAbandonment)
}

/// Pure publish-ordering state for the UI-sound cache. One
/// instance per cache directory; the host serialises calls
/// the same way it serialises the publish lock itself.
struct UiSoundCachePublishPolicy: Equatable {
    /// Whether the one-time prune has been planned into a
    /// publish. Prune rides the first publish's atomic
    /// section and never runs again for this cache.
    private(set) var prunePlanned = false
    /// Monotonic attempt counter; every publish carries its
    /// generation so the host can log last-rename-wins races
    /// instead of suppressing a genuine concurrent publish.
    private(set) var generation = 0

    /// Plan one publish attempt for `effectKey`.
    ///
    /// - Parameter cancelledBeforeLock: true when the attempt
    ///   was cancelled during synthesis, before acquiring the
    ///   publish lock. The attempt abandons and neither the
    ///   prune nor the generation is consumed, so the next
    ///   attempt still prunes.
    mutating func planPublish(
        effectKey: String,
        cancelledBeforeLock: Bool,
        tempUniqueName: String
    ) -> UiSoundCachePublishDecision {
        if cancelledBeforeLock {
            return .abandoned(.cancelledBeforeLock)
        }
        generation += 1
        var steps: [UiSoundCachePublishStep] = [
            .synthesizeOutsideLock,
            .acquirePublishLock,
        ]
        if !prunePlanned {
            steps.append(.pruneOnce)
            prunePlanned = true
        }
        steps.append(.writeTemp(uniqueName: tempUniqueName))
        steps.append(.renamePublish)
        steps.append(.releasePublishLock)
        return .publish(steps: steps, generation: generation)
    }

    /// Identity guard for duplicate-pool release: release the
    /// duplicate only when it exists and is not the very
    /// instance chosen for playback.
    static func shouldReleaseDuplicate<Pool: AnyObject>(
        chosen: Pool?,
        duplicate: Pool?
    ) -> Bool {
        guard let duplicate else { return false }
        return duplicate !== chosen
    }

    /// Whether `steps` keeps the atomicity contract: synthesis
    /// precedes the lock, and prune/temp-write/rename all sit
    /// strictly between lock acquire and release, in order.
    static func stepsHonourAtomicity(
        _ steps: [UiSoundCachePublishStep]
    ) -> Bool {
        guard let synth = steps.firstIndex(of: .synthesizeOutsideLock),
              let acquire = steps.firstIndex(of: .acquirePublishLock),
              let rename = steps.firstIndex(of: .renamePublish),
              let release = steps.firstIndex(of: .releasePublishLock),
              synth < acquire, acquire < rename, rename < release
        else { return false }
        for (index, step) in steps.enumerated() {
            switch step {
            case .pruneOnce, .writeTemp, .renamePublish:
                if index <= acquire || index >= release {
                    return false
                }
            case .synthesizeOutsideLock, .acquirePublishLock,
                 .releasePublishLock:
                break
            }
        }
        if let prune = steps.firstIndex(of: .pruneOnce),
           let write = steps.firstIndex(where: {
               if case .writeTemp = $0 { return true }
               return false
           }), prune > write {
            return false
        }
        return true
    }
}

/// Outcome of one host publish attempt through
/// `UiSoundCacheStore`.
enum UiSoundCachePublishOutcome: Equatable {
    /// WAV published atomically; `generation` is the policy
    /// attempt counter (last rename wins on a race).
    case published(url: URL, generation: Int)
    /// Cancelled before the publish lock; cache untouched
    /// and the one-time prune not consumed.
    case abandoned
    /// Effect key sanitises to nothing; nothing written.
    case invalidEffectKey
}

/// Host store executing `UiSoundCachePublishPolicy` against
/// the app-sandbox cache directory (session 1499, the c736
/// follow-up). Mirrors Android `LocalUiSounds` cache
/// semantics in iOS parameters:
/// - Cache files are `<effect>_v<cacheVersion>.wav` in a
///   purgeable `ui_sounds` cache directory; the directory is
///   created on first publish, never at init.
/// - Synthesis stays with the caller, outside the publish
///   lock: `publish` receives finished WAV bytes (see
///   `encodeMonoWav` for the shared 44.1 kHz mono format).
/// - Prune-once, unique-temp write and rename-over run
///   inside one lock as the policy's atomic section: prune
///   deletes stale `.tmp` files and `.wav` files that are
///   not current-version valid mono WAVs, and nothing else.
/// - A cached entry is only reused when it passes the same
///   strict mono-WAV header validation Android applies, so
///   a truncated or foreign file is re-synthesised instead
///   of played.
/// Playback (AVAudioPlayer pool) and the synthesiser remain
/// host follow-ups; this store owns bytes on disk only.
final class UiSoundCacheStore: @unchecked Sendable {
    static let cacheVersion = 1
    static let sampleRate = 44_100
    static let channels = 1
    static let bitsPerSample = 16
    static let wavHeaderBytes = 44

    let directory: URL
    private let lock = NSLock()
    private var policy = UiSoundCachePublishPolicy()

    init(directory: URL) {
        self.directory = directory
    }

    /// Default store under the purgeable caches directory,
    /// matching Android's `cacheDir/ui_sounds`.
    convenience init() {
        let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        self.init(directory: caches.appendingPathComponent(
            "ui_sounds", isDirectory: true
        ))
    }

    /// Lowercase `[a-z0-9_]` form of an effect key; every
    /// other character becomes `_`, runs collapse, and
    /// leading/trailing separators drop. Empty when nothing
    /// usable remains.
    static func sanitizedEffectKey(_ effectKey: String) -> String {
        var out = ""
        var lastWasSeparator = true
        for scalar in effectKey.lowercased().unicodeScalars {
            let isUsable = (scalar >= "a" && scalar <= "z")
                || (scalar >= "0" && scalar <= "9")
            if isUsable {
                out.unicodeScalars.append(scalar)
                lastWasSeparator = false
            } else if !lastWasSeparator {
                out.append("_")
                lastWasSeparator = true
            }
        }
        while out.hasSuffix("_") {
            out.removeLast()
        }
        return out
    }

    /// Cache file name for an effect, or nil when the key
    /// sanitises to nothing.
    static func fileName(effectKey: String) -> String? {
        let key = sanitizedEffectKey(effectKey)
        guard !key.isEmpty else { return nil }
        return "\(key)_v\(cacheVersion).wav"
    }

    /// The cached file for an effect when it exists and is
    /// a valid current-format mono WAV; nil means the host
    /// must synthesise and publish.
    func cachedURL(effectKey: String) -> URL? {
        guard let name = Self.fileName(effectKey: effectKey)
        else { return nil }
        let url = directory.appendingPathComponent(name)
        return Self.isValidMonoWavFile(at: url) ? url : nil
    }

    /// Publish finished WAV bytes for an effect. The bytes
    /// were synthesised by the caller outside the lock;
    /// prune/temp-write/rename run inside it per policy.
    func publish(
        effectKey: String,
        wavData: Data,
        cancelledBeforeLock: Bool = false
    ) throws -> UiSoundCachePublishOutcome {
        guard let name = Self.fileName(effectKey: effectKey)
        else { return .invalidEffectKey }
        let tempName = "\(name).\(UUID().uuidString).tmp"
        lock.lock()
        defer { lock.unlock() }
        let decision = policy.planPublish(
            effectKey: effectKey,
            cancelledBeforeLock: cancelledBeforeLock,
            tempUniqueName: tempName
        )
        guard case let .publish(steps, generation) = decision else {
            return .abandoned
        }
        guard UiSoundCachePublishPolicy.stepsHonourAtomicity(steps)
        else { return .abandoned }
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: directory, withIntermediateDirectories: true
        )
        if steps.contains(.pruneOnce) {
            pruneLocked()
        }
        let target = directory.appendingPathComponent(name)
        let temp = directory.appendingPathComponent(tempName)
        do {
            try wavData.write(to: temp)
            if fileManager.fileExists(atPath: target.path) {
                try fileManager.removeItem(at: target)
            }
            try fileManager.moveItem(at: temp, to: target)
        } catch {
            try? fileManager.removeItem(at: temp)
            throw error
        }
        return .published(url: target, generation: generation)
    }

    /// Total bytes of regular files in the cache directory
    /// (0 when it does not exist yet).
    func totalBytes() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(
            atPath: directory.path
        ) else { return 0 }
        var total: Int64 = 0
        for name in names {
            let path = directory.appendingPathComponent(name).path
            if let attrs = try? fileManager.attributesOfItem(
                atPath: path
            ), let size = attrs[.size] as? NSNumber,
               (attrs[.type] as? FileAttributeType) == .typeRegular {
                total += size.int64Value
            }
        }
        return total
    }

    /// Remove every cached entry (the directory itself
    /// stays). The one-time prune is not re-armed: a later
    /// publish writes into the emptied directory directly.
    func clear() throws {
        lock.lock()
        defer { lock.unlock() }
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(
            atPath: directory.path
        ) else { return }
        for name in names {
            try fileManager.removeItem(
                at: directory.appendingPathComponent(name)
            )
        }
    }

    /// Android `pruneCacheOnce`, inside the publish lock:
    /// stale temps and non-current/invalid WAVs go; valid
    /// current-version WAVs and foreign files stay.
    private func pruneLocked() {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(
            atPath: directory.path
        ) else { return }
        let versionSuffix = "_v\(Self.cacheVersion).wav"
        for name in names {
            let url = directory.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(
                atPath: url.path, isDirectory: &isDirectory
            ), !isDirectory.boolValue else { continue }
            let isStaleTemp = name.hasSuffix(".tmp")
            let isStaleOrInvalidWav = name.hasSuffix(".wav")
                && (!name.hasSuffix(versionSuffix)
                    || !Self.isValidMonoWavFile(at: url))
            if isStaleTemp || isStaleOrInvalidWav {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    /// Strict mono-WAV validation, mirroring Android
    /// `isValidMonoWavFile`: exact 44-byte PCM header for
    /// 44.1 kHz / 1 channel / 16-bit and a data chunk that
    /// exactly fills the rest of the file.
    static func isValidMonoWavFile(at url: URL) -> Bool {
        let fileManager = FileManager.default
        guard let attrs = try? fileManager.attributesOfItem(
            atPath: url.path
        ), let size = (attrs[.size] as? NSNumber)?.int64Value,
              size > Int64(wavHeaderBytes),
              let handle = try? FileHandle(forReadingFrom: url)
        else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(
            upToCount: wavHeaderBytes
        ), header.count == wavHeaderBytes else { return false }
        return isValidMonoWavHeader(header, fileLength: size)
    }

    static func isValidMonoWavHeader(
        _ header: Data, fileLength: Int64
    ) -> Bool {
        guard header.count >= wavHeaderBytes,
              fileLength > Int64(wavHeaderBytes) else { return false }
        let bytes = [UInt8](header.prefix(wavHeaderBytes))
        func tag(_ offset: Int) -> String {
            String(bytes: bytes[offset..<(offset + 4)], encoding: .ascii) ?? ""
        }
        func int32LE(_ offset: Int) -> Int64 {
            Int64(bytes[offset])
                | Int64(bytes[offset + 1]) << 8
                | Int64(bytes[offset + 2]) << 16
                | Int64(bytes[offset + 3]) << 24
        }
        func int16LE(_ offset: Int) -> Int64 {
            Int64(bytes[offset]) | Int64(bytes[offset + 1]) << 8
        }
        let blockAlign = Int64(channels * (bitsPerSample / 8))
        let byteRate = Int64(sampleRate) * blockAlign
        let dataSize = int32LE(40)
        return tag(0) == "RIFF" && tag(8) == "WAVE"
            && tag(12) == "fmt " && tag(36) == "data"
            && int32LE(16) == 16
            && int16LE(20) == 1
            && int16LE(22) == Int64(channels)
            && int32LE(24) == Int64(sampleRate)
            && int32LE(28) == byteRate
            && int16LE(32) == blockAlign
            && int16LE(34) == Int64(bitsPerSample)
            && dataSize > 0
            && int32LE(4) == 36 + dataSize
            && fileLength == Int64(wavHeaderBytes) + dataSize
    }

    /// Encode 44.1 kHz mono 16-bit PCM as WAV bytes, the
    /// shared synthesis output format (Android
    /// `encodeMonoWav`).
    static func encodeMonoWav(pcm: [Int16]) -> Data {
        let dataSize = pcm.count * 2
        var out = Data(capacity: wavHeaderBytes + dataSize)
        func tag(_ text: String) { out.append(contentsOf: Array(text.utf8)) }
        func int32LE(_ value: Int) {
            var le = UInt32(bitPattern: Int32(value)).littleEndian
            withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        func int16LE(_ value: Int) {
            var le = UInt16(bitPattern: Int16(value)).littleEndian
            withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        let blockAlign = channels * (bitsPerSample / 8)
        tag("RIFF")
        int32LE(36 + dataSize)
        tag("WAVE")
        tag("fmt ")
        int32LE(16)
        int16LE(1)
        int16LE(channels)
        int32LE(sampleRate)
        int32LE(sampleRate * blockAlign)
        int16LE(blockAlign)
        int16LE(bitsPerSample)
        tag("data")
        int32LE(dataSize)
        for sample in pcm {
            var le = sample.littleEndian
            withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        return out
    }
}
