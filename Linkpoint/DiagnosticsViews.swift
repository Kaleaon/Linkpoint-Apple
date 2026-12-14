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
    @Environment(\.locale) private var locale
    @State private var manualTitle = ""
    @State private var manualDetail = ""
    @State private var manualSentMessage: String?
    /// The share-sheet fallback when a GitHub URL cannot be
    /// opened (mirror cycle 84, PR #20).
    @State private var sharePayload: GitHubIssuePayload?
    @State private var githubNotice: String?

    var body: some View {
        List {
            Section(L10n.Shell.Common.status.key) {
                Text(AppLocalization.string("diagnostics.queued_reports_count", locale: locale, placeholders: ["count": "\(lifecycleStore.diagnosticsPendingCount)"]))
                Text(lifecycleStore.diagnosticsLastFlush)
                    .foregroundStyle(.secondary)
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
                        VStack(alignment: .leading, spacing: 4) {
                            Text(report.title)
                                .linkpointFont(.body)
                            Text("\(report.kind.rawValue) · \(Self.dateString(epochMs: report.epochMs))")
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
                            .accessibilityLabel("Send bug report \(report.title) to GitHub")
                            .accessibilityIdentifier("bug_card_send_github_\(report.id)")
                            if report.kind == .crash {
                                Button(L10n.Shell.Common.details.key) {
                                    lifecycleStore.reopenCrashPrompt(reportId: report.id)
                                }
                                .frame(minHeight: 44)
                                .linkpointEntityActionLabel(
                                    action: L10n.Shell.Common.details.localized(in: locale),
                                    entity: report.title,
                                    fallbackEntity: "crash report"
                                )
                                .accessibilityIdentifier("login_review_crash_button")
                            }
                        }
                    }
                }
                Button(L10n.Shell.Diagnostics.sendNow.key) {
                    lifecycleStore.flushBugReports()
                }
                .disabled(lifecycleStore.diagnosticsPendingCount == 0)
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
                    guard !manualTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        manualSentMessage = "Give the report a title first."
                        return
                    }
                    guard let (payload, launched) = lifecycleStore.createAndSendManualBugReportToGitHub(
                        summary: manualTitle, notes: manualDetail,
                        urlOpener: { url in openURL(url) }
                    ) else {
                        manualSentMessage = "Could not create the report."
                        return
                    }
                    if launched {
                        manualSentMessage = payload.isTruncated
                            ? "Opened GitHub issue on Kaleaon/Linkpoint-Apple (full report copied to clipboard)."
                            : "Opened pre-filled GitHub issue on Kaleaon/Linkpoint-Apple."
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
                .accessibilityLabel("Send bug report to GitHub")
                .accessibilityIdentifier("manual_bug_send_github")
                Button(L10n.Shell.Diagnostics.saveLocalSnapshot.key) {
                    guard !manualTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        manualSentMessage = "Give the report a title first."
                        return
                    }
                    lifecycleStore.captureManualBugReport(title: manualTitle, detail: manualDetail)
                    manualSentMessage = "Report queued — it sends with the next flush."
                    manualTitle = ""
                    manualDetail = ""
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("manual_bug_submit")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear {
            lifecycleStore.refreshDiagnosticsState()
        }
        .sheet(item: $sharePayload) { payload in
            CrashReportShareSheet(text: payload.fullMarkdown)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Connected.bugReports,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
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
            githubNotice = payload.isTruncated
                ? "Opened GitHub issue for \(report.id) (full report copied to clipboard)."
                : "Opened GitHub issue for \(report.id) (full Markdown copied)."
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
