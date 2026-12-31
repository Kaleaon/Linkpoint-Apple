import SwiftUI

/// Native SwiftUI settings screen for per-account L$ spend guardrails
/// (Android PR #1245 parity / G-682-1).
///
/// Reachable from `UnifiedSettingsHubView`, `SessionToolSheet`,
/// `BalanceAndPaymentsView`, and blocked payment/object-buy sheets.
/// Displays today's cumulative outgoing L$ spend and remaining daily
/// allowance, lets signed-in users configure `dailyCapLinden`,
/// `singlePaymentThresholdLinden`, `mode`, and `duplicateWindowSeconds`,
/// persists changes through `LindenSpendGuardrailStore.save`, and
/// provides a Reset to Defaults action.
struct LindenSpendGuardrailsSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    @State private var dailyCapInput = ""
    @State private var singleThresholdInput = ""
    @State private var duplicateWindowInput = ""
    @State private var mode: SpendGuardrailMode = .softWarning
    @State private var savedBannerMessage: String?
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private var activeGridKey: String? {
        commerceInventoryStore.activeGridKey ?? lifecycleStore.lastGridKey
    }

    private var activeAccountName: String? {
        lifecycleStore.signedInDisplayName
    }

    private var accountScope: (gridKey: String, name: String)? {
        LindenSpendGuardrailStore.accountScope(
            gridKey: activeGridKey,
            name: activeAccountName
        )
    }

    private var draftConfig: LindenSpendGuardrailConfig {
        LindenSpendGuardrailConfig(
            dailyCapLinden: LindenSpendGuardrailStore.parseNonNegativeInt(dailyCapInput),
            singlePaymentThresholdLinden: LindenSpendGuardrailStore.parseNonNegativeInt(singleThresholdInput),
            mode: mode,
            duplicateWindowSeconds: LindenSpendGuardrailStore.parseNonNegativeInt(
                duplicateWindowInput,
                fallback: LindenSpendGuardrailConfig.defaultDuplicateWindowSeconds
            )
        ).clamped()
    }

    private var todayOutflowLinden: Int {
        commerceInventoryStore.todaySpendOutflowLinden()
    }

    private var remainingDailyAllowance: Int? {
        LindenSpendGuardrailStore.remainingDailyAllowance(
            dailyCapLinden: draftConfig.dailyCapLinden,
            todayOutflowLinden: todayOutflowLinden
        )
    }

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                formContent
                    .navigationTitle(L10n.Shell.Payment.spendGuardrails.key)
                    .navigationBarTitleDisplayMode(.inline)
            } else {
                formContent
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L10n.Shell.Common.done.key) {
                                dismiss()
                            }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("spend_guardrails_done_button")
                        }
                    }
                    .linkpointSheetChrome(
                        verbatimTitle: "Spend Guardrails",
                        showsDismissButton: false
                    )
            }
        }
        .onAppear {
            loadConfig()
        }
        .onChange(of: activeAccountName) { _, _ in
            loadConfig()
        }
        .onChange(of: activeGridKey) { _, _ in
            loadConfig()
        }
        .destructiveConfirmation($pendingDestructiveAction)
    }

    private var formContent: some View {
        Form {
            summarySection
            limitsSection
            enforcementModeSection
            actionsSection
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .accessibilityIdentifier("spend_guardrails_settings_view")
    }

    private var summarySection: some View {
        Section {
            HStack {
                Text(L10n.Shell.Payment.todaysOutgoingSpend.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("L$ \(ObjectBuySheetLogic.formatLinden(todayOutflowLinden))")
                    .linkpointFont(.headline)
                    .foregroundStyle(.primary)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("spend_guardrails_today_outflow")

            HStack {
                Text(L10n.Shell.Payment.remainingDailyAllowance.key)
                    .linkpointFont(.body)
                    .foregroundStyle(.secondary)
                Spacer()
                if let remaining = remainingDailyAllowance {
                    let exceeded = todayOutflowLinden > draftConfig.dailyCapLinden
                    Text(
                        exceeded
                            ? "L$ 0 (over by L$ \(ObjectBuySheetLogic.formatLinden(todayOutflowLinden - draftConfig.dailyCapLinden)))"
                            : "L$ \(ObjectBuySheetLogic.formatLinden(remaining))"
                    )
                    .linkpointFont(.headline)
                    .foregroundStyle(exceeded ? theme.scheme.error.color : Color.primary)
                } else {
                    Text(L10n.Shell.Payment.noDailyCapSet.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("spend_guardrails_remaining_allowance")

            if let scope = accountScope {
                Text(
                    L10n.Shell.Payment.limitsSavedPerAccount.formatted(
                        in: locale,
                        values: [
                            "name": scope.name,
                            "grid": scope.gridKey,
                        ]
                    )
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            } else {
                // ThemedInline adoption
                // (c1182): signed-out notice
                // via adoptionPlan
                // (.warning assertive,
                // override kept), no bottom
                // action; incumbent default
                // .footnote explicit (host
                // default .subheadline);
                // banner identifier kept.
                let signedOutNoticePlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: "Sign in to an account to configure and save L$ spend guardrails.",
                    tone: signedOutNoticePlan.tone,
                    announcementOverride:
                        signedOutNoticePlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("spend_guardrails_signed_out_notice")
            }
        } header: {
            Text(L10n.Shell.Payment.todaysActivityHeader.key)
        }
    }

    private var limitsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Shell.Payment.dailyCapDisabledLabel.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                TextField("0", text: $dailyCapInput)
                    .keyboardType(.numberPad)
                    .disabled(accountScope == nil)
                    .frame(minHeight: 44)
                    .accessibilityLabel(L10n.Shell.Payment.dailyCapA11y.key)
                    .accessibilityIdentifier("spend_guardrails_daily_cap_field")
                    // Bevel per-field adoption
                    // (mirror cycle 1272): the
                    // spend guardrails daily
                    // cap field takes the
                    // s2066 text-field bevel
                    // host (sunken, rimless),
                    // applied on the field
                    // control, caption and
                    // sibling limit fields
                    // outside. One hundred
                    // eighty-second per-field
                    // adoption site, fifteenth
                    // plain-field census gap
                    // after the labeled census
                    // completed at 144 opt-in
                    // call sites (s2250
                    // notecard editor body
                    // fourteenth; AO rename
                    // and Graphics preset-name
                    // alert fields deferred,
                    // system alert chrome).
                    // Enabled forwarded from
                    // accountScope != nil,
                    // matching the disabled
                    // gate above; theme env
                    // already present. The
                    // s2063 gate keeps non-
                    // skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // overlay decorative and
                    // hit-test-transparent,
                    // caption, binding,
                    // keyboard, disabled gate,
                    // frame and accessibility
                    // untouched.
                    .textFieldWellBevelHost(
                        enabled: accountScope != nil,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Shell.Payment.singlePaymentLimitDisabledLabel.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                TextField("0", text: $singleThresholdInput)
                    .keyboardType(.numberPad)
                    .disabled(accountScope == nil)
                    .frame(minHeight: 44)
                    .accessibilityLabel(L10n.Shell.Payment.singlePaymentLimitA11y.key)
                    .accessibilityIdentifier("spend_guardrails_single_limit_field")
                    // Bevel per-field adoption
                    // (session 2251): the
                    // spend guardrails single-
                    // payment limit field
                    // takes the s2066 text-
                    // field bevel host
                    // (sunken, rimless),
                    // applied on the field
                    // control, caption and
                    // sibling limit fields
                    // outside. One hundred
                    // eighty-third per-field
                    // adoption site, sixteenth
                    // plain-field census gap
                    // after the labeled census
                    // completed at 144 opt-in
                    // call sites (mirror cycle
                    // 1272 daily cap fifteenth;
                    // AO rename and Graphics
                    // preset-name alert fields
                    // deferred, system alert
                    // chrome). Enabled
                    // forwarded from
                    // accountScope != nil,
                    // matching the disabled
                    // gate above; theme env
                    // already present. The
                    // s2063 gate keeps non-
                    // skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // overlay decorative and
                    // hit-test-transparent,
                    // caption, binding,
                    // keyboard, disabled gate,
                    // frame and accessibility
                    // untouched.
                    .textFieldWellBevelHost(
                        enabled: accountScope != nil,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Shell.Payment.duplicateWindowDisabledLabel.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                TextField(
                    "\(LindenSpendGuardrailConfig.defaultDuplicateWindowSeconds)",
                    text: $duplicateWindowInput
                )
                .keyboardType(.numberPad)
                .disabled(accountScope == nil)
                .frame(minHeight: 44)
                .accessibilityLabel(L10n.Shell.Payment.duplicateWindowA11y.key)
                .accessibilityIdentifier("spend_guardrails_duplicate_window_field")
                // Bevel per-field adoption
                // (mirror cycle 1273): the
                // spend guardrails
                // duplicate-window field
                // takes the s2066 text-
                // field bevel host
                // (sunken, rimless),
                // applied on the field
                // control, caption and
                // sibling limit fields
                // outside. One hundred
                // eighty-fourth per-field
                // adoption site,
                // seventeenth plain-field
                // census gap after the
                // labeled census completed
                // at 144 opt-in call sites
                // (session 2251 single
                // limit sixteenth; AO
                // rename and Graphics
                // preset-name alert fields
                // deferred, system alert
                // chrome). Enabled
                // forwarded from
                // accountScope != nil,
                // matching the disabled
                // gate above; theme env
                // already present. The
                // s2063 gate keeps non-
                // skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // overlay decorative and
                // hit-test-transparent,
                // caption, binding,
                // keyboard, disabled gate,
                // frame and accessibility
                // untouched.
                .textFieldWellBevelHost(
                    enabled: accountScope != nil,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)
            }
        } header: {
            Text(L10n.Shell.Payment.spendLimitsHeader.key)
        } footer: {
            Text(
                L10n.Shell.Payment.spendLimitsFooter.formatted(
                    in: locale,
                    values: [
                        "maxLinden": ObjectBuySheetLogic.formatLinden(LindenSpendGuardrailConfig.maxLindenLimit),
                        "maxSeconds": "\(LindenSpendGuardrailConfig.maxDuplicateWindowSeconds)",
                    ]
                )
            )
            .linkpointFont(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private var enforcementModeSection: some View {
        Section {
            AccessibleRadioRow(
                title: "Soft warning",
                isSelected: mode == .softWarning,
                onSelect: {
                    mode = .softWarning
                    savedBannerMessage = nil
                },
                summary: "Show a warning banner and require explicit confirmation before sending.",
                enabled: accountScope != nil
            )
            .accessibilityIdentifier("spend_guardrails_mode_soft")

            AccessibleRadioRow(
                title: "Hard block",
                isSelected: mode == .hardBlock,
                onSelect: {
                    mode = .hardBlock
                    savedBannerMessage = nil
                },
                summary: "Block payments and object purchases that exceed your daily or single-payment limit.",
                enabled: accountScope != nil
            )
            .accessibilityIdentifier("spend_guardrails_mode_hard")
        } header: {
            Text(L10n.Shell.Payment.enforcementModeHeader.key)
        }
    }

    private var actionsSection: some View {
        Section {
            if let savedBannerMessage {
                // ThemedInline adoption
                // (s2120): saved banner,
                // .status neutral polite
                // via adoptionPlan, no
                // bottom action;
                // incumbent default
                // .footnote explicit
                // (host default
                // .subheadline); banner
                // identifier kept. Last
                // census site in file.
                let savedBannerPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .status,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: savedBannerMessage,
                    tone: savedBannerPlan.tone,
                    announcementOverride:
                        savedBannerPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("spend_guardrails_saved_banner")
            }

            Button {
                saveConfig()
            } label: {
                Text(L10n.Shell.Payment.saveSpendGuardrails.key)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(accountScope == nil)
            .accessibilityIdentifier("spend_guardrails_save_button")

            Button(role: .destructive) {
                pendingDestructiveAction = PendingDestructiveAction.fromPolicy(.resetSpendGuardrails) {
                    resetToDefaults()
                }
            } label: {
                Text(L10n.Shell.Payment.resetToDefaults.key)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(accountScope == nil)
            .accessibilityIdentifier("spend_guardrails_reset_button")
        }
    }

    private func loadConfig() {
        let loaded = LindenSpendGuardrailStore.load(
            gridKey: activeGridKey,
            name: activeAccountName
        )
        applyToFields(loaded)
        savedBannerMessage = nil
    }

    private func applyToFields(_ config: LindenSpendGuardrailConfig) {
        let clamped = config.clamped()
        dailyCapInput = "\(clamped.dailyCapLinden)"
        singleThresholdInput = "\(clamped.singlePaymentThresholdLinden)"
        duplicateWindowInput = "\(clamped.duplicateWindowSeconds)"
        mode = clamped.mode
    }

    private func saveConfig() {
        guard accountScope != nil else { return }
        let safe = draftConfig
        LindenSpendGuardrailStore.save(
            safe,
            gridKey: activeGridKey,
            name: activeAccountName
        )
        applyToFields(safe)
        savedBannerMessage = "Spend guardrails saved."
    }

    private func resetToDefaults() {
        guard accountScope != nil else { return }
        let defaults = LindenSpendGuardrailConfig()
        LindenSpendGuardrailStore.save(
            defaults,
            gridKey: activeGridKey,
            name: activeAccountName
        )
        applyToFields(defaults)
        savedBannerMessage = "Spend guardrails reset to defaults."
    }
}
