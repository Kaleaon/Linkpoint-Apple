// SharedChatComponents.swift — reusable SwiftUI chat transcript and
// message composer views shared across GroupChatView, MessagesView,
// and DetachedConversationSheet.
//
// Pure SwiftUI + Foundation (no UIKit or SessionBridge imports) so both
// LinkpointCore (SwiftPM macOS unit tests) and Linkpoint.app (Xcode iOS)
// compile these components directly.

import Foundation
import SwiftUI
#if canImport(Translation)
    import Translation
#endif

// Session 1744: Press reading measure caller (Android
// b604bd00). SemanticLookPrimitivesPolicy.contentColumn
// carried the 520 pt Press measure since cycle 544, but
// no chat surface consumed it, so Press transcripts and
// composers ran full width on iPad. This modifier is
// the single caller: packs without a measure stay
// full width, Press caps and centres at 520 pt (inert
// on iPhone widths, where 520 exceeds the screen).
struct ChatReadingMeasureModifier: ViewModifier {
    @Environment(\.linkpointTheme) private var theme

    func body(content: Content) -> some View {
        let column = SemanticLookPrimitivesPolicy
            .contentColumn(
                look: theme.layout.semanticLook
            )
        if let maximumWidth = column.maximumWidth {
            content
                .frame(maxWidth: CGFloat(maximumWidth))
                .frame(maxWidth: .infinity,
                       alignment: .center)
        } else {
            content.frame(maxWidth: .infinity)
        }
    }
}

extension View {
    func chatReadingMeasure() -> some View {
        modifier(ChatReadingMeasureModifier())
    }
}

// MARK: - Shared chat transcript

/// Reusable chat transcript view for both 1-on-1 IM (`ImChatEntry`) and
/// group chat (`GroupChatEntry`).
///
/// Renders plain sender + timestamp + message rows with mention
/// highlighting, polite VoiceOver mention announcements
/// (`.linkpointPoliteStatus`), explicit `.linkpointFont(_:)` typography,
/// optional sender profile tap targets (44 pt minimum height), and
/// reduce-motion-aware `ScrollViewReader` auto-scroll on appear and on
/// new incoming or outgoing messages.
/// Shared keyword-match rendering (session 1515,
/// extracted from the IM/group transcript so the
/// local-chat row renders matches identically):
/// style colour mapping plus bold/coloured/tinted
/// matched runs over link-formatted text. Span
/// offsets are UTF-16 into the raw text; when link
/// formatting relabelled the display text the
/// offsets no longer line up, so inline spans are
/// skipped and badge + row tint still mark the
/// match (Android likewise never highlights inside
/// link text).
enum KeywordChatHighlightRendering {
    static func color(
        for style: KeywordHighlightStyle,
        theme: LinkpointTheme = .default,
        colourblindPreset: AccessibilityColourblindPreset = .off,
        highContrast: Bool = false
    ) -> Color {
        switch style {
        case .amber:
            return theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .primary:
            return theme.scheme.primary.color
        case .tertiary:
            return theme.scheme.tertiary.color
        case .error:
            return theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast)
        }
    }

    static func highlighted(
        _ attributed: AttributedString,
        spans: [KeywordMatchSpan],
        rawText: String,
        color: Color
    ) -> AttributedString {
        guard !spans.isEmpty,
              String(attributed.characters) == rawText
        else { return attributed }
        var result = attributed
        for span in spans {
            let lower = String.Index(
                utf16Offset: span.start, in: rawText
            )
            let upper = String.Index(
                utf16Offset: span.end, in: rawText
            )
            guard
                let aLower = AttributedString.Index(
                    lower, within: result
                ),
                let aUpper = AttributedString.Index(
                    upper, within: result
                ),
                aLower < aUpper
            else { continue }
            result[aLower ..< aUpper].font = .body.bold()
            result[aLower ..< aUpper].foregroundColor = color
            result[aLower ..< aUpper].backgroundColor =
                color.opacity(0.18)
        }
        return result
    }
}

/// Non-colour match indicator (sessions 1514-1515),
/// mirroring Android `KeywordAlertBadge`: bell +
/// label, so a match is perceivable without hue
/// alone. Label localized session 1516.
struct KeywordAlertBadgeView: View {
    let style: KeywordHighlightStyle
    let identifier: String

    var body: some View {
        let color = KeywordChatHighlightRendering
            .color(for: style)
        HStack(spacing: 4) {
            Image(systemName: "bell.fill")
                .linkpointFont(.caption)
                .accessibilityHidden(true)
            Text(L10n.Shell.Sound.keywordBadge.key)
                .linkpointFont(.caption)
                .fontWeight(.semibold)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color.opacity(0.2))
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke(color.opacity(0.6))
        )
        .accessibilityLabel(
            L10n.Shell.Sound.keywordBadgeAccessibility.key
        )
        .accessibilityIdentifier(identifier)
    }
}

