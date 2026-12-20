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
// atomic publish, strict WAV reuse); session 1500 adds
// the effect synthesiser + cooldown gate below, leaving
// only the AVAudioPlayer pool + call sites. Nothing here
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
/// Playback (AVAudioPlayer pool) remains a host follow-up;
/// this store owns bytes on disk only.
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
            String(bytes: bytes[offset ..< (offset + 4)], encoding: .ascii) ?? ""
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

// MARK: - Event effects + synthesiser (session 1500)

/// Android `UiSoundCategory`, carried so a future
/// per-category settings surface gates the same groups.
enum UiSoundCategory: Equatable {
    case chat
    case imAndGroups
    case inventoryAndCommerce
    case worldEvents
    case cameraAndUi
}

/// Android `UiSoundEffect`: the eleven event cues. The
/// cache key is the Android enum name lowercased, so the
/// published file is e.g. `im_received_v1.wav` on both
/// platforms; durations/cooldowns are Android
/// `durationMsFor`/`cooldownMsFor` verbatim.
enum UiSoundEffect: CaseIterable, Equatable {
    case imReceived
    case chatMessage
    case groupNotice
    case offerReceived
    case payment
    case inventoryUnpacked
    case teleport
    case snapshotShutter
    case friendOnline
    case alert
    case keywordAlert

    var category: UiSoundCategory {
        switch self {
        case .chatMessage:
            return .chat
        case .imReceived, .groupNotice:
            return .imAndGroups
        case .offerReceived, .payment, .inventoryUnpacked:
            return .inventoryAndCommerce
        case .teleport, .friendOnline, .alert, .keywordAlert:
            return .worldEvents
        case .snapshotShutter:
            return .cameraAndUi
        }
    }

    var cacheKey: String {
        switch self {
        case .imReceived: return "im_received"
        case .chatMessage: return "chat_message"
        case .groupNotice: return "group_notice"
        case .offerReceived: return "offer_received"
        case .payment: return "payment"
        case .inventoryUnpacked: return "inventory_unpacked"
        case .teleport: return "teleport"
        case .snapshotShutter: return "snapshot_shutter"
        case .friendOnline: return "friend_online"
        case .alert: return "alert"
        case .keywordAlert: return "keyword_alert"
        }
    }

    var durationMs: Int {
        switch self {
        case .imReceived: return 290
        case .chatMessage: return 45
        case .groupNotice: return 260
        case .offerReceived: return 280
        case .payment: return 205
        case .inventoryUnpacked: return 340
        case .teleport: return 420
        case .snapshotShutter: return 75
        case .friendOnline: return 230
        case .alert: return 160
        case .keywordAlert: return 240
        }
    }

    var cooldownMs: Int64 {
        switch self {
        case .chatMessage, .snapshotShutter:
            return 150
        case .imReceived, .groupNotice, .offerReceived,
             .payment, .keywordAlert:
            return 200
        case .inventoryUnpacked, .friendOnline, .alert:
            return 250
        case .teleport:
            return 300
        }
    }
}

/// Chat kinds the event-cue host distinguishes
/// (session 1503). Group IMs arrive as IM-kind entries
/// whose session is a group, so they share `.im`.
enum UiSoundChatEvent: Equatable {
    case local
    case objectIm
    case im
    case system
}

/// Which event cue a first-seen chat entry or a newly
/// surfaced pending offer plays (session 1503). Pure
/// decision only; `UiInteractionCuePlayer.playEffect`
/// owns the settings gate, cooldown and playback.
/// Outgoing, history-replay and RLVa-suppressed entries
/// are silent: the cue means "something new arrived
/// for you", so your own words, a login backlog and a
/// blocked sender must never sound it. System lines
/// stay silent too -- they have no Android cue.
enum UiSoundEventCuePolicy {
    static func effect(
        forChat event: UiSoundChatEvent,
        outgoing: Bool,
        history: Bool,
        suppressed: Bool
    ) -> UiSoundEffect? {
        guard !outgoing, !history, !suppressed else {
            return nil
        }
        switch event {
        case .local, .objectIm:
            return .chatMessage
        case .im:
            return .imReceived
        case .system:
            return nil
        }
    }

    /// A pending offer that newly surfaces to the user.
    /// Script dialogs and busy-auto-declined lures never
    /// reach the surfaced set, so they never cue here;
    /// the first offers emission of a session seeds the
    /// seen set silently (login backlog is not news).
    static func effectForNewOffer(
        isFirstEmission: Bool,
        alreadySeen: Bool
    ) -> UiSoundEffect? {
        guard !isFirstEmission, !alreadySeen else {
            return nil
        }
        return .offerReceived
    }

