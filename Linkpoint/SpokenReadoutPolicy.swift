// Linkpoint for iOS/macOS/visionOS — pure-Swift spoken readout policy,
// priority queue, coalescing, truncation, RLVa masking, and Privacy Shield
// redaction engine.
//
// Included in `LinkpointCore` so `swift test` runs on macOS and Linux without
// AVFoundation or UIKit dependencies.

import Foundation

/// Logical channels that can be individually enabled or muted for commute spoken readout.
public enum SpokenReadoutChannel: String, CaseIterable, Hashable, Sendable {
    case localChat
    case privateIm
    case groupChat
    case radarAlerts
    case scriptDialogs

    var privacyShieldChannel: PrivacyShieldRedactedSpokenChannel? {
        switch self {
        case .localChat: return .localChat
        case .privateIm: return nil
        case .groupChat: return .groupChat
        case .radarAlerts: return .radarAlert
        case .scriptDialogs: return .scriptDialog
        }
    }
}

/// Priority levels for queued spoken readout utterances.
public enum SpokenReadoutPriority: Int, Comparable, Hashable, Sendable {
    case low = 0
    case normal = 1
    case high = 2
    case urgent = 3

    public static func < (lhs: SpokenReadoutPriority, rhs: SpokenReadoutPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Availability status of the backing speech synthesizer and voice assets.
public enum SpokenReadoutEngineStatus: String, Equatable, Sendable {
    case uninitialized
    case initializing
    case ready
    case unavailable
    case languageMissing
}

/// Observable snapshot surfaced to `VoiceStore`, `SoundSettingsView`, and `QuickPrefsViews`.
public struct SpokenReadoutState: Equatable, Sendable {
    public var engineStatus: SpokenReadoutEngineStatus
    public var isSpeaking: Bool
    public var isMuted: Bool
    public var isSuppressedByDictation: Bool
    public var queueDepth: Int
    public var activeLocaleTag: String?
    public var lastMissingLocaleTag: String?

    public init(
        engineStatus: SpokenReadoutEngineStatus = .uninitialized,
        isSpeaking: Bool = false,
        isMuted: Bool = false,
        isSuppressedByDictation: Bool = false,
        queueDepth: Int = 0,
        activeLocaleTag: String? = nil,
        lastMissingLocaleTag: String? = nil
    ) {
        self.engineStatus = engineStatus
        self.isSpeaking = isSpeaking
        self.isMuted = isMuted
        self.isSuppressedByDictation = isSuppressedByDictation
        self.queueDepth = queueDepth
        self.activeLocaleTag = activeLocaleTag
        self.lastMissingLocaleTag = lastMissingLocaleTag
    }

    public var isEngineDegraded: Bool {
        engineStatus == .unavailable || engineStatus == .languageMissing
    }
}

/// Incoming event submitted to `SpokenReadoutQueue`.
public struct SpokenReadoutItem: Equatable, Sendable {
    public let channel: SpokenReadoutChannel
    public let priority: SpokenReadoutPriority
    public let rawText: String
    public let senderId: UUID?
    public let senderName: String?
    public let messageId: Int64?
    public let conversationId: String?
    public let isKeywordAlert: Bool
    public let respectDoNotDisturb: Bool
    public let enqueuedAtMs: Int64
    public let explicitLocaleTag: String?

    public init(
        channel: SpokenReadoutChannel,
        priority: SpokenReadoutPriority,
        rawText: String,
        senderId: UUID? = nil,
        senderName: String? = nil,
        messageId: Int64? = nil,
        conversationId: String? = nil,
        isKeywordAlert: Bool = false,
        respectDoNotDisturb: Bool = true,
        enqueuedAtMs: Int64,
        explicitLocaleTag: String? = nil
    ) {
        self.channel = channel
        self.priority = priority
        self.rawText = rawText
        self.senderId = senderId
        self.senderName = senderName
        self.messageId = messageId
        self.conversationId = conversationId
        self.isKeywordAlert = isKeywordAlert
        self.respectDoNotDisturb = respectDoNotDisturb
        self.enqueuedAtMs = enqueuedAtMs
        self.explicitLocaleTag = explicitLocaleTag
    }
}

/// A formatted, privacy-checked utterance stored inside `SpokenReadoutQueue`.
public struct SpokenReadoutQueuedUtterance: Equatable, Sendable {
    public let id: String
    public let channel: SpokenReadoutChannel
    public var priority: SpokenReadoutPriority
    public let senderKey: String?
    public let senderName: String?
    public var bodyText: String
    public var spokenText: String
    public var localeTag: String?
    public var enqueuedAtMs: Int64
    public let redacted: Bool

    public init(
        id: String,
        channel: SpokenReadoutChannel,
        priority: SpokenReadoutPriority,
        senderKey: String?,
        senderName: String?,
        bodyText: String,
        spokenText: String,
        localeTag: String?,
        enqueuedAtMs: Int64,
        redacted: Bool
    ) {
        self.id = id
        self.channel = channel
        self.priority = priority
        self.senderKey = senderKey
        self.senderName = senderName
        self.bodyText = bodyText
        self.spokenText = spokenText
        self.localeTag = localeTag
        self.enqueuedAtMs = enqueuedAtMs
        self.redacted = redacted
    }
}

/// Evaluation context passed into `SpokenReadoutPolicy` / `SpokenReadoutQueue`.
struct SpokenReadoutContext: Equatable, Sendable {
    let settings: SoundAudioSettings
    let isDoNotDisturb: Bool
    let mutedIds: Set<UUID>
    let isHeadsetConnected: Bool
    let isVoiceOrRingingActive: Bool
    let isPrivacyShieldActive: Bool
    let canShowNames: Bool
    let canShowLocation: Bool
    let appLocale: Locale

    init(
        settings: SoundAudioSettings,
        isDoNotDisturb: Bool = false,
        mutedIds: Set<UUID> = [],
        isHeadsetConnected: Bool = true,
        isVoiceOrRingingActive: Bool = false,
        isPrivacyShieldActive: Bool = false,
        canShowNames: Bool = true,
        canShowLocation: Bool = true,
        appLocale: Locale = .current
    ) {
        self.settings = settings
        self.isDoNotDisturb = isDoNotDisturb
        self.mutedIds = mutedIds
        self.isHeadsetConnected = isHeadsetConnected
        self.isVoiceOrRingingActive = isVoiceOrRingingActive
        self.isPrivacyShieldActive = isPrivacyShieldActive
        self.canShowNames = canShowNames
        self.canShowLocation = canShowLocation
        self.appLocale = appLocale
    }
}

/// Result of applying Privacy Shield rules to a spoken readout item.
public enum SpokenReadoutRedactionResult: Equatable, Sendable {
    case passThrough
    case suppress
    case redact(String)
}

/// Result of resolving per-message spoken text and BCP-47 voice locale.
public struct ResolvedSpokenText: Equatable, Sendable {
    public let text: String
    public let localeTag: String?
    public let missingRequestedLocaleTag: String?

    public init(
        text: String,
        localeTag: String?,
        missingRequestedLocaleTag: String? = nil
    ) {
        self.text = text
        self.localeTag = localeTag
        self.missingRequestedLocaleTag = missingRequestedLocaleTag
    }
}

/// Notification category and action identifiers for hands-free Skip and Mute controls.
public enum SpokenReadoutNotificationPolicy {
    public static let categoryIdentifier = "LINKPOINT_SPOKEN_READOUT"
    public static let actionSkip = "spoken_readout_skip"
    public static let actionMute = "spoken_readout_mute"
}

/// Pure-Swift spoken readout formatting, truncation, RLVa masking, Privacy Shield
/// redaction, locale resolution, and speech-rate mapping policy.
public enum SpokenReadoutPolicy {
    public static let defaultMaxQueueDepth = 16
    public static let defaultCoalesceWindowMs: Int64 = 4_000
    public static let defaultStaleLowPriorityAgeMs: Int64 = 15_000
    public static let defaultMaxUtteranceChars = 240
    private static let maxInlineDialogChoices = 4
    fileprivate static let rlvaMaskedSenderFallback = "Someone"

    /// Collapses contiguous whitespace into single spaces and trims ends.
    public static func normalize(_ text: String) -> String {
        let components = text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        return components.joined(separator: " ")
    }

    /// Truncates `text` to at most `maxChars` characters at a word boundary when
    /// a space falls in the second half of the budget, appending `"…"`.
    public static func truncate(
        _ text: String,
        maxChars: Int = defaultMaxUtteranceChars
    ) -> String {
        let cleaned = normalize(text)
        guard cleaned.count > maxChars else { return cleaned }
        guard maxChars > 1 else { return "…" }

        let budget = maxChars - 1
        let prefixText = String(cleaned.prefix(budget))
        if let lastSpace = prefixText.lastIndex(of: " ") {
            let spaceOffset = prefixText.distance(from: prefixText.startIndex, to: lastSpace)
            if spaceOffset >= budget / 2 {
                let wordPrefix = String(prefixText[..<lastSpace])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return wordPrefix + "…"
            }
        }
        return prefixText.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    /// Formats an optional sender name and message body with RLVa `canShowNames`
    /// masking and word-boundary truncation.
    fileprivate static func formatSenderBody(
        senderName: String?,
        body: String,
        canShowNames: Bool = true,
        maxChars: Int = defaultMaxUtteranceChars
    ) -> String {
        let cleanBody = normalize(body)
        guard !cleanBody.isEmpty else { return "" }
        let rawSender = senderName.map(normalize).flatMap { $0.isEmpty ? nil : $0 }
        let effectiveSender: String?
        if rawSender != nil {
            effectiveSender = canShowNames ? rawSender : rlvaMaskedSenderFallback
        } else {
            effectiveSender = nil
        }
        let combined = effectiveSender.map { "\($0): \(cleanBody)" } ?? cleanBody
        return truncate(combined, maxChars: maxChars)
    }

    /// Formats a script dialog (`llDialog` or `llTextBox`) for spoken readout.
    public static func formatScriptDialog(
        objectName: String,
        message: String,
        visibleButtons: [String],
        isTextBox: Bool,
        maxChars: Int = defaultMaxUtteranceChars
    ) -> String {
        let cleanObject = normalize(objectName)
        let resolvedObject = cleanObject.isEmpty ? "Scripted object" : cleanObject
        let cleanMessage = normalize(message)

        let choicesSummary: String
        if isTextBox {
            choicesSummary = "Text reply requested."
        } else {
            let labels = visibleButtons.map(normalize).filter { !$0.isEmpty }
            if labels.isEmpty {
                choicesSummary = ""
            } else if labels.count <= maxInlineDialogChoices {
                choicesSummary = "Choices: \(labels.joined(separator: ", "))."
            } else {
                let preview = labels.prefix(3).joined(separator: ", ")
                choicesSummary = "\(labels.count) choices including \(preview)."
            }
        }

        var parts = ["Dialog from \(resolvedObject)."]
        if !cleanMessage.isEmpty {
            let endsWithPunctuation = cleanMessage.hasSuffix(".")
                || cleanMessage.hasSuffix("!")
                || cleanMessage.hasSuffix("?")
            parts.append(endsWithPunctuation ? cleanMessage : "\(cleanMessage).")
        }
        if !choicesSummary.isEmpty {
            parts.append(choicesSummary)
        }
        return truncate(parts.joined(separator: " "), maxChars: maxChars)
    }

    /// Formats a `RadarAlertEvent` while enforcing RLVa `canShowNames()` and
    /// `canShowLocation()` restrictions.
    public static func formatRadarAlert(
        event: RadarAlertEvent,
        canShowNames: Bool,
        canShowLocation: Bool,
        maxChars: Int = defaultMaxUtteranceChars
    ) -> String {
        let trimmedName = normalize(event.residentName)
        let resolvedName: String
        if !canShowNames {
            resolvedName = rlvaMaskedSenderFallback
        } else if trimmedName.isEmpty {
            resolvedName = "Unknown resident"
        } else {
            resolvedName = trimmedName
        }

        let text: String
        switch event.kind {
        case .range(let band, let transition, let distanceMetres):
            let verb = transition == .entered ? "entered" : "left"
            if !canShowLocation {
                text = "\(resolvedName) \(verb) nearby."
            } else if let distanceMetres, distanceMetres.isFinite, distanceMetres >= 0 {
                let rounded = RadarScreenIntPolicy.rounded(distanceMetres)
                text = "\(resolvedName) \(verb) \(band.displayName) (\(rounded) m)."
            } else {
                text = "\(resolvedName) \(verb) \(band.displayName)."
            }
        case .youngAvatar(let ageDays, let thresholdDays):
            let ageUnit = ageDays == 1 ? "day" : "days"
            let thresholdUnit = thresholdDays == 1 ? "day" : "days"
            text = "Young avatar alert: \(resolvedName) is \(ageDays) \(ageUnit) old (under \(thresholdDays) \(thresholdUnit))."
        }
        return truncate(text, maxChars: maxChars)
    }

    /// Mirrors Android `PrivacyShieldPolicy.redactSpokenReadout`:
    /// - When inactive, passes through untouched.
    /// - When active, suppresses private IMs and keyword alerts completely, and
    ///   replaces public channels with localized generic notices via
    ///   `PrivacyShieldRedactedSpokenLabels`.
    fileprivate static func redactSpokenReadout(
        channel: SpokenReadoutChannel,
        isKeywordAlert: Bool,
        privacyShieldActive: Bool,
        locale: Locale
    ) -> SpokenReadoutRedactionResult {
        guard privacyShieldActive else { return .passThrough }
        if isKeywordAlert || channel == .privateIm {
            return .suppress
        }
        guard let privacyChannel = channel.privacyShieldChannel else {
            return .suppress
        }
        let notice = PrivacyShieldRedactedSpokenLabels.label(
            channel: privacyChannel,
            in: locale
        )
        return .redact(notice)
    }

    /// Resolves spoken text and BCP-47 voice locale with fallback to app or
    /// translation locale, reporting missing voices when requested tags are unsupported.
    fileprivate static func resolveLocale(
        rawText: String,
        explicitLocaleTag: String?,
        detectedLocaleTag: String?,
        appLocaleTag: String?,
        isLanguageSupported: (String) -> Bool
    ) -> ResolvedSpokenText {
        let candidates = [explicitLocaleTag, detectedLocaleTag, appLocaleTag]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard let primary = candidates.first else {
            return ResolvedSpokenText(text: rawText, localeTag: nil)
        }

        if isLanguageSupported(primary) {
            return ResolvedSpokenText(text: rawText, localeTag: primary)
        }

        for fallback in candidates.dropFirst() where isLanguageSupported(fallback) {
            return ResolvedSpokenText(
                text: rawText,
                localeTag: fallback,
                missingRequestedLocaleTag: primary
            )
        }

        return ResolvedSpokenText(
            text: rawText,
            localeTag: nil,
            missingRequestedLocaleTag: primary
        )
    }

    /// Maps a user speech rate multiplier in `[0.5, 2.0]` onto `AVSpeechUtterance`
    /// rate bounds (`minRate ... maxRate`, centered on `defaultRate`).
    public static func mapSpeechRate(
        userMultiplier: Float,
        minimumRate: Float,
        defaultRate: Float,
        maximumRate: Float
    ) -> Float {
        let clamped = SoundAudioSettings.clampSpokenReadoutRate(userMultiplier)
        if clamped <= 1.0 {
            let t = (clamped - SoundAudioSettings.minSpokenReadoutRate)
                / (1.0 - SoundAudioSettings.minSpokenReadoutRate)
            return minimumRate + (defaultRate - minimumRate) * t
        } else {
            let t = (clamped - 1.0)
                / (SoundAudioSettings.maxSpokenReadoutRate - 1.0)
            return defaultRate + (maximumRate - defaultRate) * t
        }
    }
}

/// Pure-Swift priority queue state machine for spoken readout.
///
/// Enforces:
/// - Maximum queue depth (`16`) with low-priority eviction first
/// - 4-second same-sender coalescing on the same channel (for non-redacted items)
/// - 15-second stale `.low`-priority pruning
/// - 240-character word-boundary truncation
/// - DND, muted-sender, headset-only, voice/dictation, RLVa, and Privacy Shield gates
public struct SpokenReadoutQueue: Equatable, Sendable {
    public let maxQueueDepth: Int
    public let coalesceWindowMs: Int64
    public let staleLowPriorityAgeMs: Int64
    public let maxUtteranceChars: Int

    public private(set) var items: [SpokenReadoutQueuedUtterance] = []
    public private(set) var activeUtterance: SpokenReadoutQueuedUtterance?
    public private(set) var isMuted: Bool = false
    public private(set) var isSuppressedByDictation: Bool = false
    public private(set) var lastMissingLocaleTag: String?
    private var sequence: Int64 = 0

    public init(
        maxQueueDepth: Int = SpokenReadoutPolicy.defaultMaxQueueDepth,
        coalesceWindowMs: Int64 = SpokenReadoutPolicy.defaultCoalesceWindowMs,
        staleLowPriorityAgeMs: Int64 = SpokenReadoutPolicy.defaultStaleLowPriorityAgeMs,
        maxUtteranceChars: Int = SpokenReadoutPolicy.defaultMaxUtteranceChars
    ) {
        self.maxQueueDepth = max(1, maxQueueDepth)
        self.coalesceWindowMs = max(0, coalesceWindowMs)
        self.staleLowPriorityAgeMs = max(0, staleLowPriorityAgeMs)
        self.maxUtteranceChars = max(2, maxUtteranceChars)
    }

    public func makeState(engineStatus: SpokenReadoutEngineStatus) -> SpokenReadoutState {
        SpokenReadoutState(
            engineStatus: engineStatus,
            isSpeaking: activeUtterance != nil,
            isMuted: isMuted,
            isSuppressedByDictation: isSuppressedByDictation,
            queueDepth: items.count,
            activeLocaleTag: activeUtterance?.localeTag,
            lastMissingLocaleTag: lastMissingLocaleTag
        )
    }

    /// Attempts to enqueue `item` under `context`. Returns `true` if queued or coalesced.
    @discardableResult
    mutating func enqueue(
        _ item: SpokenReadoutItem,
        context: SpokenReadoutContext,
        detectedLocaleTag: String? = nil,
        isLanguageSupported: (String) -> Bool = { _ in true }
    ) -> Bool {
        guard !isMuted, !isSuppressedByDictation else { return false }
        guard context.settings.spokenReadoutEnabled else { return false }
        guard context.settings.isSpokenReadoutChannelEnabled(item.channel) else { return false }
        if context.isDoNotDisturb && item.respectDoNotDisturb { return false }
        if let senderId = item.senderId, context.mutedIds.contains(senderId) { return false }
        if context.settings.spokenReadoutHeadsetOnly && !context.isHeadsetConnected { return false }
        if context.isVoiceOrRingingActive { return false }

        let redaction = SpokenReadoutPolicy.redactSpokenReadout(
            channel: item.channel,
            isKeywordAlert: item.isKeywordAlert,
            privacyShieldActive: context.isPrivacyShieldActive,
            locale: context.appLocale
        )

        let spokenText: String
        let bodyText: String
        let localeTag: String?
        let senderKey: String?
        let resolvedSenderName: String?
        let isRedacted: Bool

        switch redaction {
        case .suppress:
            return false
        case .redact(let notice):
            spokenText = SpokenReadoutPolicy.truncate(notice, maxChars: maxUtteranceChars)
            bodyText = spokenText
            localeTag = context.appLocale.identifier
            senderKey = nil
            resolvedSenderName = nil
            isRedacted = true
        case .passThrough:
            let resolved = SpokenReadoutPolicy.resolveLocale(
                rawText: item.rawText,
                explicitLocaleTag: item.explicitLocaleTag,
                detectedLocaleTag: detectedLocaleTag,
                appLocaleTag: context.appLocale.identifier,
                isLanguageSupported: isLanguageSupported
            )
            if let missing = resolved.missingRequestedLocaleTag {
                lastMissingLocaleTag = missing
            }
            bodyText = SpokenReadoutPolicy.normalize(resolved.text)
            guard !bodyText.isEmpty else { return false }
            spokenText = SpokenReadoutPolicy.formatSenderBody(
                senderName: item.senderName,
                body: bodyText,
                canShowNames: context.canShowNames,
                maxChars: maxUtteranceChars
            )
            guard !spokenText.isEmpty else { return false }
            localeTag = resolved.localeTag
            let cleanSender = item.senderName.map(SpokenReadoutPolicy.normalize)
                .flatMap { $0.isEmpty ? nil : $0 }
            if cleanSender != nil {
                resolvedSenderName = context.canShowNames
                    ? cleanSender
                    : SpokenReadoutPolicy.rlvaMaskedSenderFallback
            } else {
                resolvedSenderName = nil
            }
            if let senderId = item.senderId {
                senderKey = "\(item.channel.rawValue):\(senderId.uuidString)"
            } else if let resolvedSenderName {
                senderKey = "\(item.channel.rawValue):\(resolvedSenderName)"
            } else {
                senderKey = nil
            }
            isRedacted = false
        }

        pruneStaleLowPriority(nowMs: item.enqueuedAtMs)

        if !isRedacted, let senderKey {
            if tryCoalesce(
                senderKey: senderKey,
                channel: item.channel,
                incomingBody: bodyText,
                incomingPriority: item.priority,
                incomingLocaleTag: localeTag,
                canShowNames: context.canShowNames,
                nowMs: item.enqueuedAtMs
            ) {
                return true
            }
        }

        guard makeRoomFor(priority: item.priority) else {
            return false
        }

        sequence += 1
        let candidate = SpokenReadoutQueuedUtterance(
            id: "sr-\(sequence)",
            channel: item.channel,
            priority: item.priority,
            senderKey: senderKey,
            senderName: resolvedSenderName,
            bodyText: bodyText,
            spokenText: spokenText,
            localeTag: localeTag,
            enqueuedAtMs: item.enqueuedAtMs,
            redacted: isRedacted
        )
        insertByPriority(candidate)
        return true
    }

    /// Pops the highest-priority ready utterance if playback is permitted.
    mutating func popNextIfReady(
        nowMs: Int64,
        context: SpokenReadoutContext
    ) -> SpokenReadoutQueuedUtterance? {
        guard activeUtterance == nil, !isMuted, !isSuppressedByDictation else {
            return nil
        }
        guard context.settings.spokenReadoutEnabled else { return nil }
        if context.settings.spokenReadoutHeadsetOnly && !context.isHeadsetConnected {
            return nil
        }
        if context.isVoiceOrRingingActive {
            return nil
        }
        pruneStaleLowPriority(nowMs: nowMs)
        guard !items.isEmpty else { return nil }
        let next = items.removeFirst()
        activeUtterance = next
        return next
    }

    /// Marks the active utterance completed if its `id` matches.
    @discardableResult
    public mutating func completeActive(id: String) -> Bool {
        guard activeUtterance?.id == id else { return false }
        activeUtterance = nil
        return true
    }

    /// Cancels the active utterance so the caller can immediately advance.
    @discardableResult
    public mutating func skipActive() -> Bool {
        guard activeUtterance != nil else { return false }
        activeUtterance = nil
        return true
    }

    /// Sets transient mute state. Muting cancels the active utterance and clears queued items.
    public mutating func setMuted(_ muted: Bool) -> Bool {
        let hadActive = activeUtterance != nil
        isMuted = muted
        if muted {
            activeUtterance = nil
            items.removeAll()
        }
        return hadActive && muted
    }

    /// Updates dictation suppression state. Listening cancels active speech immediately.
    public mutating func setDictationListening(_ listening: Bool) -> Bool {
        let hadActive = activeUtterance != nil
        isSuppressedByDictation = listening
        if listening {
            activeUtterance = nil
        }
        return hadActive && listening
    }

    /// Cancels active playback (leaving pending queue intact or cleared per `clearQueue`).
    public mutating func interruptActive(clearQueue: Bool = false) -> Bool {
        let hadActive = activeUtterance != nil
        activeUtterance = nil
        if clearQueue {
            items.removeAll()
        }
        return hadActive
    }

    public mutating func pruneStaleLowPriority(nowMs: Int64) {
        guard staleLowPriorityAgeMs > 0 else { return }
        items.removeAll { item in
            item.priority == .low && (nowMs - item.enqueuedAtMs) > staleLowPriorityAgeMs
        }
    }

    private mutating func tryCoalesce(
        senderKey: String,
        channel: SpokenReadoutChannel,
        incomingBody: String,
        incomingPriority: SpokenReadoutPriority,
        incomingLocaleTag: String?,
        canShowNames: Bool,
        nowMs: Int64
    ) -> Bool {
        guard coalesceWindowMs > 0 else { return false }
        for index in stride(from: items.count - 1, through: 0, by: -1) {
            let existing = items[index]
            if existing.redacted { continue }
            if existing.senderKey == senderKey,
               existing.channel == channel,
               (nowMs - existing.enqueuedAtMs) <= coalesceWindowMs
            {
                let mergedBody = "\(existing.bodyText). \(incomingBody)"
                let mergedSpoken = SpokenReadoutPolicy.formatSenderBody(
                    senderName: existing.senderName,
                    body: mergedBody,
                    canShowNames: canShowNames,
                    maxChars: maxUtteranceChars
                )
                let mergedPriority = max(existing.priority, incomingPriority)
                let updated = SpokenReadoutQueuedUtterance(
                    id: existing.id,
                    channel: existing.channel,
                    priority: mergedPriority,
                    senderKey: existing.senderKey,
                    senderName: existing.senderName,
                    bodyText: mergedBody,
                    spokenText: mergedSpoken,
                    localeTag: incomingLocaleTag ?? existing.localeTag,
                    enqueuedAtMs: nowMs,
                    redacted: false
                )
                items.remove(at: index)
                insertByPriority(updated)
                return true
            }
        }
        return false
    }

    private mutating func makeRoomFor(priority incomingPriority: SpokenReadoutPriority) -> Bool {
        if items.count < maxQueueDepth { return true }
        if let oldestLow = items.firstIndex(where: { $0.priority == .low }) {
            items.remove(at: oldestLow)
            return true
        }
        guard let lowestPriority = items.map(\.priority).min() else { return false }
        if incomingPriority < lowestPriority {
            return false
        }
        if let dropIndex = items.firstIndex(where: { $0.priority == lowestPriority }) {
            items.remove(at: dropIndex)
            return true
        }
        return false
    }

    private mutating func insertByPriority(_ utterance: SpokenReadoutQueuedUtterance) {
        if let insertIndex = items.firstIndex(where: { $0.priority < utterance.priority }) {
            items.insert(utterance, at: insertIndex)
        } else {
            items.append(utterance)
        }
    }
}
