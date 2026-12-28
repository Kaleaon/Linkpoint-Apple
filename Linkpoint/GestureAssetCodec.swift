// Linkpoint for iOS — Second Life Gesture v2 (`LLMultiGesture`) parser,
// serializer, shortcut badge formatter, ViewerAsset URL builder, and
// gesture list search/filter helpers.
//
// Pure Swift (included in `LinkpointCore` for cross-platform `swift test`
// verification). Matches Firestorm / Second Life `llmultigesture.cpp` v2
// line-oriented asset payloads:
//   version (2)
//   key (U8; 0 = KEY_NONE)
//   mask (U32; 1 = Ctrl, 2 = Alt, 4 = Shift)
//   trigger (single line)
//   replace_with (single line)
//   step_count (Int)
//   steps:
//     0 = STEP_ANIMATION (anim_name, asset_id, flags: 0=start, 1=stop)
//     1 = STEP_SOUND     (sound_name, asset_id, flags)
//     2 = STEP_CHAT      (chat_text, flags)
//     3 = STEP_WAIT      (wait_seconds, flags: 1=time, 2=all_anim)
//     4 = STEP_EOF       (optional sentinel)

import Foundation

/// Second Life gesture step payload matching Firestorm `LLGestureStep` variants.
enum GestureStepKind: Equatable, Sendable {
    /// Step type 0 (`STEP_ANIMATION`): start (`stop == false`, flags 0) or stop (`stop == true`, flags 1).
    case animation(name: String, assetId: UUID, stop: Bool)
    /// Step type 1 (`STEP_SOUND`): play sound asset.
    case sound(name: String, assetId: UUID, flags: Int)
    /// Step type 2 (`STEP_CHAT`): say a line in local chat.
    case chat(text: String, flags: Int)
    /// Step type 3 (`STEP_WAIT`): pause for duration and/or until animations finish.
    case wait(seconds: Double, waitForTime: Bool, waitForAnimations: Bool)

    var wireTypeCode: Int {
        switch self {
        case .animation: return 0
        case .sound: return 1
        case .chat: return 2
        case .wait: return 3
        }
    }
}

/// One ordered step in a Second Life gesture asset.
struct GestureStep: Identifiable, Equatable, Sendable {
    let id: UUID
    var kind: GestureStepKind

    init(id: UUID = UUID(), kind: GestureStepKind) {
        self.id = id
        self.kind = kind
    }
}

/// Parsed or authored Second Life v2 gesture asset (`LLMultiGesture`).
struct GestureAsset: Equatable, Sendable {
    static let currentVersion = 2
    static let nullUuid = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// SL `KEY_*` code (0 = `KEY_NONE`).
    var key: Int
    /// SL `MASK_*` bitmask (1 = Ctrl, 2 = Alt, 4 = Shift).
    var mask: Int
    /// Local chat trigger string (empty when none).
    var trigger: String
    /// Replacement chat text when trigger fires (empty when none).
    var replaceWith: String
    /// Ordered animation, sound, chat, and wait steps.
    var steps: [GestureStep]

    init(
        key: Int = 0,
        mask: Int = 0,
        trigger: String = "",
        replaceWith: String = "",
        steps: [GestureStep] = []
    ) {
        self.key = key
        self.mask = mask
        self.trigger = trigger
        self.replaceWith = replaceWith
        self.steps = steps
    }

    /// Empty default gesture ready for new-gesture creation.
    static var empty: GestureAsset {
        GestureAsset()
    }

    /// Read-only human-readable shortcut label (for example `Ctrl+F2`), or
    /// `nil` when no shortcut key is bound (`key == 0`).
    var shortcutDisplayLabel: String? {
        GestureShortcutFormatter.displayLabel(key: key, mask: mask)
    }
}

/// Cached gesture metadata extracted from fetched/saved assets for list display.
struct GestureListMetadata: Equatable, Sendable {
    let trigger: String?
    let replaceWith: String?
    let shortcutLabel: String?
    let key: Int
    let mask: Int

