// Linkpoint for iOS — Groups tab: group chat sessions, group
// notices, and the pending-offers banner (Android PR #5 mirror,
// cycle 82).
//
// The trunk's `GroupsChat` (ChatScreen.kt) is a third chat tab
// (Local / Messages / Groups) with a group list → session view
// (transcript + composer + notices panel) and the trunk's
// `GroupsScreen` (InfoScreens.kt) hosts the notice cards; the
// trunk's `OffersBanner` sits above the tab content. iOS has no
// CHAT · 2010 screen yet (the local composer is a bar on the
// connected view), so the Groups piece lives as its own sheet
// from the connected view — the same sheet pattern as Text Mode,
// Minimap and Camera — and the banner sits above the local
// composer bar, exactly where the trunk puts it above its tabs.
//
// What this sheet does, in trunk order:
// - List: memberships first, then groups known only from an
//   active session / chat traffic / a notice (merge rule in
//   GroupChat.swift); each row shows the last message preview
//   ("from: text"), a "Live" badge while the session is open,
//   and a notice-count chip. Tapping a row opens the session
//   view and starts the session lazily on demand — sessions are
//   NEVER auto-joined at login (the trunk's guardrail, its
//   GroupAndOffersTest pins it).
// - Session view: back, group name, "Group session active" /
//   "Starting group session…", a Notices toggle with the count,
//   Leave while active; the notices panel (max 260 pt, like the
//   trunk's 260 dp) auto-opens when a notice carries an
//   unanswered attachment; the transcript auto-scrolls to the
//   newest line; the composer sends through the bridge and clears
//   only once the line is accepted.
// - Notice cards: subject + time, "Group · From sender", body,
//   attachment block with Save Attachment / Decline (or the
//   answered state), and .ics export — a filled "Add Event
//   (.ics)" button when the notice looks like an event, a plain
//   "Export .ics" otherwise. Export shares a temp .ics file
//   (ShareLink); nothing is written to the calendar unasked.
// - Session invitations (ChatterBox): Join / Dismiss rows above
//   the list. Declining has no wire form (the base says so) —
//   dismiss is local-only, and the row says so nowhere because
//   the action is the same either way; the parity spec records it.
//
// iOS parameters: 48 pt minimum touch targets on every button
// (the trunk's 48 dp); Dynamic Type honest (no fixed heights on
// text rows); reduced motion respected (no animated scroll when
// UIAccessibility.isReduceMotion); VoiceOver labels on the icon
// + badge rows. The transcript is a plain list — no bubble
// geometry is invented (the trunk renders plain rows too).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import SwiftUI
import UIKit

/// The Groups sheet: the list, then one open session. The bridge
/// owns the mirrors; this view only renders them and calls the
/// verbs. `groupTarget` (set from outside the sheet) opens that
/// group and clears, exactly like the trunk's LaunchedEffect on
/// `groupTarget`.
struct GroupChatView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale
    @State private var openGroupId: UUID?
    @State private var openGroupName = ""

    var body: some View {
        Group {
            if let groupId = openGroupId {
                GroupSessionView(
                    groupId: groupId,
                    groupName: openGroupName,
                    onBack: { openGroupId = nil }
                )
            } else {
                GroupConversationListView(
                    onOpen: { id, name in
                        openGroupId = id
                        openGroupName = name
                    }
                )
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: AppLocalization.string(.screenGroups, locale: locale),
            embeddedInNavigationStack: embeddedInNavigationStack
        )
        .onAppear {
            socialChatStore.refreshGroupChat()
            if let target = socialChatStore.groupTarget {
                openGroupId = target.id
                openGroupName = target.name
                socialChatStore.consumeGroupTarget()
            }
        }
        .onChange(of: socialChatStore.groupTarget) { _, target in
            if let target {
                openGroupId = target.id
                openGroupName = target.name
                socialChatStore.consumeGroupTarget()
            }
        }
    }
}