    /// A friend coming online (session 1504). Only a
    /// known offline -> known online transition cues:
    /// first sight (login roster, a newly added friend)
    /// and unknown presence on either side stay silent,
    /// so the cue means "they just arrived", never
    /// "they were already here".
    static func effectForFriendOnline(
        previousOnline: Bool?,
        currentOnline: Bool?
    ) -> UiSoundEffect? {
        guard previousOnline == false,
              currentOnline == true else {
            return nil
        }
        return .friendOnline
    }

    /// Teleport arrival (session 1504). Only entering
    /// the completed phase from a known non-completed
    /// phase cues; a first emission that is already
    /// completed (stale state at login) and repeated
    /// completed emissions stay silent. Failed and
    /// cancelled arrivals never cue here.
    static func effectForTeleportCompletion(
        previousWasCompleted: Bool?,
        isCompleted: Bool
    ) -> UiSoundEffect? {
        guard previousWasCompleted == false,
              isCompleted else {
            return nil
        }
        return .teleport
    }

    /// A newly recorded money transaction (session
    /// 1505). Only a successful, non-zero transaction
    /// that appears after the silent first-emission
    /// seed cues, and only once: the login ledger
    /// backlog is not news, a failed transfer never
    /// sounds the payment cue (failure wording is the
    /// alert seam, not this one), and a zero-amount
    /// ledger row moved no money. Direction does not
    /// gate the cue -- the effect is `payment`, not
    /// payment-received, so a confirmed outgoing
    /// payment and an incoming one both sound it.
    static func effectForNewPayment(
        isFirstEmission: Bool,
        alreadySeen: Bool,
        success: Bool,
        amount: Int
    ) -> UiSoundEffect? {
        guard !isFirstEmission, !alreadySeen,
              success, amount != 0 else {
            return nil
        }
        return .payment
    }

    /// Freshness window for the group-notice cue
    /// (session 1506): a notice timestamped at most
    /// this many seconds ago can still be news.
    static let groupNoticeFreshnessWindowSec: Int64 = 900

    /// Clock-skew allowance for the group-notice
    /// cue: a notice timestamped slightly in the
    /// future (sender/grid clock ahead of ours)
    /// still cues.
    static let groupNoticeClockSkewSec: Int64 = 300

    /// A group notice that just arrived (session
    /// 1506). The notices map also gains old notices
    /// fetched on request (opening a group's notice
    /// list), so a newly appearing id alone is not
    /// news: only a notice timestamped within the
    /// freshness window cues. The window covers
    /// delivery/queueing delay and small clock skew
    /// in either direction, and is far narrower
    /// than any fetched backlog. A missing or zero
    /// timestamp never cues -- freshness cannot be
    /// shown. The first emission seeds silently,
    /// as with offers and payments.
    static func effectForNewGroupNotice(
        isFirstEmission: Bool,
        alreadySeen: Bool,
        noticeTimestampSec: Int64,
        nowSec: Int64
    ) -> UiSoundEffect? {
        guard !isFirstEmission, !alreadySeen,
              noticeTimestampSec > 0 else {
            return nil
        }
        let ageSec = nowSec - noticeTimestampSec
        guard ageSec >= -groupNoticeClockSkewSec,
              ageSec <= groupNoticeFreshnessWindowSec else {
            return nil
        }
        return .groupNotice
    }

    /// A snapshot frame just captured (session
    /// 1507). The shutter cues only when a frame
    /// actually came back: a failed capture (no
    /// window, zero-size viewport) opens the
    /// preview sheet empty and must not sound
    /// like a photo was taken. Save/upload/retake
    /// outcomes do not re-cue here -- retake is a
    /// fresh capture and cues through this same
    /// decision at its own capture site.
    static func effectForSnapshotCapture(
        capturedFrame: Bool
    ) -> UiSoundEffect? {
        guard capturedFrame else {
            return nil
        }
        return .snapshotShutter
    }

    /// Quick Unpacker progress transition (session
    /// 1508). The unpacked cue sounds only on
    /// entering the done state from a non-done
    /// state: working steps, the unconfirmed-copy
    /// safety outcome and errors stay silent, and
    /// a done banner re-rendering (or a second
    /// mounted inventory surface observing the
    /// same done state) does not re-cue -- the
    /// player's cooldown also folds simultaneous
    /// observers into one sound.
    static func effectForUnpackCompletion(
        previousWasDone: Bool,
        isDone: Bool
    ) -> UiSoundEffect? {
        guard isDone, !previousWasDone else {
            return nil
        }
        return .inventoryUnpacked
    }

    /// Simulator-alert feedback (session 1509).
    /// The alert cue replaces the native system
    /// sound `SessionBridge.playAlertFeedback`
    /// used to play for alert toasts, modal alerts
    /// and automatic LoadURL popups (the haptic
    /// half stays). Master mute still silences it:
    /// the player's UI gate deliberately ignores
    /// master mute (the mute toggle itself stays
    /// audible, Android `effectiveUiOn`), so the
    /// mute check lives in this decision, exactly
    /// where the system-sound path had it. The UI
    /// sounds toggle, gain and cooldown then apply
    /// in the player, as for every other cue.
    static func effectForAlertFeedback(
        mainMuted: Bool
    ) -> UiSoundEffect? {
        guard !mainMuted else {
            return nil
        }
        return .alert
    }