    init(
        trigger: String?,
        replaceWith: String?,
        shortcutLabel: String?,
        key: Int = 0,
        mask: Int = 0
    ) {
        self.trigger = trigger
        self.replaceWith = replaceWith
        self.shortcutLabel = shortcutLabel
        self.key = key
        self.mask = mask
    }
}

/// Item+asset guard for metadata from an in-flight gesture fetch
/// (session 1527; Android `GestureEngine.mergeLoadedActiveGestures`,
/// 4e5eec5d). iOS has no active-gesture list to merge into \u2014 the
/// list surface is `gestureMetadataByItemId`, keyed by item only \u2014
/// so the same stale-load hazard applies there: a fetch that started
/// for one asset must not overwrite the metadata of the same item
/// after it was replaced with a new asset (or removed) while the
/// fetch was in flight. Authored documents (create/save/initial
/// draft) are the newest state and keep the unguarded cache path;
/// only fetched metadata goes through this guard. The fetched
/// document itself is still returned to its explicit caller \u2014
/// opening/playing a gesture deliberately works while inactive,
/// so a non-nil fetch is not proof the item still carries it.
enum GestureLoadedMetadataPolicy {
    static func shouldCacheLoadedMetadata(
        fetchedAssetId: UUID,
        currentAssetId: UUID?
    ) -> Bool {
        currentAssetId == fetchedAssetId
    }

    /// Batch form: merge fetched metadata into the cache only for
    /// entries whose item still carries the fetched asset. Returns
    /// `existing` unchanged when nothing matched, so callers do not
    /// emit a spurious state update.
    static func mergeLoadedMetadata(
        existing: [UUID: GestureListMetadata],
        loaded: [(itemId: UUID, assetId: UUID, metadata: GestureListMetadata)],
        currentAssetIdByItemId: [UUID: UUID]
    ) -> [UUID: GestureListMetadata] {
        var next = existing
        var changed = false
        for entry in loaded
            where shouldCacheLoadedMetadata(
                fetchedAssetId: entry.assetId,
                currentAssetId: currentAssetIdByItemId[entry.itemId]
            ) {
            next[entry.itemId] = entry.metadata
            changed = true
        }
        return changed ? next : existing
    }
}

/// Re-drive decision for gesture hydration after a fetch
/// completes (session 1995; Android d7074bcc
/// `ViewerSessionGestureHandler`
/// `.redriveGestureFetchIfAssetChanged`). Fetch claims are
/// keyed by item, but loaded merges require the exact
/// item+asset (see `GestureLoadedMetadataPolicy`): if a
/// gesture was deactivated and reactivated with a newer
/// asset while an older fetch held the claim, that fetch's
/// result is dropped by the merge and activation could not
/// launch its own load, leaving the new entry unloaded
/// forever. On fetch completion — both the batch
/// (`fetchPendingGestureAssets`) and single-activate arms
/// on Android — re-drive one load for the currently
/// active asset when it differs from the asset just
/// fetched. Same-asset completion never re-drives, so a
/// failed fetch cannot loop; the re-driven fetch's own
/// completion runs this decision again with its asset, so
/// a further replacement mid-flight chains exactly once
/// more. iOS has no per-item fetch claim or active-entry
/// loaded flag yet (activation rides `onSetGestureActive`),
/// so this lands as the decision seam the session bridge
/// consumes when it gains them; sentinel assets never
/// re-drive, matching Android `isSentinelGestureId` (the
/// same set as
/// `GestureStepExecutionPolicy.isSentinelStepAssetId`).
enum GestureFetchRedrivePolicy {
    struct ActiveEntry: Equatable, Sendable {
        let itemId: UUID
        let assetId: UUID
        let name: String
        let loaded: Bool
    }

    struct Redrive: Equatable, Sendable {
        let itemId: UUID
        let assetId: UUID
        let name: String
    }

