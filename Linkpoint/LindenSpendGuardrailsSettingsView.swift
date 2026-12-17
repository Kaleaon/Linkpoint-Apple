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

    @State private var dailyCapInput = ""
    @State private var singleThresholdInput = ""
    @State private var duplicateWindowInput = ""
    @State private var mode: SpendGuardrailMode = .softWarning
    @State private var savedBannerMessage: String?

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
                    .navigationTitle("Spend Guardrails")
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
                Text("Today's outgoing L$ spend")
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
                Text("Remaining daily allowance")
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
                    Text("No daily cap set")
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("spend_guardrails_remaining_allowance")

            if let scope = accountScope {
                Text("Limits are saved per account for \(scope.name) (\(scope.gridKey)).")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                AccessibleStatusBanner(
                    "Sign in to an account to configure and save L$ spend guardrails.",
                    role: .warning
                )
                .accessibilityIdentifier("spend_guardrails_signed_out_notice")
            }
        } header: {
            Text("Today's Activity")
        }
    }

    private var limitsSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Daily L$ cap (0 = disabled)")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                TextField("0", text: $dailyCapInput)
                    .keyboardType(.numberPad)
                    .disabled(accountScope == nil)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Daily L$ cap")
                    .accessibilityIdentifier("spend_guardrails_daily_cap_field")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Single-payment limit (0 = disabled)")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                TextField("0", text: $singleThresholdInput)
                    .keyboardType(.numberPad)
                    .disabled(accountScope == nil)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Single-payment limit")
                    .accessibilityIdentifier("spend_guardrails_single_limit_field")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Duplicate-payment window in seconds (0 = disabled)")
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                TextField(
                    "\(LindenSpendGuardrailConfig.defaultDuplicateWindowSeconds)",
                    text: $duplicateWindowInput
                )
                .keyboardType(.numberPad)
                .disabled(accountScope == nil)
                .frame(minHeight: 44)
                .accessibilityLabel("Duplicate-payment window in seconds")
                .accessibilityIdentifier("spend_guardrails_duplicate_window_field")
            }
        } header: {
            Text("Spend Limits")
        } footer: {
            Text(
                "Set a limit to 0 to disable it. Daily and single-payment limits cap at L$ "
                    + "\(ObjectBuySheetLogic.formatLinden(LindenSpendGuardrailConfig.maxLindenLimit)); "
                    + "duplicate windows cap at \(LindenSpendGuardrailConfig.maxDuplicateWindowSeconds) seconds."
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
            Text("Enforcement Mode")
        }
    }

    private var actionsSection: some View {
        Section {
            if let savedBannerMessage {
                AccessibleStatusBanner(savedBannerMessage, role: .status)
                    .accessibilityIdentifier("spend_guardrails_saved_banner")
            }

            Button {
                saveConfig()
            } label: {
                Text("Save Spend Guardrails")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(accountScope == nil)
            .accessibilityIdentifier("spend_guardrails_save_button")

            Button(role: .destructive) {
                resetToDefaults()
            } label: {
                Text("Reset to Defaults")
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