    /// Keyword-alert match (session 1510): a
    /// matched incoming message cues
    /// `.keywordAlert`, the last unwired effect.
    /// The match decision itself (enabled, scope,
    /// whole-word) lives in `KeywordAlertMatcher`
    /// below; this only maps its verdict, so a
    /// non-match stays silent and the player gate
    /// (UI toggle/gain/cooldown) applies as usual.
    static func effectForKeywordMatch(
        matched: Bool
    ) -> UiSoundEffect? {
        matched ? .keywordAlert : nil
    }

    /// Which keyword-alert scope a chat entry belongs
    /// to (session 1512, chat-router wiring): nearby
    /// chat is `.localChat`; an IM entry is
    /// `.groupChat` when its session is a group
    /// session, `.privateIm` otherwise. Object IMs
    /// and system lines are not watched -- scripted
    /// objects must not be able to trigger a user's
    /// keyword alert, and system text is not a
    /// sender's message.
    static func keywordAlertScope(
        forChat event: UiSoundChatEvent,
        isGroupSession: Bool
    ) -> KeywordAlertScope? {
        switch event {
        case .local:
            return .localChat
        case .im:
            return isGroupSession ? .groupChat : .privateIm
        case .objectIm, .system:
            return nil
        }
    }

    /// Keyword cue for one first-seen chat entry
    /// (session 1512): only a matched, incoming,
    /// non-history, unsuppressed entry cues -- the
    /// same exclusions as the plain chat cue, so a
    /// blocked sender or owner-say command cannot
    /// sound the alert either. When this returns an
    /// effect it replaces the plain chat/IM cue for
    /// that entry (one cue per message, the keyword
    /// sound is the more specific signal); the
    /// matcher itself owns enabled/scope/whole-word.
    static func effectForKeywordChatEntry(
        matched: Bool,
        outgoing: Bool,
        history: Bool,
        suppressed: Bool
    ) -> UiSoundEffect? {
        guard matched, !outgoing, !history, !suppressed else {
            return nil
        }
        return .keywordAlert
    }
}

// MARK: - Keyword alerts (session 1510)

/// Chat channel scopes that can independently
/// participate in custom keyword matching
/// (Android `KeywordAlertScope`).
enum KeywordAlertScope: Equatable {
    case localChat
    case privateIm
    case groupChat
}

/// Themed highlight accent style for matched
/// chat messages and inline keyword spans
/// (Android `KeywordHighlightStyle`). Resolved
/// to palette tokens in the UI layer so every
/// palette family stays legible; the raw value
/// is the persisted key.
enum KeywordHighlightStyle: String, CaseIterable, Equatable {
    case amber
    case primary
    case tertiary
    case error

    static func fromKey(
        _ raw: String?
    ) -> KeywordHighlightStyle {
        let key = raw?.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).lowercased()
        return allCases.first {
            $0.rawValue == key
        } ?? .amber
    }
}

/// Immutable user configuration for custom chat
/// keyword alerts (Android `KeywordAlertConfig`,
/// same defaults).
struct KeywordAlertConfig: Equatable {
    var enabled = false
    var rawKeywords = ""
    var includeAvatarName = true
    var wholeWordsOnly = true
    var watchLocalChat = true
    var watchPrivateIm = true
    var watchGroupChat = true
    var highlightStyle = KeywordHighlightStyle.amber

    func isScopeEnabled(
        _ scope: KeywordAlertScope
    ) -> Bool {
        switch scope {
        case .localChat: return watchLocalChat
        case .privateIm: return watchPrivateIm
        case .groupChat: return watchGroupChat
        }
    }
}

/// Half-open `[start, end)` span of a matched
/// keyword. Offsets are UTF-16, matching both
/// Android's char spans and
/// `NSRegularExpression` ranges, so a span can
/// drive highlighting without re-scanning.
struct KeywordMatchSpan: Equatable {
    let start: Int
    let end: Int
    let matchedText: String
}

/// One run of preview text (session 1513): plain
/// or keyword-matched, in display order.
struct KeywordPreviewSegment: Equatable {
    let text: String
    let isMatch: Bool
}

/// Splits text into plain/matched segments for the
/// settings live preview (session 1513), and the
/// same segmentation the chat highlight rendering
/// will consume. Spans are UTF-16 offsets; they
/// are sorted, clamped to the text, and overlaps
/// are trimmed to the first span, so a stale or
/// hand-built span list can never slice out of
/// bounds or double-render a character.
/// Which spans a chat row highlights (session
/// 1514), mirroring Android `LinkifiedMessageText`
/// + `ChatScreen`: incoming lines only -- your own
/// words never alert you -- and only when a matcher
/// and scope are supplied. Enabled and per-scope
/// watch gating lives in `findMatches` itself, so
/// a disabled or unwatched scope yields no spans,
/// no badge and no tint.
enum KeywordChatHighlightPolicy {
    static func spans(
        matcher: KeywordAlertMatcher?,
        scope: KeywordAlertScope?,
        text: String,
        outgoing: Bool
    ) -> [KeywordMatchSpan] {
        guard !outgoing, let matcher, let scope else {
            return []
        }
        return matcher.findMatches(text, scope: scope)
    }