    /// The load to launch now that the fetch of
    /// `fetchedAssetId` for `itemId` completed, or `nil`
    /// when nothing is owed: no active entry for the item,
    /// the entry already loaded, it still carries the
    /// fetched asset, its asset is a sentinel, or another
    /// fetch already holds the item claim
    /// (`claimedItemIds` — Android
    /// `gestureFetchInFlight.add` returning false). The
    /// caller claims the item before launching and
    /// releases it before re-deciding on completion.
    static func redriveAfterFetch(
        itemId: UUID,
        fetchedAssetId: UUID,
        activeEntries: [ActiveEntry],
        claimedItemIds: Set<UUID>
    ) -> Redrive? {
        guard !claimedItemIds.contains(itemId) else {
            return nil
        }
        guard let pending = activeEntries.first(where: {
            entry in
            entry.itemId == itemId
                && !entry.loaded
                && entry.assetId != fetchedAssetId
                && !GestureStepExecutionPolicy
                    .isSentinelStepAssetId(entry.assetId)
        }) else { return nil }
        return Redrive(
            itemId: pending.itemId,
            assetId: pending.assetId,
            name: pending.name)
    }
}

/// Editable Second Life gesture shortcut modifier matching `llpreviewgesture.cpp`
/// (`LLPreviewGesture::addModifiers`: None, Shift, Ctrl).
enum GestureShortcutModifier: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case none = 0
    case shift = 0x0004
    case control = 0x0001

    var id: Int { rawValue }

    var displayName: String? {
        switch self {
        case .none: return nil
        case .shift: return "Shift"
        case .control: return "Ctrl"
        }
    }
}

/// Editable Second Life gesture shortcut key matching `llpreviewgesture.cpp`
/// (`LLPreviewGesture::addKeys`: None plus `KEY_F2` through `KEY_F12`).
enum GestureShortcutKey: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case none = 0
    case f2 = 0x83
    case f3 = 0x84
    case f4 = 0x85
    case f5 = 0x86
    case f6 = 0x87
    case f7 = 0x88
    case f8 = 0x89
    case f9 = 0x8A
    case f10 = 0x8B
    case f11 = 0x8C
    case f12 = 0x8D

    var id: Int { rawValue }

    var displayName: String? {
        switch self {
        case .none: return nil
        case .f2: return "F2"
        case .f3: return "F3"
        case .f4: return "F4"
        case .f5: return "F5"
        case .f6: return "F6"
        case .f7: return "F7"
        case .f8: return "F8"
        case .f9: return "F9"
        case .f10: return "F10"
        case .f11: return "F11"
        case .f12: return "F12"
        }
    }
}

/// Formatter for Second Life `LLMultiGesture` shortcut key/mask metadata.
enum GestureShortcutFormatter {
    static let maskControl = 0x0001
    static let maskAlt = 0x0002
    static let maskShift = 0x0004

    // Second Life `indra_constants.h` function-key range (`KEY_F1 = 0x82` ... `KEY_F12 = 0x8D`).
    private static let slKeyF1 = 0x82
    private static let slKeyF12 = 0x8D

    static func keyDisplayLabel(key: Int) -> String? {
        guard key > 0 else { return nil }
        if (slKeyF1 ... slKeyF12).contains(key) {
            return "F\(key - slKeyF1 + 1)"
        }
        if (0x21 ... 0x7E).contains(key), let scalar = UnicodeScalar(key) {
            return String(Character(scalar)).uppercased()
        }
        return "Key \(key)"
    }

    static func modifierDisplayLabel(mask: Int) -> String? {
        guard mask > 0 else { return nil }
        var parts: [String] = []
        if (mask & maskControl) != 0 {
            parts.append("Ctrl")
        }
        if (mask & maskAlt) != 0 {
            parts.append("Alt")
        }
        if (mask & maskShift) != 0 {
            parts.append("Shift")
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: "+")
    }

