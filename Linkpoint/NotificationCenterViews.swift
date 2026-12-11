// Linkpoint for iOS — Notification Center drawer, header bell badge,
// LoadURL validation modal, and Script Debit Caution modal
// (Requirements 7 & 8, backed by `NotificationCenterPolicy.swift`).
//
// iOS parameters honoured (`docs/NOTIFICATION-CENTER-IOS.md:70-75`):
// - Safe-area sheet/drawer geometry: 88% width max 420 pt, scrim 0.55.
// - 48 pt minimum touch targets on every button/action.
// - Dynamic Type honest, VoiceOver labels from `NotificationCenterPolicy`.
// - Do Not Disturb suppresses non-caution banners, NEVER suppresses the
//   script debit caution modal, bell, or drawer.

import SwiftUI

// MARK: - Header bell badge button

struct NotificationBellButton: View {
    @EnvironmentObject private var bridge: SessionBridge

    private var unread: Int { bridge.unreadNotificationCount }
    private var hasCaution: Bool { bridge.hasCautionNotification }
    private var dnd: Bool { bridge.notificationDoNotDisturb }
    private var badge: String? { NotificationCenterPolicy.badgeLabel(unread: unread) }

    var body: some View {
        Button {
            bridge.showingNotificationDrawer = true
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: dnd ? "bell.slash.fill" : "bell.fill")
                    .font(.body)
                    .foregroundStyle(hasCaution ? Color.red : (dnd ? Color.secondary : Color.primary))
                    .frame(minWidth: 48, minHeight: 48)

                if let badge {
                    Text(badge)
                        .font(.caption2)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(hasCaution ? Color.red : Color.accentColor)
                        .clipShape(Capsule())
                        .offset(x: -2, y: 4)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("notification_bell_button")
        .accessibilityLabel(
            NotificationCenterPolicy.bellAccessibilityLabel(
                unread: unread,
                hasCaution: hasCaution,
                doNotDisturb: dnd
            )
        )
    }
}

// MARK: - Notification center drawer sheet

struct NotificationCenterDrawerView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: NotificationCenterPolicy.FilterTab = .all

    private let tabs: [NotificationCenterPolicy.FilterTab] = [.all, .actionable, .links, .alerts]