    /// Local (nearby) chat rows (session 1515): only
    /// genuine local lines are watched -- object IM
    /// and system lines in the same transcript never
    /// alert, matching the chat-router cue scope
    /// mapping (session 1512).
    static func localChatSpans(
        matcher: KeywordAlertMatcher?,
        text: String,
        outgoing: Bool,
        isLocalKind: Bool
    ) -> [KeywordMatchSpan] {
        guard isLocalKind else { return [] }
        return spans(
            matcher: matcher,
            scope: .localChat,
            text: text,
            outgoing: outgoing
        )
    }
}

enum KeywordAlertPreviewPolicy {
    static func segments(
        text: String,
        spans: [KeywordMatchSpan]
    ) -> [KeywordPreviewSegment] {
        let nsText = text as NSString
        let length = nsText.length
        guard length > 0 else { return [] }
        var result: [KeywordPreviewSegment] = []
        var cursor = 0
        let ordered = spans.sorted {
            ($0.start, $0.end) < ($1.start, $1.end)
        }
        for span in ordered {
            let start = max(cursor, min(span.start, length))
            let end = max(start, min(span.end, length))
            guard end > start else { continue }
            if start > cursor {
                result.append(KeywordPreviewSegment(
                    text: nsText.substring(
                        with: NSRange(
                            location: cursor,
                            length: start - cursor
                        )
                    ),
                    isMatch: false
                ))
            }
            result.append(KeywordPreviewSegment(
                text: nsText.substring(
                    with: NSRange(
                        location: start,
                        length: end - start
                    )
                ),
                isMatch: true
            ))
            cursor = end
        }
        if cursor < length {
            result.append(KeywordPreviewSegment(
                text: nsText.substring(
                    with: NSRange(
                        location: cursor,
                        length: length - cursor
                    )
                ),
                isMatch: false
            ))
        }
        return result
    }
}

/// Precompiled keyword matcher (Android
/// `KeywordAlertMatcher`, session 1510 first
/// slice of the keyword-alert port): one
/// alternation pattern of escaped literal terms
/// (no user regex injection), longest-first so
/// multi-word phrases win over shorter
/// prefixes, case-insensitive, whole-word
/// boundaries only where the term edge is a
/// word character. Settings persistence, badge/
/// highlight rendering and the chat-router cue
/// call site are the following slices; the cue
/// decision is `effectForKeywordMatch` above.
struct KeywordAlertMatcher: Equatable {
    let config: KeywordAlertConfig
    let effectiveKeywords: [String]
    private let pattern: NSRegularExpression?

    private init(
        config: KeywordAlertConfig,
        effectiveKeywords: [String],
        pattern: NSRegularExpression?
    ) {
        self.config = config
        self.effectiveKeywords = effectiveKeywords
        self.pattern = pattern
    }

    /// Android equality: config + effective
    /// keywords; the compiled pattern is derived.
    static func == (
        lhs: KeywordAlertMatcher,
        rhs: KeywordAlertMatcher
    ) -> Bool {
        lhs.config == rhs.config
            && lhs.effectiveKeywords
                == rhs.effectiveKeywords
    }

    /// True if alerts are enabled, `scope` is
    /// watched, and `text` matches.
    func matches(
        _ text: String,
        scope: KeywordAlertScope
    ) -> Bool {
        guard config.enabled,
            config.isScopeEnabled(scope)
        else { return false }
        return matchesCompiled(text)
    }

    /// Non-overlapping matched spans when
    /// enabled and `scope` is watched.
    func findMatches(
        _ text: String,
        scope: KeywordAlertScope
    ) -> [KeywordMatchSpan] {
        guard config.enabled,
            config.isScopeEnabled(scope)
        else { return [] }
        return findMatchesCompiled(text)
    }

    /// Spans regardless of enabled/scope, for
    /// the Settings live-preview bubble.
    func findMatchesForPreview(
        _ text: String
    ) -> [KeywordMatchSpan] {
        findMatchesCompiled(text)
    }

    private func matchesCompiled(
        _ text: String
    ) -> Bool {
        guard let pattern, !text.isEmpty else {
            return false
        }
        let range = NSRange(
            location: 0,
            length: (text as NSString).length
        )
        return pattern.firstMatch(
            in: text, range: range
        ) != nil
    }

