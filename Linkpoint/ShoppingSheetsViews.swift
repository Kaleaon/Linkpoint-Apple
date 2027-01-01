// Linkpoint for iOS — shopping sheet + contents actions views
// (mirror cycle 463, Android PR #117B shell half).
//
// Android ObjectBuySheet.kt (dedicated purchase-preview modal
// shared by WorldActionSheet + ObjectDetailsDialog) and the
// BuildStudioSheet CONTENTS actions, translated to iOS
// parameters: a SwiftUI sheet (touch, safe areas, 44pt
// targets), no hardcoded colours (semantic system colours —
// Android test forbids hex Color(...) + CircularProgressIndicator;
// iOS uses ProgressView), polite live region on the balance
// strip / status line (Android linkpointPoliteStatus).
//
// HONEST WIRING: iOS has no WorldActionSheet/ObjectDetailsDialog
// or BuildStudio surface and no base requestTaskInventory /
// refreshBalance-for-buy / buyObjectAsync / copyTaskInventory /
// wearFolderOutfitItems / removeTaskInventoryItem verbs
// (D342.1, G-462-1). These views are callback-driven: the
// caller supplies contents/balance and the onAppear/confirm
// actions; until the session layer wires them, no purchase,
// copy, wear or delete is performed or faked here.
// UNVERIFIED-ON-APPLE: no Xcode here.

import SwiftUI