    static func displayLabel(key: Int, mask: Int) -> String? {
        guard let keyName = keyDisplayLabel(key: key) else { return nil }
        if let modifierLabel = modifierDisplayLabel(mask: mask) {
            return "\(modifierLabel)+\(keyName)"
        }
        return keyName
    }
}

/// Pure conflict and reserved-shortcut checks for `GestureEditorSheetView`.
enum GestureShortcutConflictDetector {
    /// Matches Second Life Viewer `llpreviewgesture.cpp` reserved `Ctrl+F10` check.
    static func isReservedShortcut(key: Int, mask: Int) -> Bool {
        key == GestureShortcutKey.f10.rawValue
            && mask == GestureShortcutModifier.control.rawValue
    }

    /// Returns item IDs of cached active gestures (excluding `excludingItemId`)
    /// bound to the same `(key, mask)` pair. Returns an empty array when `key <= 0`.
    static func conflictingActiveGestureIds(
        key: Int,
        mask: Int,
        excludingItemId: UUID? = nil,
        activeGestureIds: Set<UUID>,
        metadataByItemId: [UUID: GestureListMetadata]
    ) -> [UUID] {
        guard key > 0 else { return [] }
        let normalizedMask = max(mask, 0)
        return activeGestureIds
            .filter { itemId in
                if itemId == excludingItemId {
                    return false
                }
                guard let metadata = metadataByItemId[itemId],
                      metadata.key > 0 else {
                    return false
                }
                return metadata.key == key
                    && max(metadata.mask, 0) == normalizedMask
            }
            .sorted { $0.uuidString < $1.uuidString }
    }
}

/// Pure-Swift Second Life v2 Gesture (`LLMultiGesture`) parser and serializer.
enum GestureAssetCodec {
    static let animFlagStop = 0x01
    static let waitFlagTime = 0x01
    static let waitFlagAllAnim = 0x02
    /// Upper bound on declared gesture steps to prevent uncontrolled heap
    /// allocations from malformed remote payloads.
    static let maxStepCount = 1024

    private static let stepAnimation = 0
    private static let stepSound = 1
    private static let stepChat = 2
    private static let stepWait = 3
    private static let stepEof = 4

    /// Parses UTF-8 Second Life v2 gesture asset bytes. Returns `nil` when the
    /// payload has an unsupported version, unknown step type, or is truncated.
    static func parse(_ data: Data) -> GestureAsset? {
        guard !data.isEmpty else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        return parse(text)
    }

    /// Parses a Second Life v2 gesture text payload.
    static func parse(_ text: String) -> GestureAsset? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last == "" {
            lines.removeLast()
        }

        var cursor = 0
        func nextLine() -> String? {
            guard cursor < lines.count else { return nil }
            let value = lines[cursor]
            cursor += 1
            return value
        }

        guard let versionLine = nextLine(),
              let version = Int(versionLine.trimmingCharacters(in: .whitespaces)),
              version == GestureAsset.currentVersion,
              let keyLine = nextLine(),
              let key = Int(keyLine.trimmingCharacters(in: .whitespaces)),
              let maskLine = nextLine(),
              let mask = Int(maskLine.trimmingCharacters(in: .whitespaces)),
              let trigger = nextLine(),
              let replaceWith = nextLine(),
              let countLine = nextLine(),
              let stepCount = Int(countLine.trimmingCharacters(in: .whitespaces)),
              stepCount >= 0 && stepCount <= maxStepCount else {
            return nil
        }

        var steps: [GestureStep] = []
        steps.reserveCapacity(min(stepCount, lines.count - cursor))