    private func findMatchesCompiled(
        _ text: String
    ) -> [KeywordMatchSpan] {
        guard let pattern, !text.isEmpty else {
            return []
        }
        let nsText = text as NSString
        let range = NSRange(
            location: 0, length: nsText.length
        )
        return pattern.matches(
            in: text, range: range
        ).map { match in
            KeywordMatchSpan(
                start: match.range.location,
                end: match.range.location
                    + match.range.length,
                matchedText: nsText.substring(
                    with: match.range
                )
            )
        }
    }

    /// Parses comma- or newline-separated
    /// keywords, trimming whitespace, ignoring
    /// blanks, deduplicating case-insensitively
    /// while preserving order.
    static func parseKeywords(
        _ raw: String
    ) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let delimiters = CharacterSet(
            charactersIn: ",\r\n"
        )
        for token in raw.components(
            separatedBy: delimiters
        ) {
            let trimmed = token.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if trimmed.isEmpty { continue }
            if seen.insert(
                trimmed.lowercased()
            ).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    /// Compiles a matcher for `config` and the
    /// optional signed-in `avatarName` (legacy
    /// " Resident" suffix also matches its base).
    static func compile(
        config: KeywordAlertConfig,
        avatarName: String? = nil
    ) -> KeywordAlertMatcher {
        var seen = Set<String>()
        var terms: [String] = []
        func addTerm(_ raw: String?) {
            let trimmed = raw?.trimmingCharacters(
                in: .whitespacesAndNewlines
            ) ?? ""
            if trimmed.isEmpty { return }
            if seen.insert(
                trimmed.lowercased()
            ).inserted {
                terms.append(trimmed)
            }
        }
        for keyword in parseKeywords(
            config.rawKeywords
        ) {
            addTerm(keyword)
        }
        if config.includeAvatarName {
            let cleanAvatar = avatarName?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            if let cleanAvatar,
                !cleanAvatar.isEmpty,
                cleanAvatar != "\u{2014}"
            {
                addTerm(cleanAvatar)
                let suffix = " resident"
                if cleanAvatar.lowercased()
                    .hasSuffix(suffix)
                {
                    addTerm(String(
                        cleanAvatar.dropLast(
                            suffix.count
                        )
                    ))
                }
            }
        }
        guard !terms.isEmpty else {
            return KeywordAlertMatcher(
                config: config,
                effectiveKeywords: [],
                pattern: nil
            )
        }
        let ordered = terms.sorted {
            $0.count > $1.count
        }
        let alternation = ordered.map { term in
            let quoted = NSRegularExpression
                .escapedPattern(for: term)
            guard config.wholeWordsOnly else {
                return quoted
            }
            let start = isWordChar(term.first)
                ? "(?<![\\p{L}\\p{N}_])" : ""
            let end = isWordChar(term.last)
                ? "(?![\\p{L}\\p{N}_])" : ""
            return start + quoted + end
        }.joined(separator: "|")
        // Terms are escaped literals, so compile
        // failure should be impossible; a nil
        // pattern simply never matches.
        let pattern = try? NSRegularExpression(
            pattern: alternation,
            options: [.caseInsensitive]
        )
        return KeywordAlertMatcher(
            config: config,
            effectiveKeywords: terms,
            pattern: pattern
        )
    }

    private static func isWordChar(
        _ character: Character?
    ) -> Bool {
        guard let character else { return false }
        return character.isLetter
            || character.isNumber
            || character == "_"
    }
}

/// `UserDefaults` persistence for
/// `KeywordAlertConfig` (session 1511; Android
/// `Prefs.loadKeywordAlertConfig` + its
/// `keyword_alerts_*` keys, same defaults:
/// disabled, empty list, avatar name on,
/// whole words on, all scopes watched, amber).
/// Keys follow the iOS `linkpoint.sound.*`
/// namespace precedent. A missing or mistyped
/// value falls back to the config default for
/// that field only, and an unknown highlight
/// style resolves through `fromKey` to amber,
/// so a corrupt store can never silently turn
/// alerts on. Settings UI and the chat-router
/// cue call site are the following slices;
/// `VoiceStore` owns the loaded config.
enum KeywordAlertSettingsStore {
    private enum Keys {
        static let enabled =
            "linkpoint.keywordAlerts.enabled"
        static let rawKeywords =
            "linkpoint.keywordAlerts.list"
        static let includeAvatarName =
            "linkpoint.keywordAlerts.includeAvatarName"
        static let wholeWordsOnly =
            "linkpoint.keywordAlerts.wholeWords"
        static let watchLocalChat =
            "linkpoint.keywordAlerts.watchLocal"
        static let watchPrivateIm =
            "linkpoint.keywordAlerts.watchPrivateIm"
        static let watchGroupChat =
            "linkpoint.keywordAlerts.watchGroup"
        static let highlightStyle =
            "linkpoint.keywordAlerts.highlightStyle"
    }

