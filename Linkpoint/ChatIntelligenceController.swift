// Linkpoint for Apple — `@MainActor` `@Observable` coordinator for on-device
// chat catch-up digests, contextual smart replies, bounded 24-thread LRU cache,
// session-epoch cancellation, muted-peer suppression, and per-thread opt-outs.

import Foundation
import Observation

/// Persisted on-device chat intelligence settings backed by `UserDefaults`.
public struct ChatIntelligencePreferences: Equatable, Sendable {
    public static let digestsEnabledKey = "linkpoint.chatIntelligence.digestsEnabled"
    public static let smartRepliesEnabledKey = "linkpoint.chatIntelligence.smartRepliesEnabled"
    public static let tier1EnhancementEnabledKey = "linkpoint.chatIntelligence.tier1EnhancementEnabled"
    public static let unreadThresholdKey = "linkpoint.chatIntelligence.unreadThreshold"
    public static let optedOutThreadKeysKey = "linkpoint.chatIntelligence.optedOutThreadKeys"

    public var digestsEnabled: Bool
    public var smartRepliesEnabled: Bool
    public var tier1EnhancementEnabled: Bool
    public var unreadThreshold: Int
    public var optedOutThreadKeys: Set<String>

    public init(
        digestsEnabled: Bool = true,
        smartRepliesEnabled: Bool = true,
        tier1EnhancementEnabled: Bool = true,
        unreadThreshold: Int = UnreadSliceCapture.defaultUnreadThreshold,
        optedOutThreadKeys: Set<String> = []
    ) {
        self.digestsEnabled = digestsEnabled
        self.smartRepliesEnabled = smartRepliesEnabled
        self.tier1EnhancementEnabled = tier1EnhancementEnabled
        self.unreadThreshold = UnreadSliceCapture.clampedThreshold(unreadThreshold)
        self.optedOutThreadKeys = optedOutThreadKeys
    }

    public static func load(from defaults: UserDefaults = .standard) -> ChatIntelligencePreferences {
        let digestsEnabled = defaults.object(forKey: digestsEnabledKey) as? Bool ?? true
        let smartRepliesEnabled = defaults.object(forKey: smartRepliesEnabledKey) as? Bool ?? true
        let tier1EnhancementEnabled = defaults.object(forKey: tier1EnhancementEnabledKey) as? Bool ?? true
        let rawThreshold = defaults.object(forKey: unreadThresholdKey) as? Int
            ?? UnreadSliceCapture.defaultUnreadThreshold
        let optedOutArray = defaults.stringArray(forKey: optedOutThreadKeysKey) ?? []
        return ChatIntelligencePreferences(
            digestsEnabled: digestsEnabled,
            smartRepliesEnabled: smartRepliesEnabled,
            tier1EnhancementEnabled: tier1EnhancementEnabled,
            unreadThreshold: UnreadSliceCapture.clampedThreshold(rawThreshold),
            optedOutThreadKeys: Set(optedOutArray)
        )
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(digestsEnabled, forKey: Self.digestsEnabledKey)
        defaults.set(smartRepliesEnabled, forKey: Self.smartRepliesEnabledKey)
        defaults.set(tier1EnhancementEnabled, forKey: Self.tier1EnhancementEnabledKey)
        defaults.set(
            UnreadSliceCapture.clampedThreshold(unreadThreshold),
            forKey: Self.unreadThresholdKey
        )
        defaults.set(Array(optedOutThreadKeys).sorted(), forKey: Self.optedOutThreadKeysKey)
    }
}

/// UI-observable state for a thread's collapsible catch-up digest card.
public enum ChatDigestUiState: Equatable, Sendable {
    case loading(unreadCount: Int)
    case ready(digest: ChatDigestResult, unreadCount: Int, expanded: Bool)
}

private final class SendableBoolBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool

    init(_ initial: Bool) {
        self.value = initial
    }

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Bool) {
        lock.lock()
        defer { lock.unlock() }
        value = newValue
    }
}