/// The group list: invitations first, then the merged
/// conversations. Empty state mirrors the trunk's wording.
private struct GroupConversationListView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale
    let onOpen: (UUID, String) -> Void

    private var conversations: [GroupConversationRow] {
        mergeGroupConversations(
            memberships: socialChatStore.groupMemberships,
            activeSessionIds: socialChatStore.groupChatSessions.map(\.id),
            chatSessionIds: socialChatStore.groupChatEntries.map(\.groupId),
            notices: socialChatStore.groupNotices
        )
    }

    var body: some View {
        List {
            if !socialChatStore.groupChatInvites.isEmpty {
                Section {
                    ForEach(socialChatStore.groupChatInvites) { invite in
                        GroupChatInviteRowView(invite: invite)
                    }
                } header: {
                    Text(AppLocalization.string(.groupChatSessionInvitations, locale: locale))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            if conversations.isEmpty {
                Text(AppLocalization.string(.groupChatEmptyList, locale: locale))
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(conversations) { conversation in
                    GroupConversationRowView(
                        conversation: conversation,
                        lastMessage: socialChatStore.groupChatEntries
                            .filter { $0.groupId == conversation.id }.last,
                        isActive: socialChatStore.groupChatSessions.contains { $0.id == conversation.id },
                        noticeCount: socialChatStore.groupNotices.filter { $0.groupId == conversation.id }.count,
                        unreadCount: socialChatStore.visibleGroupUnreadCount(groupId: conversation.id),
                        isSnoozed: socialChatStore.isGroupSnoozed(groupId: conversation.id),
                        onOpen: { onOpen(conversation.id, conversation.name) }
                    )
                }
            }
        }
        .listStyle(.plain)
        .accessibilityIdentifier("group_conversations_list")
        .refreshable {
            socialChatStore.refreshGroupChat()
        }
    }
}

/// One group row: name, preview, Live badge, notice chip.
/// The trunk's leading icon is the Groups glyph; iOS uses the
/// SF Symbol person.3.fill — the same meaning, the platform's
/// own glyph, never a copied asset. A snoozed group shows
/// " [snoozed]" after its name (mirror cycle 139 — the pc's
/// row text, verbatim: `"${info.name}$snoozedTag — …"`).
private struct GroupConversationRowView: View {
    @Environment(\.locale) private var locale
    let conversation: GroupConversationRow
    let lastMessage: GroupChatEntry?
    let isActive: Bool
    let noticeCount: Int
    let unreadCount: Int
    let isSnoozed: Bool
    let onOpen: () -> Void

    private var displayTitle: String {
        let baseName = conversation.name.isEmpty ? "—" : conversation.name
        if isSnoozed {
            return AppLocalization.string(
                .groupChatNameSnoozed,
                locale: locale,
                placeholders: ["name": baseName]
            )
        }
        return baseName
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                Image(systemName: "person.3.fill")
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle)
                        .linkpointFont(.body)
                        .fontWeight(.semibold)
                        .lineLimit(2)
                    Text(groupChatPreview(lastMessage: lastMessage, isActive: isActive))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
                Spacer()
                if unreadCount > 0 {
                    Text("\(unreadCount)")
                        .linkpointFont(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor)
                        .clipShape(Capsule())
                        .accessibilityLabel("\(unreadCount) unread messages")
                }
                if noticeCount > 0 {
                    Text(AppLocalization.plural(.groupChatNoticeCount, count: noticeCount, locale: locale))
                        .linkpointFont(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .accessibilityLabel(
                            AppLocalization.plural(.groupChatNoticeCountA11y, count: noticeCount, locale: locale)
                        )
                }
                if isActive {
                    Text(AppLocalization.string(.groupChatLiveBadge, locale: locale))
                        .linkpointFont(.caption)
                        .fontWeight(.bold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .accessibilityLabel(AppLocalization.string(.groupChatLiveBadgeA11y, locale: locale))
                }
            }
            .contentShape(Rectangle())
            .frame(minHeight: 48)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("group_chat_item_\(conversation.id.uuidString)")
    }
}

/// One unanswered ChatterBox invitation: Join sends the accept
/// through the ChatSessionRequest capability (the base's
/// `acceptGroupChatInvite`); Dismiss removes it locally —
//  the protocol has no decline form for a session invitation,
//  so dismiss sends nothing (the base's own comment).
private struct GroupChatInviteRowView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    let invite: GroupChatInviteRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Group chat invitation")
                .linkpointFont(.body)
                .fontWeight(.semibold)
            Text(invite.fromName.isEmpty
                 ? "From an unknown resident"
                 : "From \(invite.fromName)")
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            if !invite.text.isEmpty {
                Text(invite.text)
                    .linkpointFont(.subheadline)
                    .lineLimit(3)
            }
            HStack(spacing: 10) {
                Button("Join") {
                    socialChatStore.acceptGroupChatInvite(invite)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(minHeight: 48)
                Button("Dismiss") {
                    socialChatStore.dismissGroupChatInvite(invite)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(minHeight: 48)
            }
        }
        .padding(.vertical, 4)
    }
}