    static func load(
        defaults: UserDefaults = .standard
    ) -> KeywordAlertConfig {
        let fallback = KeywordAlertConfig()
        return KeywordAlertConfig(
            enabled: defaults.object(
                forKey: Keys.enabled
            ) as? Bool ?? fallback.enabled,
            rawKeywords: defaults.object(
                forKey: Keys.rawKeywords
            ) as? String ?? fallback.rawKeywords,
            includeAvatarName: defaults.object(
                forKey: Keys.includeAvatarName
            ) as? Bool ?? fallback.includeAvatarName,
            wholeWordsOnly: defaults.object(
                forKey: Keys.wholeWordsOnly
            ) as? Bool ?? fallback.wholeWordsOnly,
            watchLocalChat: defaults.object(
                forKey: Keys.watchLocalChat
            ) as? Bool ?? fallback.watchLocalChat,
            watchPrivateIm: defaults.object(
                forKey: Keys.watchPrivateIm
            ) as? Bool ?? fallback.watchPrivateIm,
            watchGroupChat: defaults.object(
                forKey: Keys.watchGroupChat
            ) as? Bool ?? fallback.watchGroupChat,
            highlightStyle: KeywordHighlightStyle
                .fromKey(defaults.object(
                    forKey: Keys.highlightStyle
                ) as? String)
        )
    }

    static func save(
        _ config: KeywordAlertConfig,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(config.enabled,
                     forKey: Keys.enabled)
        defaults.set(config.rawKeywords,
                     forKey: Keys.rawKeywords)
        defaults.set(config.includeAvatarName,
                     forKey: Keys.includeAvatarName)
        defaults.set(config.wholeWordsOnly,
                     forKey: Keys.wholeWordsOnly)
        defaults.set(config.watchLocalChat,
                     forKey: Keys.watchLocalChat)
        defaults.set(config.watchPrivateIm,
                     forKey: Keys.watchPrivateIm)
        defaults.set(config.watchGroupChat,
                     forKey: Keys.watchGroupChat)
        defaults.set(config.highlightStyle.rawValue,
                     forKey: Keys.highlightStyle)
    }
}

/// Pure procedural synthesiser for the event effects:
/// Android `LocalUiSounds.synthesize` at unit base gain,
/// primitive for primitive (single tone / two-tone chime /
/// staggered chord sweep / seeded shutter noise), so a
/// cue sounds the same on both platforms. Output is
/// 44.1 kHz mono 16-bit PCM, ready for
/// `UiSoundCacheStore.encodeMonoWav`; playback gain is
/// applied by the player, never baked in here.
enum UiSoundSynthesizer {
    /// Android `UNIT_BASE_GAIN`.
    static let unitBaseGain: Float = 0.45

    static func synthesize(_ effect: UiSoundEffect) -> [Int16] {
        let gain = unitBaseGain
        switch effect {
        case .imReceived:
            return twoToneChime(587.33, 880.0, 0.11, 0.18, gain)
        case .chatMessage:
            return singleTone(740.0, 0.045, gain * 0.55, decay: 48.0)
        case .groupNotice:
            return twoToneChime(
                659.25, 987.77, 0.10, 0.16, gain * 0.85
            )
        case .offerReceived:
            return chordSweep(
                [523.25, 659.25, 783.99], 0.28, gain * 0.85
            )
        case .payment:
            return twoToneChime(
                1046.50, 1567.98, 0.065, 0.14, gain * 0.8
            )
        case .inventoryUnpacked:
            return chordSweep(
                [440.0, 554.37, 659.25, 880.0], 0.34, gain * 0.8
            )
        case .teleport:
            return chordSweep(
                [392.0, 493.88, 587.33, 783.99], 0.42, gain * 0.75
            )
        case .snapshotShutter:
            return shutterClick(gain)
        case .friendOnline:
            return twoToneChime(
                523.25, 659.25, 0.09, 0.14, gain * 0.8
            )
        case .alert:
            return singleTone(260.0, 0.16, gain * 0.85, decay: 12.0)
        case .keywordAlert:
            return twoToneChime(
                880.0, 1318.51, 0.09, 0.15, gain * 0.9
            )
        }
    }

    /// Finished WAV bytes for one effect.
    static func wavData(_ effect: UiSoundEffect) -> Data {
        UiSoundCacheStore.encodeMonoWav(pcm: synthesize(effect))
    }

    private static func sample(_ value: Double) -> Int16 {
        Int16(min(32767.0, max(-32767.0, value)))
    }

    private static func singleTone(
        _ freqHz: Double, _ durSec: Double,
        _ gain: Float, decay: Double = 22.0
    ) -> [Int16] {
        let rate = Double(UiSoundCacheStore.sampleRate)
        let frames = max(1, Int(rate * durSec))
        return (0 ..< frames).map { i in
            let t = Double(i) / rate
            let env = exp(-decay * t) * min(1.0, t / 0.004)
            return sample(
                sin(2.0 * Double.pi * freqHz * t)
                    * env * Double(gain) * 32767.0
            )
        }
    }

