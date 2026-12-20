// Linkpoint for iOS — "Bug reports" sheet (automated bug/log
// reporting, Joe's order Dec 1, 2026; see Diagnostics.swift and
// docs/BUG-REPORTING-IOS.md).
//
// The MANUAL-button home: there is no About/Help view anywhere
// in the shell, so this sheet — off the ConnectedView button list,
// the same sheet-per-section pattern as Camera / Text Mode / LOD —
// is the equivalent. It lists the queued reports, sends one
// manually, sends the queue now, and holds the auto-send toggle +
// endpoint override.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. TODO(first-Xcode-build)
// pins: the sheet renders, the toggle + field persist, the manual
// composer sends, the list refreshes after a flush.

import SwiftUI

struct BugReportsView: View {
    @Environment(\.locale) private var locale
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.openURL) private var openURL
    @State private var manualTitle = ""
    @State private var manualDetail = ""
    @State private var manualSentMessage: String?
    /// The share-sheet fallback when a GitHub URL cannot be
    /// opened (mirror cycle 84, PR #20) or when the user taps Share.
    @State private var sharePayload: GitHubIssuePayload?
    /// Local sheet for inspecting crash details directly over BugReportsView
    /// in both login and connected hosts without routing through reopenCrashPrompt.
    @State private var detailCrashReport: BugReport?
    @State private var showingClearAllConfirmation = false
    @State private var githubNotice: String?

    private var noticeLabels: BugReportNoticeLabels {
        BugReportNoticeLabels.localized(in: locale)
    }

    private var titleLabels: BugReportTitleLabels {
        BugReportTitleLabels.localized(in: locale)
    }

    /// Last flush summary, localized from the structured
    /// outcome when one exists (session 1636); the English
    /// description remains the pre-first-flush fallback.
    private var lastFlushText: String {
        if let outcome = lifecycleStore
            .diagnosticsLastFlushOutcome
        {
            return BugReportUploadLabels.summary(
                for: outcome, in: locale
            )
        }
        return lifecycleStore.diagnosticsLastFlush
    }

    /// User title wins; a blank title with notes generates
    /// the localized manual title (mirror cycle 812/813,
    /// Android 9de9221b). Both blank stays empty so the
    /// caller can prompt.
    private var resolvedManualTitle: String {
        let typed = manualTitle.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !typed.isEmpty { return manualTitle }
        guard !manualDetail.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty else { return "" }
        return titleLabels.manualTitle(notes: manualDetail)
    }

    private var resolvedSavedTitle: String {
        let typed = manualTitle.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !typed.isEmpty { return manualTitle }
        guard !manualDetail.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty else { return "" }
        return titleLabels.savedTitle(notes: manualDetail)
    }

    private var isCollectorConfigured: Bool {
        let override = lifecycleStore.diagnosticsEndpointOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = override.isEmpty ? DiagnosticsSettings.defaultEndpoint : override
        return DiagnosticsSettings.isCollectorConfigured(
            endpoint: endpoint,
            authKey: DiagnosticsSettings.authKey
        )
    }

    var body: some View {
        List {
            Section(L10n.Shell.Common.status.key) {
                Text(AppLocalization.string("diagnostics.queued_reports_count", locale: locale, placeholders: ["count": "\(lifecycleStore.diagnosticsPendingCount)"]))
                Text(lastFlushText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                        "bug_reports_last_flush"
                    )
                Text(collectorStatusText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                if let githubNotice {
                    Text(githubNotice)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section(L10n.Shell.Diagnostics.automaticSending.key) {
                // Mirror cycle 90 (PR #12): the trunk's bug-
                // report switch is a ThemedSwitchRow — one
                // merged Role.Switch stop. The iOS row is the
                // native-Toggle equivalent (44pt floor,
                // combined label + value).
                AccessibleSwitchRow(title: DiagnosticsSettings.toggleLabel, isOn: Binding(
                    get: { lifecycleStore.diagnosticsAutoSend },
                    set: { lifecycleStore.setDiagnosticsAutoSend($0) }
                ))
                // Default ON (Joe's order); turning off keeps reports queued locally.
                Text(LocalizedStringKey("diagnostics.reports.auto_send_note"))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                #if DEBUG
                    AccessibleLabeledTextField(
                        L10n.Shell.Diagnostics.endpointOverrideEmptyDefault.key,
                        text: Binding(
                            get: { lifecycleStore.diagnosticsEndpointOverride },
                            set: { lifecycleStore.setDiagnosticsEndpointOverride($0) }
                        )
                    )
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                #endif
            }
            Section(L10n.Shell.Diagnostics.queuedReports.key) {
                if lifecycleStore.diagnosticsPendingReports.isEmpty {
                    Text(L10n.Shell.Diagnostics.noReportsQueued.key)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(lifecycleStore.diagnosticsPendingReports) { report in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(report.title)
                                .linkpointFont(.body)
                            Text("\(report.kind.labelKey.localized(in: locale)) · \(Self.dateString(epochMs: report.epochMs))")
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            if lifecycleStore.diagnosticsSentReportIds.contains(report.id) {
                                Text(L10n.Shell.Diagnostics.sentToGithub.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            // Per-report GitHub send (mirror
                            // cycle 84, PR #20): the prominent
                            // one-tap send, as on Android's
                            // BugReportCard — the collector
                            // "Send now" below is unchanged.
                            Button {
                                sendReportToGitHub(report)
                            } label: {
                                Label(L10n.Shell.Crash.sendBugReport.key, systemImage: "ladybug")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityLabel(L10n.Shell.Ui.sendBugReportToGithub2.formatted(in: locale, ["v1": "\(report.title)"]))
                            .accessibilityIdentifier("bug_card_send_github_\(report.id)")
                            HStack(spacing: 8) {
                                Button {
                                    copyReportMarkdown(report)
                                } label: {
                                    Label(L10n.Shell.Crash.copyMarkdown.key, systemImage: "doc.on.doc")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(L10n.Shell.Ui.copyMarkdownFor.formatted(in: locale, ["v1": "\(report.title)"]))
                                .accessibilityIdentifier("bug_card_copy_markdown_\(report.id)")
                                Button {
                                    shareReport(report)
                                } label: {
                                    Label(L10n.Shell.Common.share.key, systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(L10n.Shell.Ui.shareReport.formatted(in: locale, ["v1": "\(report.title)"]))
                                .accessibilityIdentifier("bug_card_share_\(report.id)")
                            }
                            HStack(spacing: 8) {
                                if report.kind == .crash {
                                    Button {
                                        detailCrashReport = report
                                    } label: {
                                        Label(L10n.Shell.Common.details.key, systemImage: "doc.text.magnifyingglass")
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                    .buttonStyle(.bordered)
                                    .linkpointEntityActionLabel(
                                        action: L10n.Shell.Common.details.localized(in: locale),
                                        entity: report.title,
                                        fallbackEntity: "crash report"
                                    )
                                    .accessibilityIdentifier("login_review_crash_button")
                                }
                                Button(role: .destructive) {
                                    lifecycleStore.deleteBugReport(reportId: report.id)
                                } label: {
                                    Label(L10n.Shell.Common.delete.key, systemImage: "trash")
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(L10n.Shell.Ui.deleteReport.formatted(in: locale, ["v1": "\(report.title)"]))
                                .accessibilityIdentifier("bug_card_delete_\(report.id)")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Button {
                    lifecycleStore.flushBugReports()
                } label: {
                    Text(L10n.Shell.Diagnostics.sendNow.key)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(lifecycleStore.diagnosticsPendingCount == 0 || !isCollectorConfigured)
                .accessibilityLabel(L10n.Shell.Ui.sendQueuedReportsToCollectorNow.key)
                .accessibilityIdentifier("bug_reports_send_now")
                if !isCollectorConfigured {
                    Text(L10n.Shell.Crash.collectorNotConfiguredGuidance.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bug_reports_collector_guidance")
                }
                Button(role: .destructive) {
                    showingClearAllConfirmation = true
                } label: {
                    Label(L10n.Shell.Diagnostics.clearAll.key, systemImage: "trash")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(lifecycleStore.diagnosticsPendingCount == 0)
                .accessibilityLabel(L10n.Shell.Ui.clearAllQueuedBugReports.key)
                .accessibilityIdentifier("bug_reports_clear_all")
            }
            Section(L10n.Shell.Diagnostics.reportAProblemManually.key) {
                AccessibleLabeledTextField(
                    L10n.Shell.Common.title.key,
                    text: $manualTitle
                )
                TextEditor(text: $manualDetail)
                    .frame(minHeight: 120)
                if let message = manualSentMessage {
                    Text(message)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                // GitHub send first (mirror cycle 84, PR #20):
                // the manual report opens as a pre-filled
                // GitHub issue on Kaleaon/Linkpoint-Apple,
                // with the full sanitized report on the
                // clipboard; "Save Local Snapshot" keeps the
                // old queue-only path.
                Button {
                    let reportTitle = resolvedManualTitle
                    guard !reportTitle.isEmpty else {
                        manualSentMessage = "Give the report a title first."
                        return
                    }
                    guard let (payload, launched) = lifecycleStore.createAndSendManualBugReportToGitHub(
                        summary: reportTitle, notes: manualDetail,
                        urlOpener: { url in openURL(url) }
                    ) else {
                        manualSentMessage = "Could not create the report."
                        return
                    }
                    if launched {
                        manualSentMessage = payload.isTruncated
                            ? L10n.Shell.Diagnostics.openedGithubReportCopied.localized(in: locale)
                            : L10n.Shell.Diagnostics.openedGithubPrefilled.localized(in: locale)
                    } else {
                        sharePayload = payload
                        manualSentMessage = "Couldn't open GitHub — the full report is on your clipboard. Use Share to send it another way."
                    }
                    manualTitle = ""
                    manualDetail = ""
                } label: {
                    Label(L10n.Shell.Crash.sendBugReport.key, systemImage: "ladybug")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(L10n.Shell.Ui.sendBugReportToGithub.key)
                .accessibilityIdentifier("manual_bug_send_github")
                Button(L10n.Shell.Diagnostics.saveLocalSnapshot.key) {
                    let reportTitle = resolvedSavedTitle
                    guard !reportTitle.isEmpty else {
                        manualSentMessage = "Give the report a title first."
                        return
                    }
                    lifecycleStore.captureManualBugReport(title: reportTitle, detail: manualDetail)
                    manualSentMessage = "Report queued — it sends with the next flush."
                    manualTitle = ""
                    manualDetail = ""
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("manual_bug_submit")
                // c811: diagnostic-test capture (Android
                // ddcfded6). Button + caption localize; the
                // queued report itself keeps the canonical
                // English title/detail for triage.
                Text(noticeLabels.diagnosticTestMessageText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    lifecycleStore.captureManualBugReport(
                        title: BugReportNoticeLabels.english
                            .diagnosticTestTitle,
                        detail: BugReportNoticeLabels.english
                            .diagnosticTestMessage
                    )
                    lifecycleStore.refreshDiagnosticsState()
                } label: {
                    Label(
                        noticeLabels.diagnosticTestTitleText,
                        systemImage: "stethoscope"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("diagnostic_test_bug_report")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear {
            lifecycleStore.refreshDiagnosticsState()
        }
        .sheet(item: $detailCrashReport) { report in
            CrashDetectedDialog(report: report) { detailCrashReport = nil }
                .linkpointScreenSurface()
        }
        .sheet(item: $sharePayload) { payload in
            CrashReportShareSheet(text: payload.fullMarkdown)
        }
        .confirmationDialog(
            L10n.Shell.Diagnostics.clearAllConfirmTitle.key,
            isPresented: $showingClearAllConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.Shell.Diagnostics.clearAll.key, role: .destructive) {
                lifecycleStore.clearAllBugReports()
            }
            .accessibilityIdentifier("bug_reports_clear_all_confirm")
            Button(L10n.Common.cancel.key, role: .cancel) {}
        } message: {
            Text(L10n.Shell.Diagnostics.clearAllConfirmMessage.key)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Connected.bugReports,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
    }

    private func copyReportMarkdown(_ report: BugReport) {
        let payload = AutoBugReporter.shared.githubPayload(for: report, additionalNotes: "")
        let sanitized = ReportRedactor.redact(payload.fullMarkdown)
        PlatformBridge.copyToClipboard(sanitized)
        githubNotice = L10n.Shell.Diagnostics.copiedMarkdownNotice.localized(in: locale)
    }

    private func shareReport(_ report: BugReport) {
        sharePayload = AutoBugReporter.shared.githubPayload(for: report, additionalNotes: "")
    }

    /// One queued report to GitHub (PR #20): the payload is
    /// built, the full Markdown copied to the pasteboard, the
    /// issue URL opened; when it cannot be opened the share
    /// sheet is offered instead.
    private func sendReportToGitHub(_ report: BugReport) {
        let (payload, launched) = lifecycleStore.sendCrashReportToGitHub(
            report: report, additionalNotes: "",
            urlOpener: { url in openURL(url) }
        )
        if launched {
            if payload.isTruncated {
                githubNotice = L10n.Shell.Diagnostics.openedGithubFingerprintCopied.formatted(in: locale, values: ["v1": report.id])
            } else {
                githubNotice = L10n.Shell.Diagnostics.openedGithubFingerprintMarkdown.formatted(in: locale, values: ["v1": report.id])
            }
        } else {
            sharePayload = payload
            githubNotice = "Couldn't open GitHub — the full report is on your clipboard. Use Share to send it another way."
        }
    }

    private var collectorStatusText: String {
        #if DEBUG
            let override = lifecycleStore.diagnosticsEndpointOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            let endpoint = override.isEmpty ? DiagnosticsSettings.defaultEndpoint : override
        #else
            let endpoint = DiagnosticsSettings.defaultEndpoint
        #endif
        let hasEndpoint = DiagnosticsSettings.isValidEndpoint(endpoint)
        let hasKey = !DiagnosticsSettings.authKey.isEmpty
        if hasEndpoint && hasKey {
            return "Automatic uploads are configured and reports will be sent when the collector is reachable."
        } else if !hasEndpoint && !hasKey {
            return "Collector endpoint and auth key are not configured in this build. Reports stay queued locally (up to \(AutoBugReporter.maxStoredReports)) and can be shared or sent via GitHub."
        } else if !hasEndpoint {
            return "Collector endpoint is not configured or invalid. Reports stay queued locally (up to \(AutoBugReporter.maxStoredReports)) and can be shared or sent via GitHub."
        } else {
            return "Collector auth key is not configured in this build. Reports stay queued locally (up to \(AutoBugReporter.maxStoredReports)) and can be shared or sent via GitHub."
        }
    }

    private static func dateString(epochMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(epochMs) / 1000)
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
