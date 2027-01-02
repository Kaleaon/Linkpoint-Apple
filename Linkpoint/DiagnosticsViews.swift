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

import Foundation
import SwiftUI

struct BugReportsView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    var embeddedInNavigationStack: Bool = false
    /// Diagnostics ARC snapshot fed by the host that owns
    /// the live scene (mirror cycle 1003, landing the
    /// cycle-1002 stage). Nil — the login-host default —
    /// shows the section's unavailable row rather than
    /// fabricated zeroes; no environment object is assumed
    /// here, so hosts without RenderingSettingsStore
    /// cannot crash on this mount.
    var arcSummary: AvatarComplexitySummary? = nil
    var onArcRefresh: (() -> Void)? = nil
    /// Live-scene ARC feed (session 1876): hosts holding
    /// RenderingSettingsStore pass a provider instead of a
    /// precomputed value, so the O(prims) snapshot runs
    /// once when this sheet appears and again only on the
    /// explicit refresh tap — never in `body`, never
    /// polled. Nil (the login host) keeps the unavailable
    /// row; no environment object is assumed here.
    var arcSummaryProvider:
        (() -> AvatarComplexitySummary?)? = nil
    @State private var displayedArcSummary:
        AvatarComplexitySummary?
    @State private var hasLoadedArcSummary = false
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

    private var arcRefreshAction: (() -> Void)? {
        guard arcSummaryProvider != nil
            || onArcRefresh != nil
        else { return nil }
        return { refreshArcSummary() }
    }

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
            .diagnosticsLastFlushOutcome {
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
            Section {
                DiagnosticsArcHostSectionView(
                    summary: hasLoadedArcSummary
                        ? displayedArcSummary
                        : arcSummary,
                    onRefresh: arcRefreshAction
                )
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
                    // Bevel per-field adoption
                    // (session 2187): the
                    // diagnostics endpoint
                    // override well takes the
                    // s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, the
                    // field carries no
                    // disabled gate), host on
                    // the field control inside
                    // the min-height frame,
                    // caption label outside
                    // the overlay, per field
                    // not to the section. The
                    // s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is
                    // decorative and
                    // hit-test-transparent,
                    // label, endpoint binding
                    // and autocorrection /
                    // autocapitalization
                    // modifiers untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Diagnostics.endpointOverrideEmptyDefault.key,
                        text: Binding(
                            get: { lifecycleStore.diagnosticsEndpointOverride },
                            set: { lifecycleStore.setDiagnosticsEndpointOverride($0) }
                        ),
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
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
                // Bevel per-field adoption
                // (session 2188): the
                // manual report title
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, the
                // field carries no
                // disabled gate), host on
                // the field control inside
                // the min-height frame,
                // caption label outside
                // the overlay, per field
                // not to the section. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is
                // decorative and
                // hit-test-transparent,
                // label, title binding
                // and detail editor /
                // send actions untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Common.title.key,
                    text: $manualTitle,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                TextEditor(text: $manualDetail)
                    .frame(minHeight: 120)
                    // Bevel per-field adoption
                    // (mirror cycle 1271): the
                    // manual report detail
                    // editor takes the s2066
                    // text-field bevel host
                    // (sunken, rimless),
                    // applied on the editor
                    // control, section caption
                    // outside. One hundred
                    // eightieth per-field
                    // adoption site, thirteenth
                    // plain-field census gap
                    // after the labeled census
                    // completed at 144 opt-in
                    // call sites (c1266 abuse
                    // coordinate, s2243 radar
                    // IM, c1267 local chat
                    // input, s2244 custom
                    // channel, s2245 crash
                    // notes, c1268 EEP preset
                    // name, s2246 inventory
                    // picker search, c1269
                    // Director focus-distance,
                    // s2247 inventory properties
                    // name, c1270 inventory
                    // properties description,
                    // s2248 inventory properties
                    // sale price, s2249 abuse
                    // report details first; AO
                    // rename and Graphics
                    // preset-name alert fields
                    // deferred, system alert
                    // chrome). Enabled true:
                    // no disabled gate on the
                    // editor; theme env already
                    // present. The s2063 gate
                    // keeps non-skeuomorph
                    // packs unchanged (host nil
                    // on shipped packs, G-544-1);
                    // overlay decorative and
                    // hit-test-transparent,
                    // binding, frame and send
                    // actions untouched.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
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
            if arcSummaryProvider != nil
                && !hasLoadedArcSummary {
                refreshArcSummary()
            }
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

    /// Recompute the ARC snapshot from the host provider
    /// (session 1876). A nil result is kept as loaded so
    /// the section shows its unavailable row until the
    /// resident taps refresh; it never falls back to a
    /// stale precomputed summary.
    private func refreshArcSummary() {
        if let arcSummaryProvider {
            displayedArcSummary = arcSummaryProvider()
            hasLoadedArcSummary = true
        } else {
            onArcRefresh?()
        }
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

// Mirror cycle 1000 stage, landed cycle 1001 (iOS): diagnostics-sheet ARC caller
// presentation over AvatarComplexitySummary (s1869, 6d6acbdd).
// Appended to Linkpoint/DiagnosticsViews.swift
// (already in pbxproj; no new file). The diagnostics host owns
// sheet presentation, safe areas, and supplying a fresh summary
// snapshot; this section never polls, never claims a controller
// slot, and invents no localization keys — labels are host-fed
// so per-locale resolution stays with the catalog owner.


/// Host-supplied labels for the diagnostics ARC section.
/// English defaults only; no new catalog keys are invented.
struct DiagnosticsArcLabels {
    var title = "Avatar Rendering Cost"
    var unavailable = "No avatar complexity data yet"
    var nearbyAvatars = "Nearby avatars"
    var totalNearbyArc = "Total nearby ARC"
    var selfArc = "Your ARC"
    var jellyDolls = "JellyDolls"
    var overLimit = "Over limit"
    var complexityLimit = "Complexity limit"
    var unlimited = "Unlimited"
    var topHeaviest = "Heaviest nearby"
    var selfBadge = "You"
    var jellyBadge = "JellyDoll"
    var overBadge = "Over limit"
    var crasherBadge = "Crasher spike"
    var attachments = "attachments"
    var triangles = "tris"
}

/// One label/value row of the diagnostics ARC section.
struct DiagnosticsArcRow: Equatable, Sendable {
    let identifier: String
    let label: String
    let value: String
}

/// One top-heaviest avatar row, badges in fixed order:
/// self, JellyDoll, over-limit, crasher spike.
struct DiagnosticsArcTopRow: Equatable, Sendable {
    let identifier: String
    let avatarId: UUID
    let scoreText: String
    let detailText: String
    let badges: [String]
}

/// Pure presentation for the diagnostics ARC section.
/// A nil summary, or one with no data, yields only the
/// unavailable state — never fabricated zeroes presented
/// as measured telemetry.
struct DiagnosticsArcPresentation: Equatable, Sendable {
    let title: String
    let unavailableText: String?
    let rows: [DiagnosticsArcRow]
    let topTitle: String?
    let topRows: [DiagnosticsArcTopRow]

    static func make(
        summary: AvatarComplexitySummary?,
        labels: DiagnosticsArcLabels = DiagnosticsArcLabels(),
        locale: Locale = .current
    ) -> DiagnosticsArcPresentation {
        guard let summary, summary.hasAnyData else {
            return DiagnosticsArcPresentation(
                title: labels.title,
                unavailableText: labels.unavailable,
                rows: [],
                topTitle: nil,
                topRows: []
            )
        }
        var rows: [DiagnosticsArcRow] = [
            DiagnosticsArcRow(
                identifier: "diagnostics_arc_nearby_row",
                label: labels.nearbyAvatars,
                value: format(Int64(summary.nearbyAvatarCount), locale)
            ),
            DiagnosticsArcRow(
                identifier: "diagnostics_arc_total_row",
                label: labels.totalNearbyArc,
                value: format(summary.totalNearbyArc, locale)
            ),
        ]
        if let selfArc = summary.selfArc {
            rows.append(DiagnosticsArcRow(
                identifier: "diagnostics_arc_self_row",
                label: labels.selfArc,
                value: format(Int64(selfArc), locale)
            ))
        }
        rows.append(DiagnosticsArcRow(
            identifier: "diagnostics_arc_jelly_row",
            label: labels.jellyDolls,
            value: format(Int64(summary.jellyDollCount), locale)
        ))
        rows.append(DiagnosticsArcRow(
            identifier: "diagnostics_arc_over_row",
            label: labels.overLimit,
            value: format(Int64(summary.overLimitCount), locale)
        ))
        rows.append(DiagnosticsArcRow(
            identifier: "diagnostics_arc_limit_row",
            label: labels.complexityLimit,
            value: summary.maxComplexityLimit > 0
                ? format(Int64(summary.maxComplexityLimit), locale)
                : labels.unlimited
        ))
        let topRows = summary.topHeaviestAvatars.map { entry in
            var badges: [String] = []
            if entry.isSelf { badges.append(labels.selfBadge) }
            if entry.isJellyDoll { badges.append(labels.jellyBadge) }
            if entry.isOverLimit { badges.append(labels.overBadge) }
            if entry.isCrasherSpike {
                badges.append(labels.crasherBadge)
            }
            return DiagnosticsArcTopRow(
                identifier:
                    "diagnostics_arc_top_\(entry.avatarId.uuidString)",
                avatarId: entry.avatarId,
                scoreText: format(Int64(entry.score), locale),
                detailText:
                    "\(format(Int64(entry.attachmentCount), locale)) "
                    + "\(labels.attachments) · "
                    + "\(format(Int64(entry.triangleEstimate), locale)) "
                    + labels.triangles,
                badges: badges
            )
        }
        return DiagnosticsArcPresentation(
            title: labels.title,
            unavailableText: nil,
            rows: rows,
            topTitle: topRows.isEmpty ? nil : labels.topHeaviest,
            topRows: topRows
        )
    }

    private static func format(_ value: Int64, _ locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        return formatter.string(from: NSNumber(value: value))
            ?? "\(value)"
    }
}

/// Diagnostics-sheet ARC section. Single-window iOS sheet
/// parameters: 44pt minimum row height for touch targets,
/// host owns safe-area insets and sheet detents, no polling
/// or background work — the host feeds each fresh snapshot.
struct DiagnosticsArcSectionView: View {
    let presentation: DiagnosticsArcPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(presentation.title)
                .linkpointFont(.headline)
                .accessibilityIdentifier("diagnostics_arc_title")
            if let unavailableText = presentation.unavailableText {
                Text(unavailableText)
                    .linkpointFont(.caption)
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier(
                        "diagnostics_arc_unavailable"
                    )
            }
            ForEach(presentation.rows, id: \.identifier) { row in
                HStack {
                    Text(row.label)
                    Spacer(minLength: 8)
                    Text(row.value).monospacedDigit()
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(row.identifier)
            }
            if let topTitle = presentation.topTitle {
                Text(topTitle)
                    .linkpointFont(.subheadline)
                    .accessibilityIdentifier("diagnostics_arc_top_title")
            }
            ForEach(presentation.topRows, id: \.identifier) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(row.scoreText)
                            .linkpointFont(.body, weight: .bold)
                            .monospacedDigit()
                        Spacer(minLength: 8)
                        Text(row.detailText)
                            .linkpointFont(.caption)
                            .monospacedDigit()
                    }
                    if !row.badges.isEmpty {
                        Text(row.badges.joined(separator: " · "))
                            .linkpointFont(.caption2)
                    }
                }
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(row.identifier)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("diagnostics_arc_section")
    }
}

// Mirror cycle 1003 (iOS): diagnostics ARC host wiring,
// landing the cycle-1002 stage over the cycle-1000/1001
// DiagnosticsArcSectionView, which landed unmounted.
// Callers holding RenderingSettingsStore pass
// DiagnosticsArcHostSnapshot.summary(prims: snapshot.prims,
// selfAvatarLocalId: snapshot.selfAvatarLocalId,
// selfReport: store.resolvedSelfAvatarComplexity,
// maxComplexityLimit: store.effectiveMaxAvatarComplexity)
// computed when the sheet is presented — never per frame,
// never polled, no background work. iOS parameters:
// single-window sheet, 44pt touch rows via the landed
// section view, host owns safe areas/detents, refresh is
// an explicit tap only. No localization keys invented;
// labels stay host-fed. UNVERIFIED-ON-APPLE.

/// Builds the diagnostics ARC summary snapshot the host
/// feeds to `DiagnosticsArcSectionView`. Pure value math
/// over already-evaluated reports, plus one prim-scene
/// convenience that reuses the landed calculator exactly
/// as `evaluateSelf` does (same attachment grouping, same
/// default triangle estimates unless the host supplies a
/// mesh-aware lookup).
enum DiagnosticsArcHostSnapshot {
    /// Deduplicates nearby reports by avatarId — a scene
    /// snapshot can briefly carry two prims for one avatar
    /// during a region crossing — keeping the highest
    /// score, then the highest triangle estimate, then the
    /// first report seen. Returns nil when there is no
    /// nearby report and no self report, matching
    /// `AvatarComplexitySummary.fromReports`.
    static func summary(
        nearbyReports: [AvatarComplexityReport],
        selfReport: AvatarComplexityReport?,
        maxComplexityLimit: Int =
            AvatarComplexityCalculator.defaultMaxComplexity
    ) -> AvatarComplexitySummary? {
        var byAvatarId: [UUID: AvatarComplexityReport] = [:]
        for report in nearbyReports {
            guard let existing = byAvatarId[report.avatarId]
            else {
                byAvatarId[report.avatarId] = report
                continue
            }
            if report.score > existing.score
                || (report.score == existing.score
                    && report.triangleEstimate
                        > existing.triangleEstimate) {
                byAvatarId[report.avatarId] = report
            }
        }
        return AvatarComplexitySummary.fromReports(
            nearbyReports: byAvatarId,
            selfReport: selfReport,
            maxComplexityLimit: maxComplexityLimit
        )
    }

    /// Connected-gated prim-scene summary (session 1876):
    /// a disconnected snapshot yields nil — the section's
    /// unavailable row — even when a stale self report is
    /// still cached, matching `resolvedSelfAvatarComplexity`
    /// returning nil while disconnected. Connected input
    /// delegates to the prim-scene summary below.
    static func summary(
        isConnected: Bool,
        prims: [WorldRenderPrim],
        selfAvatarLocalId: Int64?,
        selfReport: AvatarComplexityReport?,
        maxComplexityLimit: Int =
            AvatarComplexityCalculator.defaultMaxComplexity
    ) -> AvatarComplexitySummary? {
        guard isConnected else { return nil }
        return summary(
            prims: prims,
            selfAvatarLocalId: selfAvatarLocalId,
            selfReport: selfReport,
            maxComplexityLimit: maxComplexityLimit
        )
    }

    /// Evaluates every avatar prim in a live-scene snapshot
    /// (self included, so the top-heaviest list can badge
    /// the resident, matching Android's nearby map) and
    /// summarises the result. When the host has no fresher
    /// self report, the evaluated self prim's report stands
    /// in so the self row is not lost. Call this when the
    /// diagnostics sheet appears or on an explicit refresh
    /// tap — it is O(prims) and must not run per frame.
    static func summary(
        prims: [WorldRenderPrim],
        selfAvatarLocalId: Int64?,
        selfReport: AvatarComplexityReport?,
        maxComplexityLimit: Int =
            AvatarComplexityCalculator.defaultMaxComplexity,
        triangleLookup: ((WorldRenderPrim) -> Int)? = nil
    ) -> AvatarComplexitySummary? {
        let grouped =
            AvatarComplexityCalculator.bodyAttachmentsByOwner(
                in: prims
            )
        var reports: [AvatarComplexityReport] = []
        var evaluatedSelf: AvatarComplexityReport?
        for prim in prims where prim.isAvatar {
            let isSelf = prim.isSelfAvatar
                || (selfAvatarLocalId != nil
                    && prim.localId == selfAvatarLocalId)
            let report = AvatarComplexityCalculator.evaluate(
                avatar: prim,
                bodyAttachments: grouped[prim.localId] ?? [],
                triangleLookup: triangleLookup ?? { candidate in
                    AvatarComplexityCalculator
                        .defaultTriangleEstimate(for: candidate)
                },
                maxComplexity: maxComplexityLimit,
                isSelf: isSelf
            )
            reports.append(report)
            if isSelf, evaluatedSelf == nil {
                evaluatedSelf = report
            }
        }
        return summary(
            nearbyReports: reports,
            selfReport: selfReport ?? evaluatedSelf,
            maxComplexityLimit: maxComplexityLimit
        )
    }
}

/// Host mount for the diagnostics ARC section: resolves the
/// presentation in the sheet's locale and offers an
/// explicit refresh tap only when the host supplies one.
/// No polling, no lifecycle observers — a backgrounded app
/// does no ARC work for a sheet nobody is looking at.
struct DiagnosticsArcHostSectionView: View {
    let summary: AvatarComplexitySummary?
    var labels = DiagnosticsArcLabels()
    var refreshLabel = "Refresh"
    var onRefresh: (() -> Void)?

    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DiagnosticsArcSectionView(
                presentation: DiagnosticsArcPresentation.make(
                    summary: summary,
                    labels: labels,
                    locale: locale
                )
            )
            if let onRefresh {
                Button {
                    onRefresh()
                } label: {
                    Label(
                        refreshLabel,
                        systemImage: "arrow.clockwise"
                    )
                    .frame(minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier(
                    "diagnostics_arc_refresh"
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