/// Coordinates on-device catch-up digests and contextual smart replies across
/// IM, Group Chat, Post-Disconnect Retained Chat, and Background Notifications.
@MainActor
@Observable
public final class ChatIntelligenceController {
    public nonisolated static let defaultMaxTrackedThreads = 24
    public nonisolated static let retainedThreadKey = "retained_post_disconnect"

    public private(set) var preferences: ChatIntelligencePreferences
    public private(set) var digestStates: [String: ChatDigestUiState] = [:]
    public private(set) var smartReplies: [String: [String]] = [:]
    public private(set) var capabilityStatus: ChatAiCapabilityStatus = .unavailable
    public private(set) var sessionEpoch: UInt64 = 0

    public let maxTrackedThreads: Int

    @ObservationIgnored private let engine: any ChatIntelligenceEngine
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let tier1Flag: SendableBoolBox
    @ObservationIgnored private let selfDisplayNameProvider: () -> String?
    @ObservationIgnored private var digestOrder: [String] = []
    @ObservationIgnored private var smartReplyOrder: [String] = []
    @ObservationIgnored private var digestTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var smartReplyTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var smartReplySignatures: [String: String] = [:]
    @ObservationIgnored private var capabilityTask: Task<Void, Never>?

    public init(
        engine: (any ChatIntelligenceEngine)? = nil,
        defaults: UserDefaults = .standard,
        maxTrackedThreads: Int = defaultMaxTrackedThreads,
        selfDisplayNameProvider: @escaping () -> String? = { nil }
    ) {
        let loaded = ChatIntelligencePreferences.load(from: defaults)
        self.preferences = loaded
        self.defaults = defaults
        self.maxTrackedThreads = max(1, maxTrackedThreads)
        self.selfDisplayNameProvider = selfDisplayNameProvider
        let flag = SendableBoolBox(loaded.tier1EnhancementEnabled)
        self.tier1Flag = flag
        if let engine {
            self.engine = engine
        } else {
            self.engine = AppleChatIntelligenceEngine(
                tier1EnabledProvider: { flag.get() }
            )
        }
    }

    public nonisolated static func imThreadKey(_ partnerId: UUID) -> String {
        "im_\(partnerId.uuidString.lowercased())"
    }

    public nonisolated static func groupThreadKey(_ groupId: UUID) -> String {
        "group_\(groupId.uuidString.lowercased())"
    }

    // MARK: - Settings & Privacy Controls

    public func isThreadOptedOut(_ threadKey: String) -> Bool {
        preferences.optedOutThreadKeys.contains(threadKey)
    }

    public func setDigestsEnabled(_ enabled: Bool) {
        guard preferences.digestsEnabled != enabled else { return }
        preferences.digestsEnabled = enabled
        preferences.save(to: defaults)
        if !enabled {
            for task in digestTasks.values { task.cancel() }
            digestTasks.removeAll()
            digestStates.removeAll()
            digestOrder.removeAll()
        }
    }

    public func setSmartRepliesEnabled(_ enabled: Bool) {
        guard preferences.smartRepliesEnabled != enabled else { return }
        preferences.smartRepliesEnabled = enabled
        preferences.save(to: defaults)
        if !enabled {
            for task in smartReplyTasks.values { task.cancel() }
            smartReplyTasks.removeAll()
            smartReplies.removeAll()
            smartReplyOrder.removeAll()
            smartReplySignatures.removeAll()
        }
    }

    public func setTier1EnhancementEnabled(_ enabled: Bool) {
        guard preferences.tier1EnhancementEnabled != enabled else { return }
        preferences.tier1EnhancementEnabled = enabled
        tier1Flag.set(enabled)
        preferences.save(to: defaults)
        refreshCapabilityStatus()
    }

    public func setUnreadThreshold(_ threshold: Int) {
        let clamped = UnreadSliceCapture.clampedThreshold(threshold)
        guard preferences.unreadThreshold != clamped else { return }
        preferences.unreadThreshold = clamped
        preferences.save(to: defaults)
    }