    private static func twoToneChime(
        _ f1: Double, _ f2: Double,
        _ d1: Double, _ d2: Double, _ gain: Float
    ) -> [Int16] {
        let rate = Double(UiSoundCacheStore.sampleRate)
        let n1 = Int(rate * d1)
        let n2 = Int(rate * d2)
        var out: [Int16] = []
        out.reserveCapacity(n1 + n2)
        for i in 0 ..< n1 {
            let t = Double(i) / rate
            let env = exp(-14.0 * t) * min(1.0, t / 0.005)
            out.append(sample(
                sin(2.0 * Double.pi * f1 * t)
                    * env * Double(gain) * 32767.0
            ))
        }
        for i in 0 ..< n2 {
            let t = Double(i) / rate
            let env = exp(-12.0 * t) * min(1.0, t / 0.005)
            out.append(sample(
                sin(2.0 * Double.pi * f2 * t)
                    * env * Double(gain) * 32767.0
            ))
        }
        return out
    }

    private static func chordSweep(
        _ freqs: [Double], _ durSec: Double, _ gain: Float
    ) -> [Int16] {
        let rate = Double(UiSoundCacheStore.sampleRate)
        let frames = Int(rate * durSec)
        return (0 ..< frames).map { i in
            let t = Double(i) / rate
            let env = exp(-4.8 * t) * min(1.0, t / 0.015)
            var sum = 0.0
            for (k, freq) in freqs.enumerated() {
                let onset = Double(k) * 0.035
                if t >= onset {
                    let lt = t - onset
                    sum += sin(2.0 * Double.pi * freq * lt)
                        * exp(-4.0 * lt)
                }
            }
            return sample(
                (sum / Double(freqs.count))
                    * env * Double(gain) * 32767.0
            )
        }
    }

    private static func shutterClick(_ gain: Float) -> [Int16] {
        let rate = Double(UiSoundCacheStore.sampleRate)
        let frames = Int(rate * 0.075)
        var rng: Int32 = 0x5A17_C311
        return (0 ..< frames).map { i in
            let t = Double(i) / rate
            rng = rng &* 1664525 &+ 1013904223
            let noise = Double(
                (UInt32(bitPattern: rng) >> 16) & 0xFFFF
            ) / 32768.0 - 1.0
            let click1 = exp(-180.0 * t)
            let click2 = t > 0.032
                ? exp(-160.0 * (t - 0.032)) : 0.0
            return sample(
                noise * (click1 + click2 * 0.8)
                    * Double(gain) * 32767.0
            )
        }
    }
}

extension UiSoundCacheStore {
    /// Cached file for an effect, synthesising and
    /// publishing it first when the cache misses.
    /// Synthesis runs here, outside the publish lock,
    /// per the c736 contract. Nil only if the publish
    /// was abandoned/invalid, which a fixed effect key
    /// cannot be — callers treat nil as silent.
    func url(for effect: UiSoundEffect) throws -> URL? {
        if let cached = cachedURL(effectKey: effect.cacheKey) {
            return cached
        }
        let outcome = try publish(
            effectKey: effect.cacheKey,
            wavData: UiSoundSynthesizer.wavData(effect)
        )
        if case let .published(url, _) = outcome {
            return url
        }
        return cachedURL(effectKey: effect.cacheKey)
    }
}

/// Whether an event cue may sound now: UI sounds on
/// (master mute deliberately excluded, as for interaction
/// cues), audible UI gain (Android `MIN_AUDIBLE_VOLUME`),
/// and the per-effect cooldown elapsed. A backwards clock
/// reads as still cooling down, never as a free replay.
struct UiSoundEffectGate: Equatable {
    static let minAudibleVolume: Float = 0.001

    private var lastPlayMs: [UiSoundEffect: Int64] = [:]

    mutating func shouldPlay(
        _ effect: UiSoundEffect,
        nowMs: Int64,
        settings: SoundAudioSettings
    ) -> Bool {
        guard settings.effectiveUiOn,
              settings.effectiveUiGain >= Self.minAudibleVolume
        else { return false }
        if let last = lastPlayMs[effect],
           nowMs - last < effect.cooldownMs {
            return false
        }
        lastPlayMs[effect] = nowMs
        return true
    }
}

/// Bounded slot allocation for the player pool: at most
/// `capacity` cues sound at once on the single-window
/// shell; a cue arriving at a full pool evicts the
/// oldest-started slot (ties: lowest index) rather than
/// queueing stale feedback. Each acquisition carries a
/// generation so a late finish callback from an evicted
/// player can never release the slot's new occupant —
/// the same duplicate-release hazard the c736 contract
/// guards. Pure value state; the host owns the players.
struct UiSoundPlayerPoolPolicy: Equatable {
    struct Slot: Equatable {
        var effect: UiSoundEffect
        var startedMs: Int64
        var generation: Int
    }