/// One open group session: header (back / name / status /
/// Notices toggle / Leave), the notices panel, the transcript,
/// and the composer. Opening the view starts the session lazily
/// (the trunk's LaunchedEffect(gid)); leaving closes the view.
private struct GroupSessionView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    let groupId: UUID
    let groupName: String
    let onBack: () -> Void

    @State private var showNotices = false
    @State private var text = ""
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private var isActive: Bool {
        socialChatStore.groupChatSessions.contains { $0.id == groupId }
    }

    private var resolvedName: String {
        socialChatStore.groupMemberships.first { $0.id == groupId }?.name
            ?? (groupName.isEmpty ? "—" : groupName)
    }

    private var lines: [GroupChatEntry] {
        socialChatStore.groupChatEntries.filter { $0.groupId == groupId }
    }

    private var sessionNotices: [GroupNoticeRow] {
        socialChatStore.groupNotices.filter { $0.groupId == groupId }
    }

    private var hasPendingNoticeAttachment: Bool {
        sessionNotices.contains { $0.hasAttachment && $0.attachmentState == .available }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.backward")
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .accessibilityLabel("Back to groups")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(resolvedName)
                            .linkpointFont(.headline)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .linkpointHeading(.h1)
                        Text(groupSessionStatus(isActive: isActive))
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                    Button(action: { showNotices.toggle() }) {
                        Label("Notices (\(sessionNotices.count))", systemImage: "megaphone")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("group_session_notices_toggle")
                    // Mirror cycle 139 (chat modernisation): the
                    // per-group snooze control — a Menu, not a desktop
                    // JOptionPane dialog. A snoozed group offers only
                    // "Turn snooze off"; an unsnoozed group offers the
                    // three Catznip durations. The group's chat still
                    // renders here while snoozed; only the notification
                    // surfaces go quiet.
                    Menu {
                        if socialChatStore.isGroupSnoozed(groupId: groupId) {
                            Button("Turn snooze off") {
                                socialChatStore.unsnoozeGroup(groupId: groupId)
                            }
                        } else {
                            Button("Snooze for 1 hour") {
                                socialChatStore.snoozeGroup(groupId: groupId, durationMs: GroupSnooze.oneHourMs)
                            }
                            Button("Snooze for 8 hours") {
                                socialChatStore.snoozeGroup(groupId: groupId, durationMs: GroupSnooze.eightHoursMs)
                            }
                            Button("Snooze until I turn it back on") {
                                socialChatStore.snoozeGroup(groupId: groupId, durationMs: GroupSnooze.indefinite)
                            }
                        }
                    } label: {
                        Label(socialChatStore.isGroupSnoozed(groupId: groupId) ? "Snoozed" : "Snooze", systemImage: "bell.slash")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("group_session_snooze_button")
                    if isActive {
                        Button("Leave", role: .destructive) {
                            pendingDestructiveAction = PendingDestructiveAction(
                                title: "Leave \(resolvedName)?",
                                message: "Leaving exits this active group chat session and returns to the groups list.",
                                confirmLabel: "Leave",
                                confirmAccessibilityLabel: "Leave group chat \(resolvedName)",
                                onConfirm: {
                                    socialChatStore.leaveGroupChat(groupId: groupId)
                                    onBack()
                                }
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("group_session_leave_button")
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            if showNotices {
                GroupSessionNoticeListView(notices: sessionNotices, groupName: resolvedName)
                    .frame(maxHeight: 260)
                    .accessibilityIdentifier("group_session_notice_list")
                Divider()
            }

            GroupTranscriptView(lines: lines, onOpenProfile: { line in
                let targetId = line.fromId
                    ?? (line.outgoing
                        ? lifecycleStore.selfId
                        : socialChatStore.resolveResidentId(
                            name: line.fromName,
                            selfId: lifecycleStore.selfId,
                            signedInDisplayName: lifecycleStore.signedInDisplayName
                        ))
                guard let targetId else { return }
                let displayName = line.fromName.isEmpty ? "Resident" : line.fromName
                socialChatStore.openProfile(id: targetId, name: displayName)
            })
            GroupSessionComposerView(
                hint: "Message \(resolvedName)",
                onSend: { line in socialChatStore.sendGroupChat(groupId: groupId, text: line) }
            )
        }
        .accessibilityIdentifier("group_session_view")
        .onAppear {
            socialChatStore.markGroupRead(groupId: groupId)
            socialChatStore.openGroupChat(groupId: groupId)
        }
        .onChange(of: hasPendingNoticeAttachment) { _, pending in
            if pending { showNotices = true }
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }
}

/// The notices panel inside a session: the group's notices, or
/// the empty line (verbatim trunk wording).
private struct GroupSessionNoticeListView: View {
    let notices: [GroupNoticeRow]
    let groupName: String

    var body: some View {
        Group {
            if notices.isEmpty {
                Text("No notices received in \(groupName) during this session.")
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(notices) { notice in
                            GroupNoticeCardView(notice: notice, showGroupName: false)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .background(Color.secondary.opacity(0.08))
    }
}

/// The transcript: one plain row per line (sender + time, then
/// text — the trunk's GroupTranscript, no bubbles invented),
/// auto-scrolled to the newest line. Outgoing lines use the
/// accent colour for the name, incoming the secondary colour —
/// the trunk's primary / tertiary split, translated to the iOS
/// theme (no palette values invented).
private struct GroupTranscriptView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.linkpointReduceMotion) private var linkpointReduceMotion
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    let lines: [GroupChatEntry]
    let onOpenProfile: (GroupChatEntry) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if lines.isEmpty {
                        Text("Group session joined. Messages sent while you are connected appear here.")
                            .linkpointFont(.body)
                            .foregroundStyle(.secondary)
                            .padding(12)
                    } else {
                        ForEach(lines) { line in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 8) {
                                    Button {
                                        onOpenProfile(line)
                                    } label: {
                                        Text(line.fromName)
                                            .linkpointFont(.subheadline)
                                            .fontWeight(.bold)
                                            .foregroundStyle(line.outgoing || line.isMention ? Color.accentColor : Color.secondary)
                                            .frame(minHeight: 44, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Open profile for \(line.fromName)")
                                    Text(Date(timeIntervalSince1970: TimeInterval(line.timestampMs) / 1000), format: .dateTime.hour().minute())
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                // Mirror cycle 139 (chat
                                // modernisation): a mention of the
                                // signed-in resident reads as
                                // addressed-to-you at a glance —
                                // bold, on the accent colour (the
                                // pc's mentionAttrs: bold +
                                // accent text + surf2 background,
                                // in iOS form).
                                Text(line.text)
                                    .linkpointFont(.body)
                                    .fontWeight(line.isMention ? .bold : .regular)
                                    .padding(6)
                                    .background(line.isMention ? Color.accentColor.opacity(0.15) : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                if line.isMention {
                                    Button {
                                        onOpenProfile(line)
                                    } label: {
                                        Text("\(line.fromName) mentioned you")
                                            .linkpointFont(.caption)
                                            .fontWeight(.bold)
                                            .foregroundStyle(Color.accentColor)
                                            .frame(minHeight: 44, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(line.fromName) mentioned you. Tap to open profile.")
                                    .linkpointPoliteStatus("\(line.fromName) mentioned you")
                                }
                            }
                            .id(line.id)
                            .padding(.horizontal, 12)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .onAppear {
                if let last = lines.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: lines.count) { _, _ in
                if let last = lines.last {
                    if AccessibilityMotion.shouldReduceMotion(
                        inApp: linkpointReduceMotion,
                        system: systemReduceMotion
                    ) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    } else {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }
}

/// The session composer: a text field + Send button. The field
/// clears only when the bridge accepts the line (empty lines
/// and no-session sends return false and leave the text in place
/// for retry — the local composer's rule, same as ChatComposer).
/// Mirror cycle 139 (chat modernisation): when the text ends in
/// an "@<partial>" token, a chip row offers the matching names
/// (nearby avatars, friends, group-chat senders); tapping one
/// completes the mention.
private struct GroupSessionComposerView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore

    let hint: String
    let onSend: (String) -> Bool

    @State private var text = ""
    @StateObject private var errorFeedback = ActionErrorFeedbackState()

    private var mentionCandidates: [String] {
        guard let prefix = MentionCompletion.trailingMentionPrefix(in: text) else {
            return []
        }
        return MentionCompletion.candidates(
            prefix: prefix, names: socialChatStore.mentionCandidateNames,
            excluding: lifecycleStore.signedInDisplayName)
    }

    var body: some View {
        VStack(spacing: 4) {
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
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityLabel("Mention \(name)")
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
            HStack(spacing: 8) {
                TextField(hint, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.send)
                    .onSubmit { send() }
                Button("Send") { send() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func send() {
        let draft = text
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if onSend(draft) {
            text = ""
            errorFeedback.dismiss()
        } else {
            errorFeedback.show(
                "Could not send message. Check your connection and try again.",
                onRetry: { send() }
            )
        }
    }
}

// MARK: - Group notice card

/// One received group notice (dialog 32), verbatim from the
/// trunk's `GroupNoticeCard`: subject + time, "Group · From
/// sender", body, the attachment block (Save Attachment /
/// Decline while available, the answered state after), and the
/// .ics export row — filled "Add Event (.ics)" when the notice
/// looks like an event, plain "Export .ics" otherwise. Export
/// shares a temp .ics file through ShareLink; the file is written
/// fresh on every tap, never cached as a calendar event.
struct GroupNoticeCardView: View {
    let notice: GroupNoticeRow
    var showGroupName: Bool = true

    private var isEventLike: Bool {
        GroupIcs.looksLikeEventNotice(subject: notice.subject, body: notice.body)
    }

    private var metaLine: String {
        var parts = ""
        if showGroupName {
            parts += (notice.groupName.isEmpty ? "—" : notice.groupName) + " · "
        }
        parts += "From " + (notice.fromName.isEmpty ? "—" : notice.fromName)
        return parts
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(notice.subject.isEmpty ? "Group Notice" : notice.subject)
                    .linkpointFont(.subheadline)
                    .fontWeight(.bold)
                    .linkpointHeading(.h3)
                Spacer()
                Text(Date(timeIntervalSince1970: TimeInterval(notice.timestampMs) / 1000), format: .dateTime)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(metaLine)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            if !notice.body.isEmpty {
                Text(notice.body)
                    .linkpointFont(.body)
            }
            if notice.hasAttachment {
                GroupNoticeAttachmentView(notice: notice)
            }
            HStack {
                Spacer()
                let transferable = GroupNoticeIcsTransferable(notice: notice)
                if transferable.canExport {
                    let previewTitle = notice.subject.isEmpty ? "Group Notice" : notice.subject
                    if isEventLike {
                        ShareLink(
                            item: transferable,
                            preview: SharePreview(previewTitle, image: Image(systemName: "calendar"))
                        ) {
                            Label("Add Event (.ics)", systemImage: "calendar")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("notice_export_ics_\(notice.id.uuidString)")
                    } else {
                        ShareLink(
                            item: transferable,
                            preview: SharePreview(previewTitle, image: Image(systemName: "calendar"))
                        ) {
                            Label("Export .ics", systemImage: "calendar")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("notice_export_ics_\(notice.id.uuidString)")
                    }
                }
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("group_notice_card_\(notice.id.uuidString)")
    }
}

/// The attachment block of a notice card: the item name + type,
/// then Save Attachment / Decline while the attachment is
/// available, or the answered state ("Saved to Inventory" /
/// "Declined") after. The answer goes through the base's
/// `respondToGroupNoticeAttachment` (dialog 33 / 34); the state
/// shown is the shell-local one (the base keeps none).
private struct GroupNoticeAttachmentView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    let notice: GroupNoticeRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "paperclip")
                    .accessibilityHidden(true)
                Text("\(notice.attachmentName ?? notice.attachmentTypeLabel ?? "Attachment") (\(notice.attachmentTypeLabel ?? "Item"))")
                    .linkpointFont(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                switch notice.attachmentState {
                case .accepted:
                    Text("Saved to Inventory")
                        .linkpointFont(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.accentColor)
                case .declined:
                    Text("Declined")
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                case .available:
                    EmptyView()
                }
            }
            if notice.attachmentState == .available {
                HStack(spacing: 8) {
                    Button("Save Attachment") {
                        socialChatStore.answerGroupNoticeAttachment(notice: notice, accept: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("notice_accept_attachment_\(notice.id.uuidString)")
                    Button("Decline") {
                        socialChatStore.answerGroupNoticeAttachment(notice: notice, accept: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("notice_decline_attachment_\(notice.id.uuidString)")
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private extension GroupNoticeRow {
    /// The attachment's type word (nil when there is no
    /// attachment) — the trunk's `attachmentTypeLabel`.
    var attachmentTypeLabel: String? {
        guard hasAttachment else { return nil }
        return assetTypeLabel(for: attachmentAssetType ?? -1)
    }
}

// MARK: - Pending offers banner

/// The interactive pending-offers banner, verbatim from the
/// trunk's `OffersBanner` (InfoScreens.kt): the first waiting
/// offer, its badge title, its per-kind body, the fee badge on a
/// paid invitation, "1 of N" when more wait, and Accept /
/// Decline. There is NO Block button on iOS (O82-2): the base
/// has no mute-entity verb, so declining is the only honest
/// action the banner can offer; the trunk's Block (decline +
/// mute) is a base follow-up, not a button that does half its job.
/// ScriptDialog offers never reach this banner — their sheet
/// already presents them; ScriptPermissions / LoadUrl offers
/// have no banner UI yet (O82-3) and are filtered out by the
/// bridge, never rendered as another kind.
struct PendingOffersBannerView: View {
    @Environment(SocialChatStore.self) private var socialChatStore

    var body: some View {
        if GroupSnoozeNotificationFilter.shouldShowOfferBanner(doNotDisturb: socialChatStore.notificationDoNotDisturb),
           let first = socialChatStore.pendingOffers.first {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if first.assetTypeChip != nil {
                        Image(systemName: "shippingbox")
                            .accessibilityHidden(true)
                    } else if case .groupInvite = first {
                        Image(systemName: "person.3.fill")
                            .accessibilityHidden(true)
                    }
                    Text(first.badgeTitle)
                        .linkpointFont(.subheadline)
                        .fontWeight(.bold)
                        .linkpointHeading(.h2)
                    if let chip = first.assetTypeChip {
                        Text(chip)
                            .linkpointFont(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    Spacer()
                    if socialChatStore.pendingOffers.count > 1 {
                        Text("1 of \(socialChatStore.pendingOffers.count)")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                PendingOfferBodyView(offer: first)
                HStack(spacing: 10) {
                    Button(first.acceptLabel) {
                        socialChatStore.acceptPendingOffer(first)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("offer_accept_button")
                    Button("Decline") {
                        socialChatStore.declinePendingOffer(first)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("offer_decline_button")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(0.15))
            .accessibilityIdentifier("pending_offers_banner")
            .linkpointPoliteStatus(offerAnnouncement(for: first))
        }
    }

    private func offerAnnouncement(for offer: PendingOfferRow) -> String {
        switch offer {
        case .inventory(_, _, let fromName, let text, let assetType, _, _):
            let sender = fromName.isEmpty ? "Unknown" : fromName
            let item = text.isEmpty ? assetTypeLabel(for: assetType) : text
            return "\(offer.badgeTitle) from \(sender): \(item)"
        case .groupInvite(_, let groupId, let fromName, _, _, _, _, _):
            let groupName = socialChatStore.groupMemberships.first { $0.id == groupId }?.name ?? "a group"
            let sender = fromName.isEmpty ? "Unknown" : fromName
            return "\(offer.badgeTitle) to \(groupName) from \(sender)"
        case .lure(_, _, let fromName, let text):
            let sender = fromName.isEmpty ? "Unknown" : fromName
            return text.isEmpty
                ? "\(offer.badgeTitle) from \(sender)"
                : "\(offer.badgeTitle) from \(sender): \(text)"
        case .friend(_, _, let fromName, let text):
            let sender = fromName.isEmpty ? "Unknown" : fromName
            return text.isEmpty
                ? "\(offer.badgeTitle) from \(sender)"
                : "\(offer.badgeTitle) from \(sender): \(text)"
        }
    }
}

/// The banner's per-kind body, verbatim from the trunk:
/// inventory offers name the sender + the item + the footnote;
/// invitations name the group + the inviter + the fee badge +
/// the message; lures and friend requests are one line.
private struct PendingOfferBodyView: View {
    @Environment(SocialChatStore.self) private var socialChatStore
    let offer: PendingOfferRow

    var body: some View {
        switch offer {
        case .inventory(_, _, let fromName, let text, let assetType, _, let fromTask):
            Text("From: \(fromName.isEmpty ? "—" : fromName)\(fromTask ? " (scripted object)" : "")")
                .linkpointFont(.subheadline)
            Text(text.isEmpty ? assetTypeLabel(for: assetType) : text)
                .linkpointFont(.subheadline)
                .fontWeight(.semibold)
            if let footnote = offer.inventoryFootnote {
                Text(footnote)
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
            }
        case .groupInvite(_, let groupId, let fromName, let text, _, _, _, _):
            // The invited group's resolved name, or "—" when the
            // membership list does not know it yet — the trunk's
            // rule (its resolveGroupNameOrNull falls back to "—").
            Text(socialChatStore.groupMemberships.first { $0.id == groupId }?.name ?? "—")
                .linkpointFont(.headline)
                .fontWeight(.bold)
                .linkpointHeading(.h3)
            Text("Invited by \(fromName.isEmpty ? "—" : fromName)")
                .linkpointFont(.body)
            if let fee = offer.feeBadgeText {
                Text(fee)
                    .linkpointFont(.subheadline)
                    .fontWeight(.bold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.secondary.opacity(0.2))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityIdentifier("group_invite_fee_badge")
            }
            if !text.isEmpty {
                Text(text)
                    .linkpointFont(.subheadline)
                    .lineLimit(3)
            }
        case .lure(_, _, let fromName, let text):
            Text("\(fromName.isEmpty ? "—" : fromName): teleport offer\(text.isEmpty ? "" : " — \(text)")")
                .linkpointFont(.body)
        case .friend(_, _, let fromName, let text):
            Text("\(fromName.isEmpty ? "—" : fromName): friend request\(text.isEmpty ? "" : " — \(text)")")
                .linkpointFont(.body)
        }
    }
}