    public func setThreadOptOut(threadKey: String, optedOut: Bool) {
        if optedOut {
            preferences.optedOutThreadKeys.insert(threadKey)
            cancelThreadJobs(threadKey: threadKey, clearState: true)
        } else {
            preferences.optedOutThreadKeys.remove(threadKey)
        }
        preferences.save(to: defaults)
    }

    public func clearAllOptedOutThreads() {
        guard !preferences.optedOutThreadKeys.isEmpty else { return }
        preferences.optedOutThreadKeys.removeAll()
        preferences.save(to: defaults)
    }

    public func clearCache() {
        for task in digestTasks.values { task.cancel() }
        for task in smartReplyTasks.values { task.cancel() }
        digestTasks.removeAll()
        smartReplyTasks.removeAll()
        digestStates.removeAll()
        smartReplies.removeAll()
        digestOrder.removeAll()
        smartReplyOrder.removeAll()
        smartReplySignatures.removeAll()
        engine.clearCache()
    }

    // MARK: - Capability Probe

    public func refreshCapabilityStatus() {
        capabilityTask?.cancel()
        if !preferences.tier1EnhancementEnabled {
            capabilityStatus = .disabledBySetting
            return
        }
        let capturedEpoch = sessionEpoch
        let engineRef = engine
        capabilityTask = Task { [weak self] in
            let status = await engineRef.checkSummarizerCapability()
            guard !Task.isCancelled, let self, self.sessionEpoch == capturedEpoch else { return }
            self.capabilityStatus = status
        }
    }

    // MARK: - Unread Capture & Summarization

    /// Captures the unread slice of `messages` BEFORE the caller clears unread state,
    /// and launches background on-device summarization when the burst meets the threshold.
    @discardableResult
    public func captureAndSummarizeUnread(
        threadKey: String,
        threadTitle: String,
        messages: [ChatDigestMessage],
        unreadCount: Int
    ) -> Bool {
        guard preferences.digestsEnabled else { return false }
        let isOptedOut = isThreadOptedOut(threadKey)
        guard let snapshot = UnreadSliceCapture.captureUnreadSlice(
            threadKey: threadKey,
            messages: messages,
            unreadCount: unreadCount,
            threshold: preferences.unreadThreshold,
            isOptedOut: isOptedOut
        ) else {
            return false
        }
        launchDigest(
            threadKey: threadKey,
            threadTitle: threadTitle,
            messages: snapshot.messages,
            unreadCount: snapshot.unreadCount,
            defaultExpanded: true
        )
        return true
    }