        for _ in 0 ..< stepCount {
            guard let typeLine = nextLine(),
                  let stepType = Int(typeLine.trimmingCharacters(in: .whitespaces)) else {
                return nil
            }
            switch stepType {
            case stepAnimation:
                guard let name = nextLine(),
                      let uuidRaw = nextLine(),
                      let assetId = UUID(uuidString: uuidRaw.trimmingCharacters(in: .whitespaces)),
                      let flagsLine = nextLine(),
                      let flags = Int(flagsLine.trimmingCharacters(in: .whitespaces)) else {
                    return nil
                }
                let isStop = (flags & animFlagStop) != 0
                steps.append(GestureStep(kind: .animation(name: name, assetId: assetId, stop: isStop)))

            case stepSound:
                guard let name = nextLine(),
                      let uuidRaw = nextLine(),
                      let assetId = UUID(uuidString: uuidRaw.trimmingCharacters(in: .whitespaces)),
                      let flagsLine = nextLine(),
                      let flags = Int(flagsLine.trimmingCharacters(in: .whitespaces)) else {
                    return nil
                }
                steps.append(GestureStep(kind: .sound(name: name, assetId: assetId, flags: flags)))

            case stepChat:
                guard let chatText = nextLine(),
                      let flagsLine = nextLine(),
                      let flags = Int(flagsLine.trimmingCharacters(in: .whitespaces)) else {
                    return nil
                }
                steps.append(GestureStep(kind: .chat(text: chatText, flags: flags)))

            case stepWait:
                guard let secondsLine = nextLine(),
                      let seconds = Double(secondsLine.trimmingCharacters(in: .whitespaces)),
                      seconds.isFinite,
                      let flagsLine = nextLine(),
                      let flags = Int(flagsLine.trimmingCharacters(in: .whitespaces)) else {
                    return nil
                }
                let waitForTime = (flags & waitFlagTime) != 0
                let waitForAnimations = (flags & waitFlagAllAnim) != 0
                steps.append(
                    GestureStep(
                        kind: .wait(
                            seconds: max(seconds, 0),
                            waitForTime: waitForTime,
                            waitForAnimations: waitForAnimations
                        )
                    )
                )

            case stepEof:
                return GestureAsset(
                    key: key,
                    mask: mask,
                    trigger: trigger,
                    replaceWith: replaceWith,
                    steps: steps
                )

            default:
                return nil
            }
        }

        return GestureAsset(
            key: key,
            mask: mask,
            trigger: trigger,
            replaceWith: replaceWith,
            steps: steps
        )
    }

    /// Serializes a `GestureAsset` to canonical Second Life v2 UTF-8 bytes.
    static func serialize(_ asset: GestureAsset) -> Data {
        Data(serializeToString(asset).utf8)
    }

    /// Serializes a `GestureAsset` to its canonical Second Life v2 string representation.
    static func serializeToString(_ asset: GestureAsset) -> String {
        let normalizedKey = max(asset.key, 0)
        let normalizedMask = normalizedKey == 0 ? 0 : max(asset.mask, 0)
        var lines: [String] = [
            String(GestureAsset.currentVersion),
            String(normalizedKey),
            String(normalizedMask),
            sanitizeSingleLine(asset.trigger),
            sanitizeSingleLine(asset.replaceWith),
            String(asset.steps.count),
        ]

        for step in asset.steps {
            switch step.kind {
            case .animation(let name, let assetId, let stop):
                lines.append(String(stepAnimation))
                lines.append(sanitizeSingleLine(name))
                lines.append(assetId.uuidString.lowercased())
                lines.append(String(stop ? animFlagStop : 0))

            case .sound(let name, let assetId, let flags):
                lines.append(String(stepSound))
                lines.append(sanitizeSingleLine(name))
                lines.append(assetId.uuidString.lowercased())
                lines.append(String(flags))

            case .chat(let text, let flags):
                lines.append(String(stepChat))
                lines.append(sanitizeSingleLine(text))
                lines.append(String(flags))

            case .wait(let seconds, let waitForTime, let waitForAnimations):
                let clampedSeconds = seconds.isFinite ? max(seconds, 0) : 0
                var flags = 0
                if waitForTime { flags |= waitFlagTime }
                if waitForAnimations { flags |= waitFlagAllAnim }
                lines.append(String(stepWait))
                lines.append(formatWaitSeconds(clampedSeconds))
                lines.append(String(flags))
            }
        }

        return lines.joined(separator: "\n") + "\n"
    }

    static func sanitizeSingleLine(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private static func formatWaitSeconds(_ seconds: Double) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), seconds)
    }
}