    struct Acquisition: Equatable {
        var slot: Int
        var generation: Int
        var evicted: UiSoundEffect?
    }

    let capacity: Int
    private(set) var slots: [Slot?]
    private var nextGeneration = 0

    init(capacity: Int = 4) {
        self.capacity = max(1, capacity)
        self.slots = Array(repeating: nil, count: self.capacity)
    }

    var activeCount: Int {
        slots.reduce(0) { $0 + ($1 == nil ? 0 : 1) }
    }

    mutating func acquire(
        _ effect: UiSoundEffect, nowMs: Int64
    ) -> Acquisition {
        nextGeneration += 1
        let generation = nextGeneration
        if let free = slots.firstIndex(where: { $0 == nil }) {
            slots[free] = Slot(
                effect: effect, startedMs: nowMs,
                generation: generation
            )
            return Acquisition(
                slot: free, generation: generation, evicted: nil
            )
        }
        var oldest = 0
        for index in slots.indices {
            guard let slot = slots[index],
                  let current = slots[oldest] else { continue }
            if slot.startedMs < current.startedMs {
                oldest = index
            }
        }
        let evicted = slots[oldest]?.effect
        slots[oldest] = Slot(
            effect: effect, startedMs: nowMs,
            generation: generation
        )
        return Acquisition(
            slot: oldest, generation: generation, evicted: evicted
        )
    }

    /// Release only the exact acquisition that finished;
    /// a stale generation (evicted/stopped player) is a
    /// no-op. Returns whether a slot was freed.
    @discardableResult
    mutating func release(slot: Int, generation: Int) -> Bool {
        guard slots.indices.contains(slot),
              slots[slot]?.generation == generation
        else { return false }
        slots[slot] = nil
        return true
    }

    mutating func stopAll() {
        slots = Array(repeating: nil, count: capacity)
    }
}

#if canImport(AVFoundation)
    import AVFoundation

    /// Host player pool (mirror cycle 740): gate + cache
    /// store + bounded `AVAudioPlayer` slots. Playback gain
    /// is the settings UI gain applied to the unit-gain
    /// synthesis (Android bakes `volume * 0.45`; here the
    /// 0.45 is already in the WAV, so player volume is the
    /// UI gain itself, clamped to AVAudioPlayer's range).
    /// `stopAll` is the iOS lifecycle hook: backgrounding /
    /// audio interruption silences cues instead of letting
    /// them finish behind another app. Event call sites
    /// remain owed; nothing here invents protocol behaviour.
    final class UiSoundPlayer: NSObject, AVAudioPlayerDelegate,
        @unchecked Sendable {
        private let store: UiSoundCacheStore
        private let lock = NSLock()
        private var gate = UiSoundEffectGate()
        private var policy: UiSoundPlayerPoolPolicy
        private var players: [Int: AVAudioPlayer] = [:]
        private var generations: [Int: Int] = [:]

        init(
            store: UiSoundCacheStore = UiSoundCacheStore(),
            capacity: Int = 4
        ) {
            self.store = store
            self.policy = UiSoundPlayerPoolPolicy(capacity: capacity)
            super.init()
        }

        /// Play one cue if the gate allows it now. Returns
        /// whether playback actually started; every failure
        /// (gate, cache, decode, start) is silent, matching
        /// Android's fire-and-forget cues.
        @discardableResult
        func play(
            _ effect: UiSoundEffect,
            settings: SoundAudioSettings,
            nowMs: Int64
        ) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard gate.shouldPlay(
                effect, nowMs: nowMs, settings: settings
            ) else { return false }
            guard let url = try? store.url(for: effect),
                  let player = try? AVAudioPlayer(contentsOf: url)
            else { return false }
            let acquisition = policy.acquire(effect, nowMs: nowMs)
            if acquisition.evicted != nil {
                players[acquisition.slot]?.stop()
            }
            player.delegate = self
            let gain = settings.effectiveUiGain
            player.volume = gain.isFinite
                ? min(max(gain, 0), 1) : 0
            player.prepareToPlay()
            guard player.play() else {
                policy.release(
                    slot: acquisition.slot,
                    generation: acquisition.generation
                )
                return false
            }
            players[acquisition.slot] = player
            generations[acquisition.slot] = acquisition.generation
            return true
        }

        func stopAll() {
            lock.lock()
            defer { lock.unlock() }
            for player in players.values { player.stop() }
            players.removeAll()
            generations.removeAll()
            policy.stopAll()
        }

        func audioPlayerDidFinishPlaying(
            _ player: AVAudioPlayer, successfully flag: Bool
        ) {
            lock.lock()
            defer { lock.unlock() }
            guard let slot = players.first(
                where: { $0.value === player }
            )?.key, let generation = generations[slot]
            else { return }
            if policy.release(slot: slot, generation: generation) {
                players[slot] = nil
                generations[slot] = nil
            }
        }
    }
#endif