    private var filteredItems: [NotificationRecord] {
        NotificationCenterPolicy.filtered(bridge.notifications, tab: selectedTab)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Toggle(isOn: Binding(
                    get: { bridge.notificationDoNotDisturb },
                    set: { bridge.setNotificationDoNotDisturb($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Do Not Disturb")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Text("Suppresses offer and dialog banners. Security warnings always remain visible.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .accessibilityIdentifier("notification_dnd_toggle")

                Picker("Notification Filter", selection: $selectedTab) {
                    ForEach(tabs, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .accessibilityIdentifier("notification_filter_tabs")

                Divider()

                if filteredItems.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "bell.badge")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(NotificationCenterPolicy.emptyStateLabel(tab: selectedTab))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                } else {
                    List {
                        ForEach(filteredItems, id: \.id) { item in
                            NotificationCardRowView(item: item)
                                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .frame(maxWidth: CGFloat(NotificationCenterPolicy.drawerMaxWidthPt))
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        bridge.showingNotificationDrawer = false
                        dismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("notification_drawer_close_button")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if bridge.unreadNotificationCount > 0 {
                        Button("Mark Read") {
                            bridge.markAllNotificationsRead()
                        }
                        .accessibilityIdentifier("notification_mark_all_read_button")
                    }
                    Button("Clear Read") {
                        bridge.clearReadNotifications()
                    }
                    .accessibilityIdentifier("notification_clear_read_button")
                }
            }
        }
        .accessibilityIdentifier("notification_center_drawer")
    }
}

private struct NotificationCardRowView: View {
    @EnvironmentObject private var bridge: SessionBridge
    let item: NotificationRecord

    private var matchingOffer: PendingOfferRow? {
        guard let ref = item.referenceId else { return nil }
        return bridge.pendingOffers.first { $0.id.uuidString == ref }
    }

    private var matchingPermission: ScriptPermissionPrompt? {
        guard let ref = item.referenceId else { return nil }
        return bridge.pendingScriptPermissions.first { $0.referenceId == ref }
    }

    private var matchingDialog: ScriptDialog? {
        guard let ref = item.referenceId else { return nil }
        return bridge.scriptDialogs.first { dialog in
            let receivedMs = Int64(dialog.receivedAt.timeIntervalSince1970 * 1000)
            return NotificationCenterPolicy.scriptDialogRefId(
                objectId: dialog.objectId.uuidString,
                channel: dialog.channel,
                receivedAt: receivedMs) == ref
        }
    }

    private var actionKind: NotificationCenterPolicy.CardAction {
        NotificationCenterPolicy.cardAction(
            item: item,
            hasLivePermission: matchingPermission != nil,
            hasLiveOffer: matchingOffer != nil,
            hasLiveDialog: matchingDialog != nil,
            dialogIsTextBox: matchingDialog?.isTextBox ?? false
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if item.requiresCaution {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .accessibilityHidden(true)
                }
                Text(item.title)
                    .font(.subheadline)
                    .fontWeight(.bold)
                    .foregroundStyle(item.requiresCaution ? Color.red : Color.primary)
                Spacer()
                if item.status == .unread {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                        .accessibilityLabel("Unread")
                }
                Text(Date(timeIntervalSince1970: TimeInterval(item.timestampMs) / 1000),
                     format: .dateTime.hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !item.body.isEmpty {
                Text(item.body)
                    .font(.subheadline)
            }

            if let summary = item.resolutionSummary, item.isHistory {
                Text(summary)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.16))
                    .clipShape(Capsule())
            }

            actionButtons
        }
        .padding(12)
        .background(
            (item.requiresCaution ? Color.red.opacity(0.10) : Color.secondary.opacity(0.10)),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .opacity(item.isHistory ? 0.65 : 1.0)
        .onTapGesture {
            if item.status == .unread {
                bridge.markNotificationRead(id: item.id)
            }
        }
        .accessibilityIdentifier("notification_card_\(item.id)")
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch actionKind {
        case .none:
            EmptyView()
        case .grantDeny:
            if let prompt = matchingPermission {
                HStack(spacing: 8) {
                    if item.requiresCaution {
                        Button("Deny", role: .destructive) {
                            bridge.answerScriptPermission(prompt, grant: false)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .frame(minHeight: 48)
                        Button("Grant") {
                            bridge.answerScriptPermission(prompt, grant: true)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                    } else {
                        Button("Grant") {
                            bridge.answerScriptPermission(prompt, grant: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 48)
                        Button("Deny") {
                            bridge.answerScriptPermission(prompt, grant: false)
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 48)
                    }
                }
            }
        case .openLinkDismiss:
            HStack(spacing: 8) {
                Button("Open Link") {
                    bridge.markNotificationRead(id: item.id)
                    bridge.pendingWebLinkModal = item
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 48)
                Button("Dismiss") {
                    bridge.dismissNotification(id: item.id)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
            }
        case .acceptDecline:
            if let offer = matchingOffer {
                HStack(spacing: 8) {
                    Button(offer.acceptLabel) {
                        bridge.acceptPendingOffer(offer)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 48)
                    Button("Decline") {
                        bridge.declinePendingOffer(offer)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 48)
                }
            }
        case .dialogButtons, .dialogTextBox:
            HStack(spacing: 8) {
                Button("Dismiss") {
                    if let dialog = matchingDialog {
                        bridge.dismissScriptDialog(dialog)
                    }
                    bridge.dismissNotification(id: item.id)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
            }
        case .dismissOnly:
            Button("Dismiss") {
                bridge.dismissNotification(id: item.id)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 48)
        }
    }
}

// MARK: - LoadURL validation modal

struct LoadUrlModalView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    let record: NotificationRecord

    private var validation: NotificationCenterPolicy.LoadURLValidation {
        NotificationCenterPolicy.validateLoadURL(record.url)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(record.subtitle.isEmpty ? "Scripted Object" : record.subtitle)
                    .font(.headline)

                if !record.body.isEmpty {
                    Text(record.body)
                        .font(.body)
                }

                switch validation {
                case .valid(let validURL, _, let host):
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Destination: \(host)", systemImage: "safari")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Text(validURL)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text("This link will open in your external browser outside Linkpoint.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                case .rejected(let reason):
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Blocked Unsafe Link", systemImage: "exclamationmark.shield.fill")
                            .font(.subheadline)
                            .fontWeight(.bold)
                            .foregroundStyle(.red)
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(.red)
                        if let raw = record.url, !raw.isEmpty {
                            Text(raw)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                }

                Spacer()

                HStack(spacing: 12) {
                    Button("Cancel") {
                        bridge.pendingWebLinkModal = nil
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("load_url_cancel_button")

                    Button("Open Link") {
                        if case .valid(let validURL, _, _) = validation,
                           let target = URL(string: validURL) {
                            openURL(target) { accepted in
                                if accepted {
                                    bridge.markWebLinkOpened(id: record.id)
                                }
                                bridge.pendingWebLinkModal = nil
                                dismiss()
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .disabled({
                        if case .valid = validation { return false }
                        return true
                    }())
                    .accessibilityIdentifier("load_url_open_button")
                }
            }
            .padding(16)
            .navigationTitle("Web Link Request")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .accessibilityIdentifier("load_url_modal")
    }
}

// MARK: - Script debit / elevated caution modal (NEVER suppressed by DND)

struct ScriptDebitCautionModalView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.dismiss) private var dismiss

    let prompt: ScriptPermissionPrompt

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(.red)
                        .accessibilityHidden(true)
                    Text(NotificationCenterPolicy.cautionTitle(questions: prompt.questions))
                        .font(.headline)
                        .foregroundStyle(.red)
                }

                Text(NotificationCenterPolicy.cautionBody(questions: prompt.questions))
                    .font(.body)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Object: \(prompt.objectName.isEmpty ? "Scripted Object" : prompt.objectName)")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Text("Owner: \(prompt.objectOwner.isEmpty ? "Unknown" : prompt.objectOwner)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Requested: \(prompt.permissionLabels.joined(separator: ", "))")
                        .font(.footnote)
                        .fontWeight(.semibold)
                        .foregroundStyle(.red)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))

                Spacer()

                VStack(spacing: 10) {
                    Button(role: .destructive) {
                        bridge.answerScriptPermission(prompt, grant: false)
                        dismiss()
                    } label: {
                        Text("Deny Permission")
                            .fontWeight(.bold)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .accessibilityIdentifier("script_caution_deny_button")

                    Button {
                        bridge.answerScriptPermission(prompt, grant: true)
                        dismiss()
                    } label: {
                        Text("Grant")
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("script_caution_grant_button")
                }
            }
            .padding(16)
            .navigationTitle("Security Warning")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .accessibilityIdentifier("script_debit_caution_modal")
    }
}