/// Pure `ViewerAsset` gesture download URL builder (`?gesture_id=<uuid>`) with
/// `EndpointSecurityPolicy` enforcement.
enum GestureViewerAssetURL {
    static func build(
        capUrl: String,
        assetId: UUID,
        policy: EndpointSecurityPolicy
    ) -> URL? {
        let trimmed = capUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              (try? policy.validateUrl(trimmed)) != nil,
              var components = URLComponents(string: trimmed) else {
            return nil
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "gesture_id" }
        items.append(URLQueryItem(name: "gesture_id", value: assetId.uuidString.lowercased()))
        components.queryItems = items
        guard let url = components.url,
              (try? policy.validateUrl(url.absoluteString)) != nil else {
            return nil
        }
        return url
    }
}

/// Pure search and active-only filtering for `GesturesView`.
enum GestureListFilter {
    static func filter(
        _ gestures: [TextModeGesture],
        query: String,
        activeOnly: Bool
    ) -> [TextModeGesture] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return gestures.filter { gesture in
            if activeOnly && !gesture.isActive {
                return false
            }
            guard !trimmed.isEmpty else { return true }
            if gesture.name.localizedCaseInsensitiveContains(trimmed) {
                return true
            }
            if let trigger = gesture.trigger,
               trigger.localizedCaseInsensitiveContains(trimmed) {
                return true
            }
            if let replaceWith = gesture.replaceWith,
               replaceWith.localizedCaseInsensitiveContains(trimmed) {
                return true
            }
            return false
        }
    }
}

/// Session 1890 (Android a830c4a5): sentinel animation /
/// sound steps are skipped at execution, not just at
/// gesture fetch/activate. Android executeGestureSteps
/// (live AgentAnimation + SoundTrigger) and its local
/// preview sound callback previously excluded only the
/// null UUID, so a parsed gesture naming a blank /
/// invisible / default-avatar / BoM sentinel still
/// fired for an id that
/// names no asset; all three sites now route through
/// isSentinelGestureId. iOS has no step-execution host
/// yet (playGesture delegates to an unwired handler), so
/// this is the pure execution-plan seam that host must
/// consume: filter steps through executableSteps before
/// sending, and localPreviewSoundAssetIds for the local
/// preview callback. Chat/wait steps always execute.
/// The sentinel set is Android's gesture set exactly -
/// null/blank/invisible/default-avatar/BoM
/// (default-avatar added session 1907, Android
/// 103ab259); transparent is deliberately
/// NOT refused here (unlike CapabilityAssetSentinelPolicy
/// .mayFetch), matching Android. UNVERIFIED-ON-APPLE.
enum GestureStepExecutionPolicy {
    static func isSentinelStepAssetId(_ assetId: UUID) -> Bool {
        assetId == AvatarTextureSlots.nullId
            || assetId == AvatarTextureSlots.blankId
            || AvatarTextureSlots.isInvisibleTexture(assetId)
            || assetId == AvatarTextureSlots.imgDefaultAvatar
            || AvatarTextureSlots.isBomSentinel(assetId)
    }

    static func mayExecute(_ step: GestureStep) -> Bool {
        switch step.kind {
        case .animation(_, let assetId, _),
             .sound(_, let assetId, _):
            return !isSentinelStepAssetId(assetId)
        case .chat, .wait:
            return true
        }
    }