struct ChatTranscriptView<Entry: ChatTranscriptLine>: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceMotion) private var linkpointReduceMotion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    let lines: [Entry]
    let emptyMessage: String
    var transcriptAccessibilityIdentifier: String?
    var fallbackSenderName: String?
    var onOpenProfile: ((Entry) -> Void)?
    var linkLabelProvider: ((InlineChatLinkSpan) -> String?)?
    var isLinkLoadingProvider: ((InlineChatLinkSpan) -> Bool)?
    var onPrepareLinks: (([InlineChatLinkSpan]) -> Void)?
    var onTapLink: ((InlineChatLinkSpan, Entry) -> Void)?
    /// G-695-1: when set, the visible transcript owns a
    /// coalesced polite announcer bound to this identity
    /// (IM partner / group). Nil keeps the transcript
    /// silent, as before.
    var announcerIdentity: ConversationAnnouncerIdentity?
    /// `@shownames=n` / `@shownametags=n` (session 1483):
    /// anonymise other residents in IM/group transcripts.
    /// Threaded as a value by hosts that own the restriction
    /// store, so this shared component stays store-free.
    /// IM/group entries carry no object-sender flag, so
    /// every incoming sender is anonymised while held;
    /// outgoing lines keep the signed-in name.
    var hideResidentNames: Bool = false
    /// Keyword alerts (session 1514): matcher, scope
    /// and style threaded as values by hosts that own
    /// `VoiceStore`, so this shared component stays
    /// store-free (the `hideResidentNames` pattern).
    /// Nil matcher/scope renders exactly as before.
    var keywordMatcher: KeywordAlertMatcher?
    var keywordScope: KeywordAlertScope?
    var keywordHighlightStyle: KeywordHighlightStyle = .amber
    var searchQuery: String = ""
    var isSearchOpen: Bool = false
    var activeSearchMatch: TranscriptSearchMatch?
    var searchNavigationRevision: Int = 0
    /// On-device Apple Translation toggle threaded as a value by hosts
    /// that own `SocialChatStore`, keeping this shared component
    /// store-free (matching `hideResidentNames` and `keywordMatcher`).
    var translateIncoming: Bool = false
    /// Optional prefix for translation accessibility identifiers
    /// (e.g., `"im_chat"` -> `"im_chat_inline_translation"`).
    var translationAccessibilityIdentifierPrefix: String?

    @State private var coalescer = ChatAnnouncementCoalescer()
    @State private var announceTask: Task<Void, Never>?
    @State private var announcerLifecycle =
        ConversationAnnouncerLifecycle()

    /// Returns `fromName` when non-empty, otherwise falls back to `fallback`.
    static func resolvedSenderName(_ fromName: String, fallback: String?) -> String {
        if !fromName.isEmpty {
            return fromName
        }
        if let fallback, !fallback.isEmpty {
            return fallback
        }
        return fromName
    }

    /// Sender name as it may be displayed/announced under
    /// `@shownames=n`: incoming senders become "Resident"
    /// (the fallback is never consulted while held, since
    /// hosts pass the partner's real name as fallback);
    /// outgoing lines keep their name.
    static func displaySenderName(
        fromName: String,
        outgoing: Bool,
        fallback: String?,
        hideResidentNames: Bool
    ) -> String {
        if hideResidentNames, !outgoing {
            return "Resident"
        }
        return resolvedSenderName(fromName, fallback: fallback)
    }

    /// Returns true when on-device translation should render for a
    /// transcript row: translation is enabled, the line is incoming,
    /// and the message body is non-empty.
    static func shouldRenderTranslation(
        translateIncoming: Bool,
        outgoing: Bool,
        text: String
    ) -> Bool {
        translateIncoming
            && !outgoing
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Resolves the accessibility identifier for a translation view
    /// using an optional surface prefix.
    static func translationAccessibilityIdentifier(
        prefix: String?,
        suffix: String
    ) -> String {
        if let prefix, !prefix.isEmpty {
            return "\(prefix)_\(suffix)"
        }
        return "chat_\(suffix)"
    }

    private func displaySenderName(for line: Entry) -> String {
        Self.displaySenderName(
            fromName: line.fromName,
            outgoing: line.outgoing,
            fallback: fallbackSenderName,
            hideResidentNames: hideResidentNames
        )
    }

    /// Announcer entries with sender names gated the same
    /// way, so VoiceOver never speaks a hidden name.
    private var accessibleEntries: [AccessibleChatEntry] {
        lines.map { line in
            let entry = line.accessibleEntry
            guard hideResidentNames, !entry.outgoing else {
                return entry
            }
            return AccessibleChatEntry(
                id: entry.id,
                kind: entry.kind,
                fromName: "Resident",
                fromId: entry.fromId,
                text: entry.text,
                outgoing: entry.outgoing,
                chatType: entry.chatType
            )
        }
    }

    private var activeSearchQuery: String {
        isSearchOpen ? searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    private var searchHighlightColors: TranscriptSearchHighlightColors {
        TranscriptSearchEngine.highlightColors(for: theme.scheme)
    }

    var body: some View {
        ScrollViewReader { proxy in
            transcriptScrollView
                .onAppear {
                    bindAnnouncer()
                    if !isSearchOpen, let last = lines.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                .onDisappear {
                    stopAnnouncer()
                }
                .onChange(of: announcerIdentity) { _, _ in
                    bindAnnouncer()
                }
                .onChange(of: lines.last?.id) { _, lastId in
                    ingestAndScheduleAnnouncement()
                    guard !isSearchOpen, let lastId else { return }
                    AccessibilityMotion.withMotionSafeAnimation(
                        inApp: linkpointReduceMotion,
                        system: systemReduceMotion
                    ) {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
                .onChange(of: isSearchOpen) { wasOpen, nowOpen in
                    guard wasOpen, !nowOpen, let lastId = lines.last?.id else { return }
                    AccessibilityMotion.withMotionSafeAnimation(
                        inApp: linkpointReduceMotion,
                        system: systemReduceMotion
                    ) {
                        proxy.scrollTo(lastId, anchor: .bottom)
                    }
                }
                .onChange(of: searchNavigationRevision) { _, _ in
                    guard isSearchOpen, let match = activeSearchMatch else { return }
                    AccessibilityMotion.withMotionSafeAnimation(
                        inApp: linkpointReduceMotion,
                        system: systemReduceMotion
                    ) {
                        proxy.scrollTo(match.messageId, anchor: .center)
                    }
                }
        }
    }

    /// Bind (or rebind) the announcer to the visible
    /// conversation, mirroring the local-chat host:
    /// start/replace drops any stale burst and
    /// re-baselines scrollback silently; keep preserves
    /// the pending burst.
    private func bindAnnouncer() {
        switch announcerLifecycle.select(announcerIdentity) {
        case .start, .replace:
            announceTask?.cancel()
            announceTask = nil
            coalescer.reset()
        case .keep, .stop:
            break
        }
        guard announcerIdentity != nil else { return }
        _ = coalescer.ingest(accessibleEntries)
    }

    /// No announcer outlives the visible transcript: the
    /// pending burst is dropped, never announced into
    /// the next conversation.
    private func stopAnnouncer() {
        announceTask?.cancel()
        announceTask = nil
        if case .stop = announcerLifecycle.sessionEnded() {
            coalescer.reset()
        }
    }

    @MainActor
    private func ingestAndScheduleAnnouncement() {
        guard announcerIdentity != nil else { return }
        coalescer.ingestAndSchedulePoliteAnnouncement(
            accessibleEntries,
            announceTask: &announceTask
        )
    }

    @ViewBuilder
    private var transcriptScrollView: some View {
        let scrollView = ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if lines.isEmpty {
                    Text(emptyMessage)
                        .linkpointFont(.body)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(lines) { line in
                        let links = InlineChatLinkParser.parse(line.text)
                        let keywordSpans =
                            KeywordChatHighlightPolicy.spans(
                                matcher: keywordMatcher,
                                scope: keywordScope,
                                text: line.text,
                                outgoing: line.outgoing
                            )
                        let keywordMatched = !keywordSpans.isEmpty
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                senderHeader(for: line)
                                Text(
                                    Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000),
                                    format: .dateTime.hour().minute()
                                )
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Text(
                                TranscriptSearchEngine.highlighted(
                                    Self.keywordHighlighted(
                                        ChatInlineLinkFormatting
                                            .attributedMessage(
                                                line.text,
                                                spans: links,
                                                resolveLabel: { span in
                                                    SharedLinkListView
                                                        .displayLabel(
                                                            for: span,
                                                            resolvedName: linkLabelProvider?(
                                                                span
                                                            ),
                                                            isLoading: isLinkLoadingProvider?(
                                                                span
                                                            ) ?? false
                                                        )
                                                }
                                            ),
                                        spans: keywordSpans,
                                        rawText: line.text,
                                        color: keywordHighlightColor
                                    ),
                                    rawText: line.text,
                                    query: activeSearchQuery,
                                    activeOccurrenceIndex: TranscriptSearchEngine.activeOccurrenceIndex(
                                        activeMatch: activeSearchMatch,
                                        messageId: line.id,
                                        field: .body
                                    ),
                                    colors: searchHighlightColors
                                )
                            )
                            .linkpointFont(.body)
                            .fontWeight(line.isMention ? .bold : .regular)
                            .padding(6)
                            .background(
                                line.isMention
                                    ? Color.accentColor.opacity(0.15)
                                    : keywordMatched
                                    ? keywordHighlightColor
                                    .opacity(0.12)
                                    : Color.clear
                            )
                            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                            .environment(\.openURL, OpenURLAction { url in
                                guard let index = InlineChatLinkParser.spanIndex(forInternalLinkURL: url),
                                      links.indices.contains(index),
                                      let onTapLink
                                else {
                                    return .handled
                                }
                                onTapLink(links[index], line)
                                return .handled
                            })
                            #if canImport(Translation)
                                if Self.shouldRenderTranslation(
                                    translateIncoming: translateIncoming,
                                    outgoing: line.outgoing,
                                    text: line.text
                                ) {
                                    if #available(iOS 18.0, macOS 15.0, visionOS 2.0, *) {
                                        InlineChatTranslationView(
                                            sourceText: line.text,
                                            targetLanguage: locale.language,
                                            accessibilityIdentifier: Self.translationAccessibilityIdentifier(
                                                prefix: translationAccessibilityIdentifierPrefix,
                                                suffix: "inline_translation"
                                            )
                                        )
                                    } else if #available(iOS 17.4, macOS 14.4, visionOS 2.0, *) {
                                        SheetChatTranslationButton(
                                            sourceText: line.text,
                                            accessibilityIdentifier: Self.translationAccessibilityIdentifier(
                                                prefix: translationAccessibilityIdentifierPrefix,
                                                suffix: "translate_sheet_button"
                                            )
                                        )
                                    }
                                }
                            #endif
                            if line.isMention {
                                mentionBadge(for: line)
                            }
                            if keywordMatched {
                                keywordBadge(for: line)
                            }
                            if let onTapLink, !links.isEmpty {
                                SharedLinkListView(
                                    links: links,
                                    labelProvider: linkLabelProvider,
                                    isLoadingProvider: isLinkLoadingProvider,
                                    onTapLink: { span in onTapLink(span, line) }
                                )
                            }
                        }
                        .id(line.id)
                        .padding(.horizontal, 12)
                        .onAppear {
                            if !links.isEmpty {
                                onPrepareLinks?(links)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 6)
        }

        if let transcriptAccessibilityIdentifier {
            scrollView.chatReadingMeasure()
                .accessibilityIdentifier(transcriptAccessibilityIdentifier)
        } else {
            scrollView.chatReadingMeasure()
        }
    }

    @ViewBuilder
    private func senderHeader(for line: Entry) -> some View {
        let senderName = displaySenderName(for: line)
        let senderAttributed = TranscriptSearchEngine.highlightedPlainText(
            senderName,
            query: activeSearchQuery,
            activeOccurrenceIndex: TranscriptSearchEngine.activeOccurrenceIndex(
                activeMatch: activeSearchMatch,
                messageId: line.id,
                field: .sender
            ),
            colors: searchHighlightColors
        )
        let senderText = Text(senderAttributed)
            .linkpointFont(.subheadline)
            .fontWeight(.bold)
            .foregroundStyle(line.outgoing || line.isMention ? Color.accentColor : Color.secondary)

        if let onOpenProfile {
            Button {
                onOpenProfile(line)
            } label: {
                senderText
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Shell.Ui.openProfileFor.formatted(in: locale, ["v1": "\(senderName)"]))
        } else {
            senderText
        }
    }

    /// Style accent for matched spans, badge and row
    /// tint (session 1514); same mapping as the
    /// settings preview in `SoundSettingsView`.
    private var keywordHighlightColor: Color {
        KeywordChatHighlightRendering.color(
            for: keywordHighlightStyle
        )
    }

    /// Bold, coloured, tinted matched runs over the
    /// link-formatted text (session 1514), mirroring
    /// Android's keyword `SpanStyle`. Span offsets
    /// are UTF-16 into the raw text; when link
    /// formatting relabelled the display text the
    /// offsets no longer line up, so inline spans
    /// are skipped and the badge + row tint still
    /// mark the match (Android likewise never
    /// highlights inside link text).
    static func keywordHighlighted(
        _ attributed: AttributedString,
        spans: [KeywordMatchSpan],
        rawText: String,
        color: Color
    ) -> AttributedString {
        KeywordChatHighlightRendering.highlighted(
            attributed,
            spans: spans,
            rawText: rawText,
            color: color
        )
    }

    /// Non-colour match indicator (session 1514),
    /// mirroring Android `KeywordAlertBadge`: bell +
    /// label, so a match is perceivable without hue
    /// alone. Verbatim label pending catalog keys,
    /// like the settings section.
    private func keywordBadge(for line: Entry) -> some View {
        KeywordAlertBadgeView(
            style: keywordHighlightStyle,
            identifier: "chat_keyword_alert_badge_\(line.id)"
        )
    }

    @ViewBuilder
    private func mentionBadge(for line: Entry) -> some View {
        let senderName = displaySenderName(for: line)
        let badgeText = Text(AppLocalization.string("chat.mentioned_you", locale: locale, placeholders: ["name": senderName]))
            .linkpointFont(.caption)
            .fontWeight(.bold)
            .foregroundStyle(Color.accentColor)

        if let onOpenProfile {
            Button {
                onOpenProfile(line)
            } label: {
                badgeText
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Shell.Ui.mentionedYouTapToOpenProfile.formatted(in: locale, ["v1": "\(senderName)"]))
            .linkpointPoliteStatus("\(senderName) mentioned you")
        } else {
            badgeText
                .accessibilityLabel(L10n.Shell.Ui.mentionedYou.formatted(in: locale, ["v1": "\(senderName)"]))
                .linkpointPoliteStatus("\(senderName) mentioned you")
        }
    }
}

// MARK: - Outgoing IM typing debounce controller

/// Pure-Swift debounced state machine for outgoing 1-on-1 IM typing status
/// (`IM_TYPING_START` / `IM_TYPING_STOP`).
///
/// Emits `true` when non-whitespace text is entered, resets a debounced idle
/// stop timer on each keystroke, and emits `false` on idle timeout, empty
/// draft, send, or view disappear without duplicate transitions.
@MainActor
public final class OutgoingTypingController {
    public nonisolated static let defaultIdleTimeoutMs: Int64 = 5_000

    public typealias TimerCanceller = @MainActor () -> Void
    public typealias TimerScheduler = @MainActor (_ delayMs: Int64, _ action: @escaping @MainActor () -> Void) -> TimerCanceller

    public private(set) var isTyping: Bool = false

    private let idleTimeoutMs: Int64
    private let timerScheduler: TimerScheduler
    private let onTypingStateChanged: (Bool) -> Void
    private var idleCanceller: TimerCanceller?

    public init(
        idleTimeoutMs: Int64 = OutgoingTypingController.defaultIdleTimeoutMs,
        timerScheduler: @escaping TimerScheduler = NotificationPresentationCoordinator.defaultTimerScheduler,
        onTypingStateChanged: @escaping (Bool) -> Void
    ) {
        self.idleTimeoutMs = idleTimeoutMs
        self.timerScheduler = timerScheduler
        self.onTypingStateChanged = onTypingStateChanged
    }

    public func onDraftChanged(_ draft: String) {
        let hasContent = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasContent else {
            stopTyping()
            return
        }
        if !isTyping {
            isTyping = true
            onTypingStateChanged(true)
        }
        scheduleIdleStop()
    }

    public func stopTyping() {
        cancelIdleTimer()
        guard isTyping else { return }
        isTyping = false
        onTypingStateChanged(false)
    }

    private func scheduleIdleStop() {
        cancelIdleTimer()
        idleCanceller = timerScheduler(idleTimeoutMs) { [weak self] in
            self?.handleIdleTimeout()
        }
    }

    private func handleIdleTimeout() {
        idleCanceller = nil
        guard isTyping else { return }
        isTyping = false
        onTypingStateChanged(false)
    }

    private func cancelIdleTimer() {
        if let cancel = idleCanceller {
            idleCanceller = nil
            cancel()
        }
    }
}

// MARK: - Shared chat message composer

/// Reusable message composer shared by group chat, inline IM threads, and
/// detached IM sheets.
///
/// Decoupled from `SessionBridge` and domain stores via `onSend` and an
/// optional `mentionCandidatesProvider` closure. Enforces a whitespace-only
/// send guard, retains unsent drafts on failure with a retryable
/// `ActionErrorBanner`, optionally emits debounced 1-on-1 typing state via
/// `onTypingStateChanged`, and preserves 44 pt text field / 48 pt Send button
/// minimum touch targets.
struct ChatMessageComposerView: View {
    @Environment(\.locale) private var locale
    @Environment(ChatAutoReplaceStore.self) private var injectedAutoReplaceStore: ChatAutoReplaceStore?
    let hint: String
    var failureMessage: String = "Could not send message. Check your connection and try again."
    /// Live restriction notice (session 1477, `@sendim=n`):
    /// shown above the composer before any send attempt and
    /// used as the failure message when a send is refused,
    /// so a blocked IM never reads as a connection failure.
    /// Nil (the default) leaves group/local composers as-is.
    var blockedNotice: String?
    var mentionCandidatesProvider: ((String) -> [String])?
    var textFieldAccessibilityIdentifier: String?
    var sendButtonAccessibilityIdentifier: String?
    /// Optional outgoing typing state callback for 1-on-1 IM composers only.
    /// Leave `nil` for group chat and local chat composers.
    var onTypingStateChanged: ((Bool) -> Void)?
    let onSend: (String) -> Bool

    @State private var text = ""
    @State private var history = ChatInputHistoryBuffer()
    @State private var recalledText: String?
    @State private var errorFeedback = ActionErrorFeedbackState()
    @State private var typingController: OutgoingTypingController?
    @State private var autoReplaceController = ChatAutoReplaceController()

    private var autoReplaceStore: ChatAutoReplaceStore {
        injectedAutoReplaceStore ?? .shared
    }

    /// Pure send guard: rejects empty or whitespace/newline-only drafts.
    static func canSend(_ draft: String) -> Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Failure wording for a refused send: the live
    /// restriction notice wins over the connection fallback
    /// whenever one stands (session 1477).
    static func resolvedFailureMessage(
        blockedNotice: String?,
        fallback: String
    ) -> String {
        blockedNotice ?? fallback
    }

    private var mentionCandidates: [String] {
        mentionCandidatesProvider?(text) ?? []
    }

    var body: some View {
        VStack(spacing: 4) {
            if let blockedNotice {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(verbatim: blockedNotice)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .accessibilityIdentifier("im_send_blocked_notice")
            }
            if let currentError = errorFeedback.currentError {
                ActionErrorBanner(
                    message: currentError.message,
                    retryLabel: currentError.retryLabel,
                    onRetry: errorFeedback.canRetry ? { errorFeedback.retry() } : nil,
                    onDismiss: { errorFeedback.dismiss() }
                )
            }
            if !mentionCandidates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mentionCandidates, id: \.self) { name in
                            Button("@\(name)") {
                                text = MentionCompletion.completed(text: text, fullName: name)
                                autoReplaceController.syncExternalText(text)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .frame(minHeight: 44)
                            .accessibilityLabel(L10n.Shell.Ui.mention.formatted(in: locale, ["v1": "\(name)"]))
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
            #if !SWIFT_PACKAGE
                if let edit = autoReplaceController.pendingUndo {
                    ChatAutoReplaceUndoBanner(edit: edit) {
                        if let restored = autoReplaceController.undo() {
                            text = restored
                        }
                    }
                }
            #endif
            if ChatComposerAssistPolicy.showsHistoryStrip(
                isRecalling: history.isRecalling
            ) {
                HStack(spacing: 8) {
                    Text(verbatim: L10n.Shell.Chat.historyRecalling.localized(in: locale))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        recallPrevious()
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(!history.canRecallPrevious)
                    .accessibilityIdentifier("chat_history_recall_prev")
                    .accessibilityLabel(L10n.Shell.Chat.historyPreviousA11y.key)
                    Button {
                        recallNext()
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(!history.canRecallNext)
                    .accessibilityIdentifier("chat_history_recall_next")
                    .accessibilityLabel(L10n.Shell.Chat.historyNextA11y.key)
                }
                .padding(.horizontal, 12)
            }
            HStack(spacing: 8) {
                composerTextField
                if ChatComposerAssistPolicy.showsInlineRecallTrigger(
                    hasHistory: history.hasHistory,
                    isRecalling: history.isRecalling,
                    draftIsEmpty: text.isEmpty
                ) {
                    Button {
                        recallPrevious()
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("chat_composer_history_recall")
                    .accessibilityLabel(
                        L10n.Shell.Chat.historyPreviousA11y.localized(in: locale)
                    )
                }
                sendButton
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .chatReadingMeasure()
        .onChange(of: text) { oldValue, newValue in
            let effectiveText: String
            if let replaced = autoReplaceController.handleTextChange(
                from: oldValue,
                to: newValue,
                store: autoReplaceStore,
                isLocalChat: false
            ) {
                text = replaced
                effectiveText = replaced
            } else {
                effectiveText = newValue
            }
            cancelHistoryRecallIfEdited(effectiveText)
            guard onTypingStateChanged != nil else { return }
            let controller = ensureTypingController()
            controller.onDraftChanged(effectiveText)
        }
        .onDisappear {
            typingController?.stopTyping()
        }
    }

    // Session 1621: sent-message history recall (c798 buffer,
    // Android ChatComposerAssistUi strip). Touch chips above
    // the keyboard inside the safe area; hardware Up/Down in
    // the single-line field; manual edit cancels recall so a
    // later Next never overwrites the resident's edit.
    private func recallPrevious() {
        var updated = history
        guard let recalled = updated.recallPrevious(currentDraft: text) else { return }
        history = updated
        recalledText = recalled
        text = recalled
        autoReplaceController.syncExternalText(recalled)
    }

    private func recallNext() {
        var updated = history
        guard let recalled = updated.recallNext() else { return }
        history = updated
        recalledText = history.isRecalling ? recalled : nil
        text = recalled
        autoReplaceController.syncExternalText(recalled)
    }

    private func historyKey(previous: Bool) -> KeyPress.Result {
        let allowed = ChatInputHistoryBuffer.shouldHandleHistoryKey(
            text: text,
            isControlPressed: false
        )
        guard allowed else { return .ignored }
        if previous {
            guard history.canRecallPrevious else { return .ignored }
            recallPrevious()
        } else {
            guard history.canRecallNext else { return .ignored }
            recallNext()
        }
        return .handled
    }

    private func cancelHistoryRecallIfEdited(_ effective: String) {
        guard history.isRecalling, let recalledText, effective != recalledText else { return }
        var updated = history
        updated.cancelRecall()
        history = updated
        self.recalledText = nil
    }

    private func ensureTypingController() -> OutgoingTypingController {
        if let typingController {
            return typingController
        }
        let controller = OutgoingTypingController { isTyping in
            onTypingStateChanged?(isTyping)
        }
        typingController = controller
        return controller
    }

    @ViewBuilder
    private var composerTextField: some View {
        let field = TextField(hint, text: $text)
            .textFieldStyle(.roundedBorder)
            .submitLabel(.send)
            .frame(minHeight: 44)
            .onSubmit { send() }
            .onKeyPress(.upArrow) { historyKey(previous: true) }
            .onKeyPress(.downArrow) { historyKey(previous: false) }

        if let textFieldAccessibilityIdentifier {
            field.accessibilityIdentifier(textFieldAccessibilityIdentifier)
        } else {
            field
        }
    }

    @ViewBuilder
    private var sendButton: some View {
        let button = Button(L10n.Common.send.key) { send() }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(minHeight: 48)
            .disabled(!Self.canSend(text))

        if let sendButtonAccessibilityIdentifier {
            button.accessibilityIdentifier(sendButtonAccessibilityIdentifier)
        } else {
            button
        }
    }

    private func send() {
        let draft = autoReplaceController.expandForSend(
            text,
            store: autoReplaceStore,
            isLocalChat: false
        )
        guard Self.canSend(draft) else { return }
        typingController?.stopTyping()
        if onSend(draft) {
            var updated = history
            updated.record(draft)
            history = updated
            recalledText = nil
            text = ""
            autoReplaceController.resetTransientState()
            errorFeedback.dismiss()
        } else {
            errorFeedback.show(
                Self.resolvedFailureMessage(
                    blockedNotice: blockedNotice,
                    fallback: failureMessage
                ),
                onRetry: { send() }
            )
        }
    }
}

// MARK: - Inline chat link formatting

/// SwiftUI-level formatting helpers for inline `AttributedString` link runs
/// shared across local, group, and IM chat transcripts.
enum ChatInlineLinkFormatting {
    static func attributedMessage(
        _ text: String,
        spans: [InlineChatLinkSpan],
        resolveLabel: (InlineChatLinkSpan) -> String
    ) -> AttributedString {
        var attributed = InlineChatLinkParser.attributedText(
            for: text,
            spans: spans,
            resolveDisplayLabel: resolveLabel
        )
        for run in attributed.runs where run.link != nil {
            attributed[run.range].underlineStyle = .single
        }
        return attributed
    }
}

// MARK: - Shared inline link list

/// Reusable pure-SwiftUI link list rendered below chat messages, group
/// notices, and notecard bodies. Displays human-readable labels when
/// resident or group names are cached, preserves 44 pt minimum tap
/// targets, and sets explicit VoiceOver labels for every namespace.
struct SharedLinkListView: View {
    let links: [InlineChatLinkSpan]
    var labelProvider: ((InlineChatLinkSpan) -> String?)?
    var isLoadingProvider: ((InlineChatLinkSpan) -> Bool)?
    let onTapLink: (InlineChatLinkSpan) -> Void

    static func displayLabel(
        for span: InlineChatLinkSpan,
        resolvedName: String? = nil,
        isLoading: Bool = false
    ) -> String {
        let cleaned = resolvedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cached = (cleaned?.isEmpty == false) ? cleaned : nil

        switch span.kind {
        case .slurl:
            return span.slurl?.toDisplayLabel() ?? span.rawText
        case .web:
            return span.rawText
        case .viewerUri(let uri):
            switch uri {
            case .teleport(let dest), .worldmap(let dest):
                return dest.toDisplayLabel()
            case .agent(let id, let action):
                if let cached {
                    if action == .im {
                        return "IM \(cached)"
                    }
                    if action == .mention, !cached.hasPrefix("@") {
                        return "@\(cached)"
                    }
                    return cached
                }
                if isLoading {
                    return "Loading resident…"
                }
                let shortId = String(id.uuidString.prefix(8))
                return action == .im ? "IM Resident (\(shortId))" : "Resident (\(shortId))"
            case .group(let id, _):
                if let cached { return cached }
                let shortId = String(id.uuidString.prefix(8))
                return "Group (\(shortId))"
            case .parcel(let id, _):
                if let cached { return cached }
                let shortId = String(id.uuidString.prefix(8))
                return "Parcel (\(shortId))"
            case .experience(let id, _):
                if let cached { return cached }
                let shortId = String(id.uuidString.prefix(8))
                return "Experience (\(shortId))"
            case .chat(let channel, let message):
                return "/\(channel) \(message)"
            case .objectIm(let id, let name, _, _, _):
                if let cached { return cached }
                if let name, !name.isEmpty { return name }
                let shortId = String(id.uuidString.prefix(8))
                return "Object (\(shortId))"
            }
        }
    }

    static func iconName(for kind: InlineChatLinkKind) -> String {
        switch kind {
        case .slurl:
            return "location.fill"
        case .web:
            return "safari"
        case .viewerUri(let uri):
            switch uri {
            case .teleport:
                return "location.fill"
            case .worldmap:
                return "map.fill"
            case .agent(_, let action):
                return action == .im ? "bubble.left.fill" : "person.crop.circle"
            case .group:
                return "person.3.fill"
            case .parcel:
                return "mappin.and.ellipse"
            case .experience:
                return "sparkles"
            case .chat:
                return "text.bubble.fill"
            case .objectIm:
                return "cube.fill"
            }
        }
    }

    var body: some View {
        if !links.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(links.enumerated()), id: \.offset) { _, span in
                    let resolved = labelProvider?(span)
                    let isLoading = isLoadingProvider?(span) ?? false
                    let title = Self.displayLabel(for: span, resolvedName: resolved, isLoading: isLoading)
                    let icon = Self.iconName(for: span.kind)
                    let a11yLabel = InlineChatLinkParser.accessibilityLabel(
                        for: span,
                        resolvedLabel: resolved
                    )
                    Button {
                        onTapLink(span)
                    } label: {
                        Label(title, systemImage: icon)
                            .linkpointFont(.footnote)
                            .underline()
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(
                                minHeight: CGFloat(InlineChatLinkParser.minimumTapTargetPoints),
                                alignment: .leading
                            )
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel(a11yLabel)
                }
            }
        }
    }
}

// MARK: - Shared typing indicator row

/// Reusable typing indicator row shared by `MessagesView` and
/// `DetachedConversationSheet`.
struct ChatTypingIndicatorRow: View {
    let text: String
    let accessibilityIdentifier: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "ellipsis.bubble")
                .linkpointFont(.caption)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(text)
                .linkpointFont(.caption)
                .italic()
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

// MARK: - Shared on-device chat translation

#if canImport(Translation)
    @available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
    struct InlineChatTranslationView: View {
        let sourceText: String
        let targetLanguage: Locale.Language
        var accessibilityIdentifier: String = "chat_inline_translation"

        @State private var translatedText: String?
        @State private var configuration: TranslationSession.Configuration?

        var body: some View {
            Group {
                if let translatedText,
                   !translatedText.isEmpty,
                   translatedText.caseInsensitiveCompare(sourceText) != .orderedSame {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "character.bubble")
                            .linkpointFont(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(translatedText)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 2)
                    .accessibilityIdentifier(accessibilityIdentifier)
                }
            }
            .onAppear {
                triggerTranslation()
            }
            .onChange(of: sourceText) { _, _ in
                translatedText = nil
                triggerTranslation()
            }
            .onChange(of: targetLanguage) { _, _ in
                translatedText = nil
                triggerTranslation()
            }
            .translationTask(configuration) { session in
                do {
                    let response = try await session.translate(sourceText)
                    let trimmed = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        await MainActor.run {
                            translatedText = trimmed
                        }
                    }
                } catch {
                    // Non-blocking: missing language packs or same-language text leave the original line untouched.
                }
            }
        }

        private func triggerTranslation() {
            if configuration == nil {
                configuration = TranslationSession.Configuration(
                    source: nil,
                    target: targetLanguage
                )
            } else {
                configuration?.invalidate()
            }
        }
    }

    @available(iOS 17.4, macOS 14.4, visionOS 2.0, *)
    struct SheetChatTranslationButton: View {
        let sourceText: String
        var accessibilityIdentifier: String = "chat_translate_sheet_button"
        @State private var showingSheet = false

        var body: some View {
            Button {
                showingSheet = true
            } label: {
                Label(L10n.Settings.translateChat.key, systemImage: "character.bubble")
                    .linkpointFont(.caption)
            }
            .buttonStyle(.borderless)
            .frame(minHeight: 48, alignment: .leading)
            .accessibilityIdentifier(accessibilityIdentifier)
            .translationPresentation(isPresented: $showingSheet, text: sourceText)
        }
    }
#endif

// MARK: - Shared VoiceOver announcement scheduling

@MainActor
extension ChatAnnouncementCoalescer {
    /// Ingests `entries` and either emits an immediate polite VoiceOver
    /// announcement or schedules a single coalesced delayed flush in
    /// `announceTask`.
    func ingestAndSchedulePoliteAnnouncement(
        _ entries: [AccessibleChatEntry],
        announceTask: inout Task<Void, Never>?,
        nowProvider: @escaping @MainActor () -> Int64 = {
            Int64(Date().timeIntervalSince1970 * 1000)
        },
        announce: @escaping @MainActor (String) -> Void = {
            LinkpointAccessibilityAnnouncer.announcePolite($0)
        }
    ) {
        let added = ingest(entries)
        guard added || hasPending else { return }
        let nowMs = nowProvider()
        if let immediate = flush(nowMs: nowMs, force: false) {
            announce(immediate)
            return
        }
        let delayMs = remainingDelayMs(nowMs: nowMs)
        guard delayMs > 0 else { return }
        announceTask?.cancel()
        announceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self else { return }
            let flushNowMs = nowProvider()
            if let text = self.flush(nowMs: flushNowMs, force: true) {
                announce(text)
            }
        }
    }
}