    /// Generates an on-device catch-up digest for a retained post-disconnect thread
    /// when it meets or exceeds `minMessages` (defaulting to the configured threshold).
    @discardableResult
    public func summarizeRetainedThread(
        threadKey: String = retainedThreadKey,
        threadTitle: String,
        messages: [ChatDigestMessage],
        minMessages: Int? = nil
    ) -> Bool {
        guard preferences.digestsEnabled, !isThreadOptedOut(threadKey) else { return false }
        let minimumMessages = UnreadSliceCapture.clampedThreshold(minMessages ?? preferences.unreadThreshold)
        let clean = messages.filter {
            !$0.isSystem && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard clean.count >= minimumMessages else { return false }

        if case .ready(let existing, _, _) = digestStates[threadKey],
           existing.messageCount == min(clean.count, UnreadSliceCapture.maxCapturedMessages) {
            return true
        }

        launchDigest(
            threadKey: threadKey,
            threadTitle: threadTitle,
            messages: Array(clean.suffix(UnreadSliceCapture.maxCapturedMessages)),
            unreadCount: clean.count,
            defaultExpanded: true
        )
        return true
    }

    public func toggleDigestExpanded(threadKey: String) {
        guard case .ready(let digest, let unreadCount, let expanded) = digestStates[threadKey] else {
            return
        }
        putBoundedDigestState(
            threadKey: threadKey,
            state: .ready(digest: digest, unreadCount: unreadCount, expanded: !expanded)
        )
    }

    public func dismissDigest(threadKey: String) {
        digestTasks.removeValue(forKey: threadKey)?.cancel()
        digestStates.removeValue(forKey: threadKey)
        digestOrder.removeAll { $0 == threadKey }
    }

    // MARK: - Smart Replies

    /// Requests up to 3 contextual smart-reply chips for `threadKey`.
    /// Suppresses chips on muted peers, opted-out threads, disabled setting,
    /// system-only turns, or when the latest non-system message is outgoing.
    public func requestSmartReplies(
        threadKey: String,
        recentMessages: [ChatDigestMessage],
        isPeerMuted: Bool = false
    ) {
        guard preferences.smartRepliesEnabled, !isPeerMuted, !isThreadOptedOut(threadKey) else {
            clearSmartReplies(for: threadKey)
            return
        }
        let nonSystem = recentMessages.filter {
            !$0.isSystem && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard let latest = nonSystem.last, !latest.isOutgoing else {
            clearSmartReplies(for: threadKey)
            return
        }

        let signature = "\(latest.id):\(latest.timestampMs):\(latest.text)"
        if smartReplySignatures[threadKey] == signature,
           let existing = smartReplies[threadKey],
           !existing.isEmpty {
            touchOrder(&smartReplyOrder, key: threadKey)
            return
        }

        smartReplySignatures[threadKey] = signature
        let capturedEpoch = sessionEpoch
        let selfName = selfDisplayNameProvider()
        let window = Array(nonSystem.suffix(10))
        let engineRef = engine

        smartReplyTasks.removeValue(forKey: threadKey)?.cancel()
        smartReplyTasks[threadKey] = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                await engineRef.suggestReplies(
                    recentMessages: window,
                    selfDisplayName: selfName,
                    maxSuggestions: ChatIntelligenceDefaults.defaultMaxSuggestions
                )
            }.value

            guard !Task.isCancelled, let self, self.sessionEpoch == capturedEpoch else { return }
            guard !self.isThreadOptedOut(threadKey), self.preferences.smartRepliesEnabled else {
                self.clearSmartReplies(for: threadKey)
                return
            }
            self.putBoundedSmartReplies(threadKey: threadKey, suggestions: result.suggestions)
            self.smartReplyTasks.removeValue(forKey: threadKey)
        }
    }

    /// Synchronously computes up to 3 contextual smart-reply choices for background
    /// notification actions without blocking the notification posting path.
    public func buildNotificationSmartReplies(
        threadKey: String,
        recentMessages: [ChatDigestMessage],
        isPeerMuted: Bool = false
    ) -> [String] {
        guard preferences.smartRepliesEnabled, !isPeerMuted, !isThreadOptedOut(threadKey) else {
            return []
        }
        return SecondLifeSmartReplyRanker.rank(
            recentMessages: recentMessages,
            tier1Suggestions: [],
            selfDisplayName: selfDisplayNameProvider(),
            maxSuggestions: ChatIntelligenceDefaults.defaultMaxSuggestions,
            isPeerMuted: isPeerMuted,
            isOptedOut: false
        )
    }

    /// Synchronously formats a compact burst catch-up line for background notifications.
    public func buildNotificationCatchUpLine(
        threadKey: String,
        messages: [ChatDigestMessage],
        totalUnreadCount: Int
    ) -> String? {
        guard preferences.digestsEnabled, !isThreadOptedOut(threadKey) else { return nil }
        let line = ExtractiveChatDigestEngine.formatNotificationCatchUpLine(
            messages: messages,
            totalUnreadCount: totalUnreadCount,
            selfDisplayName: selfDisplayNameProvider()
        )
        return line.isEmpty ? nil : line
    }

    // MARK: - Cancellation & Lifecycle