    /// Steps the host may execute, order preserved:
    /// sentinel animation/sound steps dropped, real
    /// animation/sound and every chat/wait kept.
    static func executableSteps(
        _ steps: [GestureStep]
    ) -> [GestureStep] {
        steps.filter { mayExecute($0) }
    }

    /// Sound ids the local preview may invoke, in step
    /// order (Android localOnly onLocalSound site).
    static func localPreviewSoundAssetIds(
        _ steps: [GestureStep]
    ) -> [UUID] {
        steps.compactMap { step in
            guard case .sound(_, let assetId, _) = step.kind,
                  !isSentinelStepAssetId(assetId) else {
                return nil
            }
            return assetId
        }
    }
}

/// Session 1891: step-execution host consuming the
/// s1890 policy (Android executeGestureSteps /
/// executeLocalGesturePreview, ViewerSessionGestureHandler
/// at 4a689822). Live: disconnected at entry returns,
/// disconnect mid-gesture breaks; sentinel animation /
/// sound steps never reach the sinks; started animations
/// are tracked in start order, a stop step untracks, a
/// wait-for-animations step waits on the started snapshot
/// then untracks it, and cancellation stops every still-
/// started animation (when still connected) before
/// rethrowing. Wait time is capped at Android
/// GestureEngine.MAX_WAIT_SECONDS (30 s) live and 15 s in
/// local preview. Local preview: animation steps are
/// skipped entirely, sound/chat go to the local sinks
/// (chat trimmed, empty dropped), and the stop-preview
/// sink always fires, cancellation included. Chat text is
/// handed to the sink raw live / trimmed local - channel
/// parsing and RLVA gating stay with the caller's chat
/// path, exactly as Android parses/gates before sending;
/// this host invents no chat behaviour. Sinks are the
/// session's: AgentAnimation / SoundTrigger / ChatFromViewer
/// live, preview callbacks local. MainActor because the
/// iOS store/session shell is; UNVERIFIED-ON-APPLE.
@MainActor
enum GestureStepExecutionHost {
    static let maxLiveWaitMilliseconds = 30_000
    static let maxLocalWaitMilliseconds = 15_000

    struct Sinks {
        var animation: (UUID, Bool) -> Void = { _, _ in }
        var sound: (UUID) -> Void = { _ in }
        var chat: (String) -> Void = { _ in }
        var localChat: (String) -> Void = { _ in }
        var localSound: (UUID) -> Void = { _ in }
        var stopLocalPreview: () -> Void = {}
        var isConnected: () -> Bool = { true }
        /// Wait `milliseconds` and/or for `animations`;
        /// false means disconnected - stop executing.
        var wait: (Int, [UUID]) async throws -> Bool = {
            milliseconds, _ in
            if milliseconds > 0 {
                try await Task.sleep(
                    nanoseconds: UInt64(milliseconds)
                        * 1_000_000)
            }
            return true
        }
    }

    static func execute(
        steps: [GestureStep],
        localOnly: Bool = false,
        sinks: Sinks
    ) async throws {
        if localOnly {
            try await executeLocalPreview(
                steps: steps, sinks: sinks)
            return
        }
        guard sinks.isConnected() else { return }
        var startedAnimations: [UUID] = []
        do {
            for step in steps {
                guard sinks.isConnected() else { break }
                switch step.kind {
                case .animation(_, let assetId, let stop):
                    guard !GestureStepExecutionPolicy
                        .isSentinelStepAssetId(assetId)
                    else { continue }
                    sinks.animation(assetId, !stop)
                    if stop {
                        startedAnimations.removeAll {
                            $0 == assetId
                        }
                    } else if !startedAnimations
                        .contains(assetId) {
                        startedAnimations.append(assetId)
                    }
                case .sound(_, let assetId, _):
                    guard !GestureStepExecutionPolicy
                        .isSentinelStepAssetId(assetId)
                    else { continue }
                    sinks.sound(assetId)
                case .chat(let text, _):
                    sinks.chat(text)
                case .wait(
                    let seconds, let waitForTime,
                    let waitForAnimations):
                    let delay = waitMilliseconds(
                        seconds: seconds,
                        waitForTime: waitForTime,
                        cap: maxLiveWaitMilliseconds)
                    let animsToWait = waitForAnimations
                        ? startedAnimations : []
                    if delay > 0 || !animsToWait.isEmpty {
                        guard try await sinks.wait(
                            delay, animsToWait)
                        else { return }
                    }
                    if !animsToWait.isEmpty {
                        startedAnimations.removeAll {
                            animsToWait.contains($0)
                        }
                    }
                }
            }
        } catch is CancellationError {
            if sinks.isConnected() {
                for assetId in startedAnimations {
                    sinks.animation(assetId, false)
                }
            }
            throw CancellationError()
        }
    }