/// Purchase-preview sheet. On appear the caller must request
/// task inventory + refresh balance (Android LaunchedEffect);
/// confirm dispatches buyObjectAsync via `onConfirmBuy`, which
/// returns the result for feedback/dismiss handling.
struct ObjectBuySheetView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    let objectName: String
    let saleType: Int
    let saleTypeLabel: String
    let salePrice: Int
    let balance: Int?
    /// nil = loading, [] = none reported.
    let contents: [ShoppingTaskItem]?
    var buyCurrencyURL: String?
    var gridKey: String?
    var fetchCurrencyQuote: ((Int) async -> LindeXQuoteState)?
    var objectId: UUID?
    var spendGuardrailConfig: LindenSpendGuardrailConfig = LindenSpendGuardrailConfig()
    var spendGuardrailLedger: [PaymentNotice] = []
    var onOpenSpendGuardrails: (() -> Void)?
    let onAppearRequest: () -> Void
    var onRefreshBalance: () -> Void = {}
    let onConfirmBuy: () async -> BuyObjectResult
    let onPurchased: (String) -> Void
    let onDismiss: () -> Void

    @State private var submitting = false
    @State private var feedbackError: String?
    @State private var lateInsufficientBalance = false
    @State private var browserTripOutstanding = false
    @State private var lindeXQuoteState: LindeXQuoteState = .idle
    @State private var spendGuardrailAcknowledged = false
    @State private var spendGate = LindenSpendGateCoordinator()

    private var isBusy: Bool {
        submitting || spendGate.isAuthorizing
    }

    private var price: Int { ObjectBuySheetLogic.clampedPrice(salePrice) }
    private var shortfallAmount: Int? {
        BuyLindenShortfallPolicy.shortfall(price: price, balance: balance)
    }

    private var unaffordable: Bool {
        ObjectBuySheetLogic.isUnaffordable(balance: balance, price: price)
    }

    private var spendGateRequest: LindenSpendGateRequest {
        LindenSpendGateRequest(
            amountLinden: price,
            currentBalance: balance,
            targetId: objectId,
            targetName: objectName,
            ledger: spendGuardrailLedger,
            config: spendGuardrailConfig,
            acknowledged: spendGuardrailAcknowledged,
            requireKnownBalance: false,
            biometricReason: LindenSpendGateCoordinator.biometricPromptReason(
                amountLinden: price,
                actionLabel: "purchase"
            )
        )
    }

    private var spendGateEvaluation: LindenSpendGateEvaluation {
        spendGate.evaluate(spendGateRequest)
    }

    private var spendGuardrailGate: SpendGuardrailSheetGate {
        spendGateEvaluation.guardrailGate
    }

    private var buyLindenOffer: BuyLindenOffer? {
        BuyLindenShortfallPolicy.objectBuyOffer(
            unaffordable: unaffordable,
            lateInsufficientBalance: lateInsufficientBalance,
            rawBuyCurrencyURL: buyCurrencyURL
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                ledgerCard
                contentsSection
                deliveryLine
                if unaffordable {
                    insufficientBanner
                    if let offer = buyLindenOffer,
                       offer.placement == .objectBuyShortfallCard {
                        LindeXQuoteInlineView(
                            state: lindeXQuoteState,
                            accessibilityIdentifier: "object_buy_lindex_quote"
                        )
                        BuyLindenShortfallButton(
                            offer: offer,
                            isDisabled: browserTripOutstanding
                        ) {
                            launchBuyLinden(offer)
                        }
                    }
                }
                spendGuardrailSection
                if let feedbackError {
                    Text(feedbackError)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        .linkpointPoliteStatus(feedbackError)
                    if let offer = buyLindenOffer,
                       offer.placement == .objectBuyLateFeedback {
                        LindeXQuoteInlineView(
                            state: lindeXQuoteState,
                            accessibilityIdentifier: "object_buy_late_lindex_quote"
                        )
                        BuyLindenShortfallButton(
                            offer: offer,
                            isDisabled: browserTripOutstanding
                        ) {
                            launchBuyLinden(offer)
                        }
                    }
                }
                footer
            }
            .padding(16)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .disabled(isBusy)
                .accessibilityLabel(L10n.Shell.Ui.closePurchasePreview.key)
                .accessibilityIdentifier("object_buy_close")
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: objectName,
            showsDismissButton: false
        )
        .presentationDetents([.medium, .large])
        .linkpointCommerceConfirmation(
            canDismiss: !isBusy,
            submitting: isBusy,
            onDismissBlocked: {
                // Mirror cycle 708 (Android ObjectBuySheet
                // onDismissBlocked): a dismissal attempt
                // while the purchase or biometric prompt is in
                // flight says so instead of silently doing nothing.
                feedbackError = spendGate.isAuthorizing
                    ? LindenSpendGateCoordinator.biometricPromptReason(
                        amountLinden: price,
                        actionLabel: "purchase"
                    )
                    : ObjectBuySheetLogic.confirmTitle(
                        submitting: true,
                        price: price
                    )
            }
        )
        .accessibilityIdentifier("object_buy_sheet")
        .onAppear { onAppearRequest() }
        .onDisappear { spendGate.invalidate() }
        .onChange(of: salePrice) { _, _ in
            spendGuardrailAcknowledged = false
        }
        .onChange(of: spendGuardrailConfig) { _, _ in
            spendGuardrailAcknowledged = false
        }
        .onChange(of: balance) { _, newBalance in
            if lateInsufficientBalance,
               BuyLindenShortfallPolicy.objectLateErrorClears(
                   balance: newBalance,
                   price: price
               ) {
                lateInsufficientBalance = false
                feedbackError = nil
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active, browserTripOutstanding else { return }
            browserTripOutstanding = false
            if BuyLindenShortfallPolicy.returnPlan.refreshBalance {
                onRefreshBalance()
            }
        }
        .task(id: shortfallAmount) {
            guard let needed = shortfallAmount,
                  LindeXQuoteService.supportsGrid(gridKey),
                  let fetchCurrencyQuote else {
                lindeXQuoteState = .idle
                return
            }
            lindeXQuoteState = .loading(lindenAmount: needed)
            lindeXQuoteState = await fetchCurrencyQuote(needed)
        }
    }

    private func launchBuyLinden(_ offer: BuyLindenOffer) {
        switch BuyLindenShortfallPolicy.launchDecision(
            offer: offer,
            browserTripOutstanding: browserTripOutstanding
        ) {
        case .open(let url):
            browserTripOutstanding = true
            openURL(url)
        case .ignoreDuplicateTap, .noOffer:
            break
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(AppLocalization.string("shopping.sale_type_prefix", locale: locale, placeholders: ["type": saleTypeLabel]))
                .linkpointFont(.subheadline)
                .foregroundStyle(.secondary)
            Text(ObjectBuySheetLogic.priceFormatted(price: price))
                .linkpointFont(.headline)
                .foregroundStyle(unaffordable ? theme.scheme.error.color : Color.accentColor)
        }
    }

    /// Three-row ledger card (Android
    /// CommerceLedgerBreakdownCard, G-701-1): Amount /
    /// Current Balance / Projected Balance, signed L$,
    /// error rows in red, unknown balance stays an em
    /// dash. Replaces the balance/remaining strip; its
    /// polite status and identifier are preserved.
    private var ledgerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(
                CommerceConfirmationPolicy.ledgerRows(
                    amount: price,
                    currentBalance: balance
                ),
                id: \.kind
            ) { row in
                HStack {
                    Text(ledgerLabelKey(row.kind).key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(row.formatted)
                        .linkpointFont(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(row.isError ? theme.scheme.error.color : Color.primary)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(ledgerIdentifier(row.kind))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .linkpointPoliteStatus(
            "Remaining: \(ObjectBuySheetLogic.remainingFormatted(balance: balance, price: price))"
        )
        .accessibilityIdentifier("object_buy_balance_strip")
    }

    private func ledgerLabelKey(
        _ kind: CommerceLedgerRowKind
    ) -> L10nKey {
        switch kind {
        case .amount:
            return L10n.Shell.Payment.ledgerAmount
        case .currentBalance:
            return L10n.Shell.Payment.currentBalance
        case .projectedBalance:
            return L10n.Shell.Payment.projectedBalance
        }
    }

    private func ledgerIdentifier(
        _ kind: CommerceLedgerRowKind
    ) -> String {
        switch kind {
        case .amount:
            return "object_buy_ledger_amount"
        case .currentBalance:
            return "object_buy_ledger_current_balance"
        case .projectedBalance:
            return "object_buy_ledger_projected_balance"
        }
    }

    private var contentsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ObjectBuySheetLogic.contentsCountLabel(count: contents?.count))
                .linkpointFont(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            Divider()
            if let contents {
                if contents.isEmpty {
                    Text(ObjectBuySheetLogic.emptyContentsText(saleType: saleType))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(contents) { item in
                        HStack(spacing: 12) {
                            Image(systemName: ObjectBuySheetLogic.taskItemSymbol(assetType: item.assetType))
                                .foregroundStyle(.secondary)
                                .frame(width: 32, height: 32)
                                .background(.secondary.opacity(0.12),
                                            in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                                .accessibilityLabel(item.localizedTypeLabel(
                                    assetTypeLabels: AssetTypeLabels
                                        .localized(
                                            in: locale
                                        )
                                ))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .linkpointFont(.subheadline)
                                    .fontWeight(.semibold)
                                    .lineLimit(1)
                                Text(item.subtitle(
                                    labels: ObjectBuyNextOwnerPermLabels
                                        .localized(in: locale),
                                    assetTypeLabels: AssetTypeLabels
                                        .localized(
                                            in: locale
                                        )
                                ))
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            }
                            Spacer()
                        }
                        .frame(minHeight: 44)
                    }
                }
            } else {
                AccessibleLoadingRow(ObjectBuySheetLogic.loadingContentsLabel, font: .subheadline)
                    .padding(.vertical, 6)
            }
            Divider()
        }
    }

    private var deliveryLine: some View {
        HStack(spacing: 8) {
            Image(systemName: "archivebox")
                .foregroundStyle(.secondary)
            Text(ObjectBuySheetLogic.deliverySummary(
                saleType: saleType, objectName: objectName,
                labels: ObjectBuyDeliveryLabels
                    .localized(in: locale)
            ))
            .linkpointFont(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private var insufficientBanner: some View {
        let errorTokens = theme.statusTokens(
            for: .error,
            colourblindPreset: colourblindPreset,
            highContrast: highContrast,
            containerAlpha: 0.12
        )
        Text(ObjectBuySheetLogic.insufficientBalanceText(price: price, balance: balance))
            .linkpointFont(.subheadline)
            .foregroundStyle(errorTokens.containerForeground.color)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(errorTokens.containerBackground.color, in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
            .linkpointPoliteStatus(
                ObjectBuySheetLogic.insufficientBalanceText(price: price, balance: balance)
            )
            .accessibilityIdentifier("object_buy_insufficient_balance")
    }

    @ViewBuilder
    private var spendGuardrailSection: some View {
        SpendGuardrailSectionView(
            amountLinden: price,
            gate: spendGuardrailGate,
            acknowledged: $spendGuardrailAcknowledged,
            accessibilityPrefix: "object_buy",
            biometricNoticeMessage: spendGateEvaluation.requiresBiometricPrompt
                ? LindenSpendGateCoordinator.biometricPromptReason(
                    amountLinden: price,
                    actionLabel: "purchase"
                )
                : nil,
            onOpenSpendGuardrails: onOpenSpendGuardrails,
            acknowledgeDisabled: isBusy
        )
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button(L10n.Common.cancel.key) { onDismiss() }
                .buttonStyle(.bordered)
                .disabled(isBusy)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("object_buy_cancel")
            Button {
                guard !isBusy else { return }
                let request = spendGateRequest
                feedbackError = nil
                lateInsufficientBalance = false
                Task { @MainActor in
                    let outcome = await spendGate.authorize(request)
                    switch outcome {
                    case .authorized:
                        submitting = true
                        let result = await onConfirmBuy()
                        submitting = false
                        if case .insufficientBalance = result {
                            lateInsufficientBalance = true
                        } else {
                            lateInsufficientBalance = false
                        }
                        if let error = ObjectBuySheetLogic.feedbackError(for: result) {
                            feedbackError = error
                        } else {
                            onPurchased(ObjectBuySheetLogic.purchasedMessage(
                                name: objectName, price: price
                            ))
                            onDismiss()
                        }
                    case .blocked(let message), .cancelled(let message), .failed(let message):
                        feedbackError = message
                    case .stale, .busy:
                        return
                    }
                }
            } label: {
                Text(ObjectBuySheetLogic.confirmTitle(submitting: isBusy, price: price))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!ObjectBuySheetLogic.confirmEnabled(
                submitting: isBusy,
                balance: balance,
                price: price,
                guardrailGate: spendGuardrailGate
            ))
            .accessibilityIdentifier("object_buy_confirm")
        }
    }
}

/// Build CONTENTS actions (Android BuildStudioTab.CONTENTS):
/// Copy to Inventory, Copy & Wear, per-item Copy, and delete
/// with confirm. Callback-driven contract — see header.
struct ContentsActionsView: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    let items: [ShoppingTaskItem]
    let copyBusy: Bool
    let statusMessage: String?
    let onCopyToInventory: () -> Void
    let onCopyAndWear: () -> Void
    let onCopyItem: (ShoppingTaskItem) -> Void
    let onRemoveItem: (ShoppingTaskItem) -> Void
    var isLoading: Bool = false
    var canCopyItems: Bool = true
    var canAddItems: Bool = false
    var canCreateScript: Bool = false
    var canRemoveItems: Bool = true
    var canControlScripts: Bool = false
    var scriptRunningStates: [UUID: Bool] = [:]
    var scriptControlBusyIds: Set<UUID> = []
    var resetAllScriptsBusy: Bool = false
    var showsCopyAndWear: Bool = true
    var emptyStateMessage: String?
    var capabilityNotice: String?
    var onAddFromInventory: (() -> Void)?
    var onNewScript: (() -> Void)?
    var onResetAllScripts: (() -> Void)?
    var onOpenItem: ((ShoppingTaskItem) -> Void)?
    var onToggleScriptRunning: ((ShoppingTaskItem, Bool) -> Void)?
    var onResetScript: ((ShoppingTaskItem) -> Void)?

    @State private var confirmRemoveItem: ShoppingTaskItem?
    @State private var filterQuery = ""

    private var filteredItems: [ShoppingTaskItem] {
        ContentsActionsPolicy.filterItems(items, query: filterQuery)
    }

    private var hasScripts: Bool {
        !ContentsActionsPolicy.scriptItems(in: items).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let capabilityNotice {
                Text(capabilityNotice)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
                    .linkpointPoliteStatus(capabilityNotice)
                    .accessibilityIdentifier("contents_capability_notice")
            }

            if onAddFromInventory != nil || onNewScript != nil {
                HStack(spacing: 8) {
                    if let onAddFromInventory {
                        Button {
                            onAddFromInventory()
                        } label: {
                            Label(L10n.Shell.Ui.addFromInventory.key, systemImage: "plus.rectangle.on.folder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(copyBusy || !canAddItems)
                        .accessibilityIdentifier("contents_add_from_inventory")
                    }
                    if let onNewScript {
                        Button {
                            onNewScript()
                        } label: {
                            Label(L10n.Shell.Ui.newScript.key, systemImage: "chevron.left.forwardslash.chevron.right")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(copyBusy || !canCreateScript)
                        .accessibilityIdentifier("contents_new_script")
                    }
                }
            }

            if let onResetAllScripts, hasScripts {
                Button {
                    onResetAllScripts()
                } label: {
                    Label(ContentsActionsPolicy.resetScriptsLabel, systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(copyBusy || resetAllScriptsBusy || !canControlScripts)
                .accessibilityIdentifier("contents_reset_all_scripts")
            }

            if !items.isEmpty {
                HStack(spacing: 8) {
                    Button(L10n.Shell.Ui.copyToInventory.key) { onCopyToInventory() }
                        .buttonStyle(.borderedProminent)
                        .disabled(copyBusy || !canCopyItems)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("contents_copy_to_inventory")
                    if showsCopyAndWear {
                        Button(L10n.Shell.Ui.copyWear.key) { onCopyAndWear() }
                            .buttonStyle(.bordered)
                            .disabled(copyBusy || !canCopyItems)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("contents_copy_and_wear")
                    }
                }
            }

            if !items.isEmpty || !filterQuery.isEmpty {
                HStack(alignment: .bottom, spacing: 8) {
                    AccessibleLabeledTextField(
                        ContentsActionsPolicy.filterLabel,
                        text: $filterQuery,
                        prompt: ContentsActionsPolicy.filterPlaceholder,
                        accessibilityIdentifier: "contents_filter_field"
                    )
                    // Bevel per-field adoption
                    // (c1205): the contents
                    // filter well takes the s2066
                    // text-field bevel host
                    // (sunken, rimless, enabled
                    // forwarded -- this field is
                    // never disabled), following
                    // s2138-s2148, c1201-c1204.
                    // Applied on the field itself
                    // so the overlay matches the
                    // well and the clear sibling
                    // stays outside it. The view
                    // gains the linkpointTheme
                    // environment value the host
                    // parameters read. The s2063
                    // gate keeps every
                    // non-skeuomorph pack on the
                    // existing well unchanged;
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // so entry, filtering, and
                    // the touch target are
                    // untouched. Corner is the
                    // pack cornerSmall floored
                    // at 8 pt, 0 when the pack
                    // geometry is rectangular.
                    .textFieldWellBevelHost(
                        enabled: true,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                    if !filterQuery.isEmpty {
                        Button(L10n.Common.clear.key) {
                            filterQuery = ""
                        }
                        .buttonStyle(.bordered)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("contents_filter_clear")
                    }
                }
            }

            if isLoading && items.isEmpty {
                AccessibleLoadingRow(ContentsActionsPolicy.loadingContentsText)
                    .accessibilityIdentifier("contents_loading_indicator")
            } else if items.isEmpty {
                if let emptyStateMessage, !emptyStateMessage.isEmpty {
                    Text(emptyStateMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("contents_empty_state")
                }
            } else if filteredItems.isEmpty {
                Text(ContentsActionsPolicy.noMatchingContentsText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("contents_filter_empty")
            } else {
                ForEach(filteredItems) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            if item.canOpenInEditor, let onOpenItem {
                                Button {
                                    onOpenItem(item)
                                } label: {
                                    itemRowLabel(item: item, showsDisclosure: true)
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .linkpointEntityActionLabel(
                                    action: item.isScript ? "Open script" : "Open notecard",
                                    entity: item.name,
                                    fallbackEntity: item
                                        .localizedTypeLabel(
                                            assetTypeLabels: AssetTypeLabels
                                                .localized(
                                                    in: locale
                                                )
                                        )
                                )
                                .accessibilityIdentifier(item.isScript ? "contents_open_script" : "contents_open_notecard")
                            } else {
                                itemRowLabel(item: item, showsDisclosure: false)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            Button(L10n.Shell.Common.copy.key) { onCopyItem(item) }
                                .buttonStyle(.bordered)
                                .disabled(copyBusy || !canCopyItems)
                                .frame(minHeight: 44)
                                .linkpointEntityActionLabel(action: "Copy", entity: item.name, fallbackEntity: "item")
                                .accessibilityIdentifier("contents_copy_item")
                            if item.canModify {
                                Button(role: .destructive) {
                                    confirmRemoveItem = item
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .disabled(copyBusy || !canRemoveItems)
                                .linkpointEntityActionLabel(action: "Remove", entity: item.name, fallbackEntity: "item")
                                .accessibilityIdentifier("contents_delete_item")
                            }
                        }
                        .frame(minHeight: 44)

                        if item.isScript && (onToggleScriptRunning != nil || onResetScript != nil) {
                            let scriptBusy = copyBusy || resetAllScriptsBusy || scriptControlBusyIds.contains(item.itemId)
                            let scriptControlsEnabled = !scriptBusy && canControlScripts && item.canModify
                            let runningLabel = L10n.Shell.Ui.lslRunning.localized(in: locale)
                            let scriptIdSlug = item.itemId.uuidString.lowercased()
                            HStack(spacing: 12) {
                                if let onToggleScriptRunning {
                                    AccessibleInlineToggle(
                                        title: runningLabel,
                                        isOn: Binding(
                                            get: { scriptRunningStates[item.itemId] ?? true },
                                            set: { newValue in
                                                onToggleScriptRunning(item, newValue)
                                            }
                                        ),
                                        accessibilityLabel: "\(runningLabel) \(item.name)",
                                        enabled: scriptControlsEnabled,
                                        accessibilityIdentifier: "contents_script_running_\(scriptIdSlug)"
                                    )
                                    .linkpointFont(.subheadline)
                                }
                                Spacer(minLength: 4)
                                if let onResetScript {
                                    Button {
                                        onResetScript(item)
                                    } label: {
                                        Label(L10n.Shell.Common.reset.key, systemImage: "arrow.counterclockwise")
                                            .frame(minHeight: 44)
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(!scriptControlsEnabled)
                                    .linkpointEntityActionLabel(action: "Reset", entity: item.name, fallbackEntity: "script")
                                    .accessibilityIdentifier("contents_script_reset_\(scriptIdSlug)")
                                }
                            }
                            .padding(.leading, 26)
                        }
                    }
                }
            }

            if let statusMessage {
                Text(statusMessage)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(Color.accentColor)
                    .linkpointPoliteStatus(statusMessage)
            }
        }
        .alert(
            ContentsActionsPolicy.deleteConfirmTitle,
            isPresented: Binding(
                get: { confirmRemoveItem != nil },
                set: { if !$0 { confirmRemoveItem = nil } }
            )
        ) {
            Button(L10n.Shell.Common.remove.key, role: .destructive) {
                if let item = confirmRemoveItem { onRemoveItem(item) }
                confirmRemoveItem = nil
            }
            .accessibilityIdentifier("contents_delete_confirm")
            Button(L10n.Common.cancel.key, role: .cancel) { confirmRemoveItem = nil }
                .accessibilityIdentifier("contents_delete_cancel")
        } message: {
            Text(ContentsActionsPolicy.deleteConfirmText(
                name: confirmRemoveItem?.name ?? ""
            ))
        }
    }

    private func itemRowLabel(item: ShoppingTaskItem, showsDisclosure: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ObjectBuySheetLogic.taskItemSymbol(assetType: item.assetType))
                .foregroundStyle(.secondary)
                .accessibilityLabel(item.localizedTypeLabel(
                    assetTypeLabels: AssetTypeLabels
                        .localized(
                            in: locale
                        )
                ))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .linkpointFont(.body)
                    .lineLimit(1)
                Text("\(item.localizedTypeLabel(assetTypeLabels: AssetTypeLabels.localized(in: locale))) · \(item.permissionSummary(labels: ObjectBuyNextOwnerPermLabels.localized(in: locale)))")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if showsDisclosure {
                Spacer(minLength: 4)
                DirectionalIcon(.chevronForward)
                    .linkpointFont(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
    }
}