    /// Cancels in-flight digest and smart-reply tasks for `threadKey` when switching
    /// threads or opting out.
    public func cancelThreadJobs(threadKey: String, clearState: Bool = false) {
        digestTasks.removeValue(forKey: threadKey)?.cancel()
        smartReplyTasks.removeValue(forKey: threadKey)?.cancel()
        if clearState {
            digestStates.removeValue(forKey: threadKey)
            digestOrder.removeAll { $0 == threadKey }
            smartReplies.removeValue(forKey: threadKey)
            smartReplyOrder.removeAll { $0 == threadKey }
            smartReplySignatures.removeValue(forKey: threadKey)
        } else {
            if case .loading = digestStates[threadKey] {
                digestStates.removeValue(forKey: threadKey)
                digestOrder.removeAll { $0 == threadKey }
            }
            if smartReplies[threadKey]?.isEmpty ?? true {
                smartReplySignatures.removeValue(forKey: threadKey)
            }
        }
    }

    /// Cancels all in-flight work, clears transient caches, and increments `sessionEpoch`
    /// on logout or session reset so stale async completions can never land.
    public func resetSessionState() {
        sessionEpoch &+= 1
        capabilityTask?.cancel()
        capabilityTask = nil
        clearCache()
    }

    // MARK: - Private Helpers

    private func launchDigest(
        threadKey: String,
        threadTitle: String,
        messages: [ChatDigestMessage],
        unreadCount: Int,
        defaultExpanded: Bool
    ) {
        let capturedEpoch = sessionEpoch
        let selfName = selfDisplayNameProvider()
        let engineRef = engine
        let request = ChatDigestRequest(
            threadKey: threadKey,
            threadTitle: threadTitle,
            messages: messages,
            selfDisplayName: selfName
        )

        digestTasks.removeValue(forKey: threadKey)?.cancel()
        putBoundedDigestState(threadKey: threadKey, state: .loading(unreadCount: unreadCount))

        digestTasks[threadKey] = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                await engineRef.buildDigest(request)
            }.value

            guard !Task.isCancelled, let self, self.sessionEpoch == capturedEpoch else { return }
            guard !self.isThreadOptedOut(threadKey), self.preferences.digestsEnabled else {
                self.dismissDigest(threadKey: threadKey)
                return
            }
            if !result.bullets.isEmpty {
                self.putBoundedDigestState(
                    threadKey: threadKey,
                    state: .ready(
                        digest: result,
                        unreadCount: unreadCount,
                        expanded: defaultExpanded
                    )
                )
            } else {
                self.digestStates.removeValue(forKey: threadKey)
                self.digestOrder.removeAll { $0 == threadKey }
            }
            self.digestTasks.removeValue(forKey: threadKey)
        }
    }

    private func clearSmartReplies(for threadKey: String) {
        smartReplyTasks.removeValue(forKey: threadKey)?.cancel()
        smartReplies.removeValue(forKey: threadKey)
        smartReplyOrder.removeAll { $0 == threadKey }
        smartReplySignatures.removeValue(forKey: threadKey)
    }

    private func touchOrder(_ order: inout [String], key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    private func putBoundedDigestState(threadKey: String, state: ChatDigestUiState) {
        digestStates[threadKey] = state
        touchOrder(&digestOrder, key: threadKey)
        while digestOrder.count > maxTrackedThreads {
            let evicted = digestOrder.removeFirst()
            digestStates.removeValue(forKey: evicted)
            digestTasks.removeValue(forKey: evicted)?.cancel()
        }
    }

    private func putBoundedSmartReplies(threadKey: String, suggestions: [String]) {
        guard !suggestions.isEmpty else {
            smartReplies.removeValue(forKey: threadKey)
            smartReplyOrder.removeAll { $0 == threadKey }
            return
        }
        smartReplies[threadKey] = suggestions
        touchOrder(&smartReplyOrder, key: threadKey)
        while smartReplyOrder.count > maxTrackedThreads {
            let evicted = smartReplyOrder.removeFirst()
            smartReplies.removeValue(forKey: evicted)
            smartReplySignatures.removeValue(forKey: evicted)
            smartReplyTasks.removeValue(forKey: evicted)?.cancel()
        }
    }
}