    private static func executeLocalPreview(
        steps: [GestureStep],
        sinks: Sinks
    ) async throws {
        defer { sinks.stopLocalPreview() }
        for step in steps {
            switch step.kind {
            case .animation:
                continue
            case .sound(_, let assetId, _):
                guard !GestureStepExecutionPolicy
                    .isSentinelStepAssetId(assetId)
                else { continue }
                sinks.localSound(assetId)
            case .chat(let text, _):
                let rendered = text.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                if !rendered.isEmpty {
                    sinks.localChat(rendered)
                }
            case .wait(let seconds, let waitForTime, _):
                let delay = waitMilliseconds(
                    seconds: seconds,
                    waitForTime: waitForTime,
                    cap: maxLocalWaitMilliseconds)
                if delay > 0 {
                    guard try await sinks.wait(delay, [])
                    else { return }
                }
            }
        }
    }

    static func waitMilliseconds(
        seconds: Double,
        waitForTime: Bool,
        cap: Int
    ) -> Int {
        guard waitForTime, seconds.isFinite,
              seconds > 0 else { return 0 }
        return min(Int(seconds * 1000), cap)
    }
}

/// Session 1895: gesture chat-step resolution for the
/// session sink (Android executeGestureSteps chat site:
/// LocalChatCommandParser.parse + rlva.canSendChat(channel)
/// before ChatFromViewer). iOS reuses its composer trigger
/// parser, whose vectors match Android's parser for
/// `/<int>`, `/shout`, `/whisper`, `/say`, plain text and
/// unknown slash lines (kept intact, channel 0); bare
/// triggers resolve to nil and never fall back to channel
/// 0 (Android returns null there too; bare `/me` is the
/// one divergence - Android sends it verbatim, the iOS
/// composer rule drops it). No macro/CmdLine/gesture-
/// trigger expansion: a gesture step is already expanded
/// content, exactly as Android parses it. UNVERIFIED-ON-APPLE.
enum GestureChatStepPolicy {
    struct Resolved: Equatable {
        let message: String
        let chatType: Int
        let channel: Int
    }

    static func resolveLiveChat(
        _ text: String,
        canSendChat: (Int) -> Bool
    ) -> Resolved? {
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let resolved: Resolved
        switch LocalChatTriggerParser.parse(
            trimmedLine: trimmed) {
        case .triggered(let message, let chatType, let channel),
             .passthrough(let message, let chatType, let channel):
            resolved = Resolved(
                message: message, chatType: chatType,
                channel: channel)
        case .empty, .usageError:
            return nil
        }
        guard canSendChat(resolved.channel) else { return nil }
        return resolved
    }

    /// Local-preview rendering (Android rendered =
    /// parsed?.message ?: trimmed, empty dropped by the
    /// host): trigger prefixes are stripped, plain and
    /// unknown-slash text render trimmed verbatim.
    static func localPreviewText(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        switch LocalChatTriggerParser.parse(
            trimmedLine: trimmed) {
        case .triggered(let message, _, _),
             .passthrough(let message, _, _):
            return message.isEmpty ? nil : message
        case .empty, .usageError:
            return nil
        }
    }
}
