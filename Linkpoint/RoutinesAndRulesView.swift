// RoutinesAndRulesView.swift — Native SwiftUI Routines & Auto Rules Studio
// meeting and exceeding Linkpoint-Android PR #1062.
//
// Features:
// - Segmented Routines / Auto Rules tabs
// - Live Apple Power (Low Power Mode) & ThermalState status badges
// - Emergency Kill Switch control & status banner
// - Non-blocking Stop / Undo banner when an automatic rule runs or completes
// - Drag-to-reorder custom routines (+ VoiceOver Move Up / Move Down buttons)
// - Toggleable Auto Rule cards with trigger, debounce, and cooldown metadata
// - Routine Builder sheet with typed multi-step composer
// - Rule Editor sheet with infinite-teleport loop-guard warning

import SwiftUI

// MARK: - Studio tab

enum AutomationStudioTab: String, CaseIterable, Identifiable {
    case routines
    case autoRules

    var id: String { rawValue }

    var labelKey: LocalizedStringKey {
        switch self {
        case .routines: return L10n.Shell.Automation.tabRoutines.key
        case .autoRules: return L10n.Shell.Automation.tabAutoRules.key
        }
    }
}

// MARK: - Non-blocking Stop / Undo Banner

/// Non-blocking Stop / Undo banner surfaced inside `RoutinesAndRulesView` and
/// at the session root when an automatic rule runs or finishes with Undo available.
struct AutomationStatusBannerView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    let banner: AutomationBannerState
    let onStop: () -> Void
    let onUndo: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: banner.isRunning ? "bolt.circle.fill" : "checkmark.circle.fill")
                .linkpointFont(.title3)
                .foregroundStyle(theme.scheme.primary.color)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    banner.isRunning
                        ? L10n.Shell.Automation.runningRoutine.formatted(in: locale, ["name": banner.routineName])
                        : banner.ruleName
                )
                .linkpointFont(.subheadline, weight: .semibold)
                .lineLimit(1)
                Text(banner.message)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if banner.isRunning {
                Button(L10n.Shell.Automation.stop.key, action: onStop)
                    .buttonStyle(.borderedProminent)
                    .tint(theme.scheme.error.color)
                    .linkpointFont(.footnote, weight: .semibold)
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                    .accessibilityLabel(
                        L10n.Shell.Automation.stopAutomaticRoutineA11y.formatted(in: locale, ["name": banner.routineName])
                    )
                    .accessibilityIdentifier("automation_banner_stop_button")
            } else if banner.canUndo {
                Button(L10n.Shell.Automation.undo.key, action: onUndo)
                    .buttonStyle(.borderedProminent)
                    .linkpointFont(.footnote, weight: .semibold)
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                    .accessibilityLabel(
                        L10n.Shell.Automation.undoChangesFromA11y.formatted(in: locale, ["name": banner.ruleName])
                    )
                    .accessibilityIdentifier("automation_banner_undo_button")
            }

            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .linkpointFont(.footnote, weight: .semibold)
            }
            .buttonStyle(.linkpointFocusable)
            .linkpointTouchTarget(minWidth: 48, minHeight: 48)
            .accessibilityLabel(L10n.Shell.Automation.dismissBannerA11y.key)
            .accessibilityIdentifier("automation_banner_dismiss_button")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .linkpointCardSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("automation_status_banner")
    }
}

// MARK: - Sheet presentation modes

private enum RoutineSheetMode: Identifiable {
    case create
    case edit(QuickRoutine)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let routine): return "edit-\(routine.id)"
        }
    }

    var initialRoutine: QuickRoutine? {
        switch self {
        case .create: return nil
        case .edit(let routine): return routine
        }
    }
}

private enum RuleSheetMode: Identifiable {
    case create
    case edit(AutomationRule)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let rule): return "edit-\(rule.id)"
        }
    }

    var initialRule: AutomationRule? {
        switch self {
        case .create: return nil
        case .edit(let rule): return rule
        }
    }
}

// MARK: - Main Studio View

struct RoutinesAndRulesView: View {
    @Environment(AutomationCoordinator.self) private var automation
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: AutomationStudioTab
    @State private var routineSheetMode: RoutineSheetMode?
    @State private var ruleSheetMode: RuleSheetMode?
    @State private var pendingDeleteRoutine: QuickRoutine?
    @State private var pendingDeleteRule: AutomationRule?

    init(initialTab: AutomationStudioTab = .autoRules) {
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 12) {
            telemetryStatusRow

            if automation.isKillSwitchEngaged {
                killSwitchBanner
            }

            if let banner = automation.bannerState {
                AutomationStatusBannerView(
                    banner: banner,
                    onStop: { automation.stopActiveRoutine() },
                    onUndo: { _ = automation.undoLastAutomationExecution() },
                    onDismiss: { automation.dismissBanner() }
                )
                .padding(.horizontal)
            }

            Picker(L10n.Shell.Automation.studioSection.key, selection: $selectedTab) {
                ForEach(AutomationStudioTab.allCases) { tab in
                    Text(tab.labelKey).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .accessibilityLabel(L10n.Shell.Automation.tabsA11y.key)
            .accessibilityIdentifier("automation_studio_segmented_control")

            Group {
                switch selectedTab {
                case .routines:
                    routinesTabContent
                case .autoRules:
                    autoRulesTabContent
                }
            }
        }
        .linkpointScreenSurface()
        .linkpointFont(.body)
        .navigationTitle(L10n.Shell.Automation.navigationTitle.key)
        #if canImport(UIKit)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Shell.Automation.done.key) { dismiss() }
                        .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                        .accessibilityIdentifier("routines_rules_close_button")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if selectedTab == .routines {
                            routineSheetMode = .create
                        } else {
                            ruleSheetMode = .create
                        }
                    } label: {
                        Label(L10n.Shell.Automation.new.key, systemImage: "plus")
                    }
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                    .accessibilityLabel(
                        selectedTab == .routines
                            ? L10n.Shell.Automation.createCustomRoutineA11y.key
                            : L10n.Shell.Automation.createAutoRuleA11y.key
                    )
                    .accessibilityIdentifier("routines_rules_new_button")
                }
            }
            .onAppear {
                automation.refreshSystemPowerAndThermal(notifyEngine: false)
            }
            .sheet(item: $routineSheetMode) { mode in
                RoutineBuilderSheet(
                    initialRoutine: mode.initialRoutine,
                    availableAoSetNames: clientAoStore.profile.sets.map(\.name),
                    onSave: { routine in
                        automation.saveCustomRoutine(routine)
                    }
                )
            }
            .sheet(item: $ruleSheetMode) { mode in
                RuleEditorSheet(
                    initialRule: mode.initialRule,
                    availableRoutines: automation.allRoutines,
                    onSave: { rule in
                        automation.saveAutomationRule(rule)
                    }
                )
            }
            .confirmationDialog(
                L10n.Shell.Automation.deleteRoutineTitle.key,
                isPresented: Binding(
                    get: { pendingDeleteRoutine != nil },
                    set: { if !$0 { pendingDeleteRoutine = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let routine = pendingDeleteRoutine {
                    Button(
                        L10n.Shell.Automation.deleteNamed.formatted(in: locale, ["name": routine.name]),
                        role: .destructive
                    ) {
                        automation.deleteCustomRoutine(id: routine.id)
                        pendingDeleteRoutine = nil
                    }
                }
                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingDeleteRoutine = nil
                }
            } message: {
                Text(L10n.Shell.Automation.deleteRoutineMessage.key)
            }
            .confirmationDialog(
                L10n.Shell.Automation.deleteRuleTitle.key,
                isPresented: Binding(
                    get: { pendingDeleteRule != nil },
                    set: { if !$0 { pendingDeleteRule = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let rule = pendingDeleteRule {
                    Button(
                        L10n.Shell.Automation.deleteNamed.formatted(in: locale, ["name": rule.name]),
                        role: .destructive
                    ) {
                        automation.deleteAutomationRule(id: rule.id)
                        pendingDeleteRule = nil
                    }
                }
                Button(L10n.Common.cancel.key, role: .cancel) {
                    pendingDeleteRule = nil
                }
            }
            .linkpointSheetChrome(
                title: L10n.Shell.Automation.navigationTitle,
                showsDismissButton: false
            )
            .accessibilityIdentifier("routines_rules_studio")
    }

    // MARK: - Live Apple Power & Thermal Telemetry Badges

    private var telemetryStatusRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                telemetryBadge(
                    icon: automation.isLowPowerModeEnabled ? "battery.25percent" : "battery.100percent",
                    title: automation.isLowPowerModeEnabled
                        ? L10n.Shell.Automation.lowPowerOn.localized(in: locale)
                        : L10n.Shell.Automation.lowPowerOff.localized(in: locale),
                    isAlert: automation.isLowPowerModeEnabled,
                    accessibilityId: "automation_badge_low_power"
                )

                telemetryBadge(
                    icon: automation.isThermalThrottlingActive ? "thermometer.high" : "thermometer.medium",
                    title: L10n.Shell.Automation.thermalState.formatted(in: locale, ["state": automation.thermalStateLabel]),
                    isAlert: automation.isThermalThrottlingActive,
                    accessibilityId: "automation_badge_thermal"
                )

                Button {
                    if automation.isKillSwitchEngaged {
                        automation.resetKillSwitch()
                    } else {
                        automation.triggerKillSwitch(source: "Studio")
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: automation.isKillSwitchEngaged ? "hand.raised.slash.fill" : "hand.raised.fill")
                            .linkpointFont(.caption)
                        Text(
                            automation.isKillSwitchEngaged
                                ? L10n.Shell.Automation.killSwitchActive.key
                                : L10n.Shell.Automation.killSwitch.key
                        )
                        .linkpointFont(.caption, weight: .semibold)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        (automation.isKillSwitchEngaged ? theme.scheme.error.color : theme.scheme.surfaceVariant.color).opacity(0.22),
                        in: Capsule()
                    )
                    .foregroundStyle(automation.isKillSwitchEngaged ? theme.scheme.error.color : theme.scheme.onSurface.color)
                }
                .buttonStyle(.linkpointFocusableCapsule)
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityLabel(
                    automation.isKillSwitchEngaged
                        ? L10n.Shell.Automation.resetKillSwitchA11y.key
                        : L10n.Shell.Automation.engageKillSwitchA11y.key
                )
                .accessibilityIdentifier("automation_kill_switch_toggle")
            }
            .padding(.horizontal)
        }
    }

    private func telemetryBadge(
        icon: String,
        title: String,
        isAlert: Bool,
        accessibilityId: String
    ) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .linkpointFont(.caption)
                .accessibilityHidden(true)
            Text(title)
                .linkpointFont(.caption, weight: .semibold)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            (isAlert ? theme.extra.warn.color : theme.scheme.surfaceVariant.color).opacity(0.22),
            in: Capsule()
        )
        .foregroundStyle(isAlert ? theme.extra.warn.color : theme.scheme.onSurface.color)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityId)
    }

    private var killSwitchBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.octagon.fill")
                .linkpointFont(.headline)
                .foregroundStyle(theme.scheme.error.color)
                .accessibilityHidden(true)
            Text(L10n.Shell.Automation.killSwitchBannerMessage.key)
                .linkpointFont(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(L10n.Shell.Automation.reset.key) {
                automation.resetKillSwitch()
            }
            .buttonStyle(.borderedProminent)
            .linkpointFont(.footnote, weight: .semibold)
            .linkpointTouchTarget(minWidth: 48, minHeight: 48)
            .accessibilityIdentifier("automation_kill_switch_reset_button")
        }
        .padding(12)
        .linkpointCardSurface()
        .padding(.horizontal)
        .accessibilityIdentifier("automation_kill_switch_banner")
    }

    // MARK: - Routines Tab (Drag-to-Reorder Custom + Built-In)

    private var routinesTabContent: some View {
        List {
            Section {
                if automation.customRoutines.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.Shell.Automation.noCustomRoutinesTitle.key)
                            .linkpointFont(.subheadline, weight: .semibold)
                        Text(L10n.Shell.Automation.noCustomRoutinesMessage.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    ForEach(Array(automation.customRoutines.enumerated()), id: \.element.id) { index, routine in
                        routineRow(
                            routine: routine,
                            canMoveUp: index > 0,
                            canMoveDown: index < automation.customRoutines.count - 1
                        )
                    }
                    .onMove { offsets, destination in
                        automation.moveCustomRoutines(fromOffsets: offsets, toOffset: destination)
                    }
                }
            } header: {
                HStack {
                    Text(L10n.Shell.Automation.customRoutinesHeader.key)
                        .linkpointFont(.footnote, weight: .semibold)
                        .linkpointHeading(.h2)
                    Spacer()
                    #if canImport(UIKit)
                        if !automation.customRoutines.isEmpty {
                            EditButton()
                                .linkpointFont(.footnote, weight: .semibold)
                        }
                    #endif
                }
            }

            Section {
                ForEach(BuiltInRoutines.all) { routine in
                    routineRow(routine: routine, canMoveUp: false, canMoveDown: false)
                }
            } header: {
                Text(L10n.Shell.Automation.builtInRoutinesHeader.key)
                    .linkpointFont(.footnote, weight: .semibold)
                    .linkpointHeading(.h2)
            }
        }
        .linkpointFormSurface()
        .accessibilityIdentifier("automation_routines_list")
    }

    private func routineRow(
        routine: QuickRoutine,
        canMoveUp: Bool,
        canMoveDown: Bool
    ) -> some View {
        let isRunningThis = automation.routineStatus.runningRoutineId == routine.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: routine.icon.systemImage)
                    .linkpointFont(.title3)
                    .foregroundStyle(theme.scheme.primary.color)
                    .frame(width: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.name)
                        .linkpointFont(.headline)
                    Text(routine.summary)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    if isRunningThis {
                        automation.stopActiveRoutine()
                    } else {
                        _ = automation.runRoutine(routine)
                    }
                } label: {
                    Label(
                        isRunningThis ? L10n.Shell.Automation.stop.key : L10n.Shell.Automation.run.key,
                        systemImage: isRunningThis ? "stop.fill" : "play.fill"
                    )
                    .linkpointFont(.footnote, weight: .semibold)
                }
                .buttonStyle(.borderedProminent)
                .tint(isRunningThis ? theme.scheme.error.color : theme.scheme.primary.color)
                .disabled(automation.isKillSwitchEngaged || (automation.routineStatus.isRunning && !isRunningThis))
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityLabel(
                    (isRunningThis ? L10n.Shell.Automation.stopRoutineA11y : L10n.Shell.Automation.runRoutineA11y)
                        .formatted(in: locale, ["name": routine.name])
                )
                .accessibilityIdentifier("automation_run_routine_\(routine.id)")
            }

            if !routine.isBuiltIn {
                HStack(spacing: 8) {
                    Text(
                        (routine.steps.count == 1 ? L10n.Shell.Automation.stepCountOne : L10n.Shell.Automation.stepCountOther)
                            .formatted(in: locale, ["count": "\(routine.steps.count)"])
                    )
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    AccessibleReorderButtons(
                        canMoveUp: canMoveUp,
                        canMoveDown: canMoveDown,
                        moveUpLabel: L10n.Shell.Automation.moveRoutineUpA11y.formatted(in: locale, ["name": routine.name]),
                        moveDownLabel: L10n.Shell.Automation.moveRoutineDownA11y.formatted(in: locale, ["name": routine.name]),
                        onMoveUp: {
                            automation.moveCustomRoutine(id: routine.id, delta: -1)
                        },
                        onMoveDown: {
                            automation.moveCustomRoutine(id: routine.id, delta: 1)
                        }
                    )

                    Button {
                        routineSheetMode = .edit(routine)
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(.bordered)
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                    .accessibilityLabel(L10n.Shell.Automation.editRoutineA11y.formatted(in: locale, ["name": routine.name]))

                    Button(role: .destructive) {
                        pendingDeleteRoutine = routine
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                    .accessibilityLabel(L10n.Shell.Automation.deleteRoutineA11y.formatted(in: locale, ["name": routine.name]))
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Auto Rules Tab

    private var autoRulesTabContent: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if automation.rules.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.Shell.Automation.noAutoRulesTitle.key)
                            .linkpointFont(.headline)
                            .linkpointHeading(.h2)
                        Text(L10n.Shell.Automation.noAutoRulesMessage.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .linkpointCardSurface()
                } else {
                    ForEach(automation.rules) { rule in
                        ruleCard(rule: rule)
                    }
                }
            }
            .padding()
        }
        .accessibilityIdentifier("automation_rules_list")
    }

    private func ruleCard(rule: AutomationRule) -> some View {
        let routine = automation.allRoutines.first(where: { $0.id == rule.routineId })
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: rule.triggerType.systemImage)
                    .linkpointFont(.title3)
                    .foregroundStyle(rule.enabled ? theme.scheme.primary.color : .secondary)
                    .frame(width: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(rule.name)
                        .linkpointFont(.headline)
                    Text(triggerSummary(for: rule))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Text(
                        L10n.Shell.Automation.runsRoutine.formatted(
                            in: locale,
                            ["name": routine?.name ?? L10n.Shell.Automation.missingRoutine.localized(in: locale)]
                        )
                    )
                    .linkpointFont(.caption, weight: .semibold)
                    .foregroundStyle(theme.scheme.primary.color)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                AccessibleInlineToggle(
                    isOn: Binding(
                        get: { rule.enabled },
                        set: { automation.setAutomationRuleEnabled(id: rule.id, enabled: $0) }
                    ),
                    accessibilityLabel: L10n.Shell.Automation.enableAutoRuleA11y.formatted(in: locale, ["name": rule.name]),
                    enabled: !automation.isKillSwitchEngaged,
                    accessibilityIdentifier: "automation_rule_toggle_\(rule.id)"
                )
            }

            HStack(spacing: 12) {
                Text(
                    L10n.Shell.Automation.debounceCooldownSummary.formatted(
                        in: locale,
                        [
                            "debounce": "\(rule.debounceMs / 1_000)",
                            "cooldown": "\(rule.cooldownMs / 1_000)",
                        ]
                    )
                )
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                Button {
                    ruleSheetMode = .edit(rule)
                } label: {
                    Label(L10n.Shell.Automation.edit.key, systemImage: "pencil")
                        .linkpointFont(.footnote, weight: .semibold)
                }
                .buttonStyle(.bordered)
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityLabel(L10n.Shell.Automation.editRuleA11y.formatted(in: locale, ["name": rule.name]))

                Button(role: .destructive) {
                    pendingDeleteRule = rule
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityLabel(L10n.Shell.Automation.deleteRuleA11y.formatted(in: locale, ["name": rule.name]))
            }
        }
        .padding(14)
        .linkpointCardSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("automation_rule_card_\(rule.id)")
    }

    private func triggerSummary(for rule: AutomationRule) -> String {
        if rule.triggerType.requiresLocationMatch {
            let filter = rule.matchValue.trimmingCharacters(in: .whitespacesAndNewlines)
            return filter.isEmpty
                ? L10n.Shell.Automation.triggerAny.formatted(in: locale, ["trigger": rule.triggerType.displayName])
                : "\(rule.triggerType.displayName): \"\(filter)\""
        }
        return rule.triggerType.displayName
    }
}

// MARK: - Routine Builder Sheet

struct RoutineBuilderSheet: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    let initialRoutine: QuickRoutine?
    let availableAoSetNames: [String]
    let onSave: (QuickRoutine) -> Void

    @State private var name: String
    @State private var selectedIcon: QuickRoutineIcon
    @State private var steps: [QuickRoutineStep]

    // Step composer draft state
    @State private var selectedKind: AutomationStepKind = .eepEnvironment
    @State private var outfitQuery: String = ""
    @State private var aoSetName: String = ""
    @State private var eepPreset: QuickSkyPreset = .midday
    @State private var landmarkDestination: String = ""
    @State private var presenceChoice: String = "away"
    @State private var cameraChoice: String = "rear"
    @State private var weatherChoice: String = "clear"
    @State private var graphicsChoice: String = "medium"
    @State private var drawDistanceDraft: Int = 128
    @State private var batterySaverDraft: Bool = false
    @State private var selectedHudMacroId: String = ""
    @State private var hudMacroLabelDraft: String = ""
    private let savedHudMacros: [HudTapMacro] = HudTapMacroStore.load()

    init(
        initialRoutine: QuickRoutine?,
        availableAoSetNames: [String],
        onSave: @escaping (QuickRoutine) -> Void
    ) {
        self.initialRoutine = initialRoutine
        self.availableAoSetNames = availableAoSetNames
        self.onSave = onSave
        _name = State(initialValue: initialRoutine?.name ?? "")
        _selectedIcon = State(initialValue: initialRoutine?.icon ?? .autoAwesome)
        _steps = State(initialValue: initialRoutine?.steps ?? [])
        _aoSetName = State(initialValue: availableAoSetNames.first ?? "")
        let initialMacros = HudTapMacroStore.load()
        _selectedHudMacroId = State(initialValue: initialMacros.first?.id ?? "")
        _hudMacroLabelDraft = State(initialValue: initialMacros.first?.label ?? "")
    }

    private var canSave: Bool {
        // Android 03b0573e: blank name saves under the
        // localized default; only steps gate Save.
        RoutineBuilderNamePolicy.canSave(
            stepCount: steps.count
        )
    }

    var body: some View {
        Form {
            Section(L10n.Shell.Automation.routineDetailsHeader.key) {
                // Bevel per-field adoption
                // (s2226): the routine
                // builder name well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on the
                // field control, caption
                // label outside the
                // overlay, per field not to
                // the form body. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // label, binding and
                // identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Automation.routineNamePlaceholder.key,
                    text: $name,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .linkpointFont(.body)
                    .accessibilityIdentifier("routine_builder_name_field")

                Picker(L10n.Shell.Automation.iconLabel.key, selection: $selectedIcon) {
                    ForEach(QuickRoutineIcon.allCases, id: \.self) { icon in
                        Label(icon.displayName, systemImage: icon.systemImage)
                            .tag(icon)
                    }
                }
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
            }

            Section(L10n.Shell.Automation.addStepHeader.key) {
                Picker(L10n.Shell.Automation.actionLabel.key, selection: $selectedKind) {
                    ForEach(AutomationStepKind.allCases, id: \.self) { kind in
                        Label(kind.displayName, systemImage: kind.systemImage)
                            .tag(kind)
                    }
                }
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)

                stepParameterInputs

                Button {
                    steps.append(buildDraftStep())
                } label: {
                    Label(L10n.Shell.Automation.addStepToRoutine.key, systemImage: "plus.circle.fill")
                        .linkpointFont(.subheadline, weight: .semibold)
                }
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityIdentifier("routine_builder_add_step_button")
            }

            Section {
                if steps.isEmpty {
                    Text(L10n.Shell.Automation.addAtLeastOneStep.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Image(systemName: AutomationStepKind.fromToolName(step.toolName)?.systemImage ?? "sparkles")
                                    .linkpointFont(.subheadline)
                                    .accessibilityHidden(true)
                                Text(step.label)
                                    .linkpointFont(.body)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            HStack(spacing: 8) {
                                Spacer()

                                AccessibleReorderButtons(
                                    canMoveUp: index > 0,
                                    canMoveDown: index < steps.count - 1,
                                    moveUpLabel: L10n.Shell.Automation.moveRoutineUpA11y.formatted(in: locale, ["name": step.label]),
                                    moveDownLabel: L10n.Shell.Automation.moveRoutineDownA11y.formatted(in: locale, ["name": step.label]),
                                    moveUpIdentifier: "routine_builder_move_step_up_\(step.id)",
                                    moveDownIdentifier: "routine_builder_move_step_down_\(step.id)",
                                    onMoveUp: {
                                        steps = AutomationStepBuilders.moveStep(steps, id: step.id, delta: -1)
                                    },
                                    onMoveDown: {
                                        steps = AutomationStepBuilders.moveStep(steps, id: step.id, delta: 1)
                                    }
                                )

                                Button(role: .destructive) {
                                    steps = AutomationStepBuilders.deleteStep(steps, id: step.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.bordered)
                                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                                .accessibilityLabel(L10n.Shell.Automation.deleteRoutineA11y.formatted(in: locale, ["name": step.label]))
                                .accessibilityIdentifier("routine_builder_delete_step_\(step.id)")
                            }
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .contain)
                    }
                    .onDelete { offsets in
                        steps.remove(atOffsets: offsets)
                    }
                    .onMove { offsets, destination in
                        steps.move(fromOffsets: offsets, toOffset: destination)
                    }
                }
            } header: {
                HStack {
                    Text(L10n.Shell.Automation.orderedStepsHeader.formatted(in: locale, ["count": "\(steps.count)"]))
                        .linkpointFont(.footnote, weight: .semibold)
                    Spacer()
                    #if canImport(UIKit)
                        if !steps.isEmpty {
                            EditButton()
                                .linkpointFont(.footnote, weight: .semibold)
                        }
                    #endif
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(
            initialRoutine == nil
                ? L10n.Shell.Automation.newRoutineTitle.key
                : L10n.Shell.Automation.editRoutineTitle.key
        )
        #if canImport(UIKit)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Common.save.key) {
                    let routine = QuickRoutine(
                        id: initialRoutine?.id ?? "custom_\(UUID().uuidString.prefix(8))",
                        name: RoutineBuilderNamePolicy
                            .resolvedName(
                                name,
                                defaultName: L10n.Shell
                                    .Automation
                                    .customRoutineDefaultName
                                    .localized(in: locale)
                            ),
                        summary: AutomationStepBuilders.summarizeSteps(steps),
                        icon: selectedIcon,
                        steps: steps,
                        isBuiltIn: false
                    )
                    onSave(routine)
                    dismiss()
                }
                .disabled(!canSave)
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityIdentifier("routine_builder_save_button")
            }
        }
        .linkpointSheetChrome(
            title: initialRoutine == nil
                ? L10n.Shell.Automation.newRoutineTitle
                : L10n.Shell.Automation.editRoutineTitle,
            showsDismissButton: false
        )
    }

    @ViewBuilder
    private var stepParameterInputs: some View {
        switch selectedKind {
        case .outfit:
            // Bevel per-field adoption
            // (c1255): the routine
            // builder outfit well takes
            // the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the form body. The s2063
            // gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label and binding
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Automation.outfitPlaceholder.key,
                text: $outfitQuery,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
                .linkpointFont(.body)
        case .aoSet:
            if availableAoSetNames.isEmpty {
                // Bevel per-field adoption
                // (s2227): the routine
                // builder AO-set well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken, rimless,
                // bevelEnabled true, no
                // disabled gate on the
                // field itself), host on the
                // field control, caption
                // label outside the
                // overlay, per field not to
                // the form body. The s2063
                // gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // the overlay is decorative
                // and hit-test-transparent,
                // label and binding
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Automation.aoSetPlaceholder.key,
                    text: $aoSetName,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .linkpointFont(.body)
            } else {
                Picker(L10n.Shell.Automation.aoSetLabel.key, selection: $aoSetName) {
                    ForEach(availableAoSetNames, id: \.self) { setName in
                        Text(setName).tag(setName)
                    }
                }
            }
        case .eepEnvironment:
            Picker(L10n.Shell.Automation.skyPresetLabel.key, selection: $eepPreset) {
                ForEach(QuickSkyPreset.allCases, id: \.self) { preset in
                    // Android 03b0573e: chip/picker label
                    // localized; stored step preset stays
                    // the canonical English preset.label.
                    Text(preset.localizedLabel(in: locale))
                        .tag(preset)
                }
            }
        case .landmark:
            // Bevel per-field adoption
            // (c1256): the routine
            // builder landmark well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken, rimless,
            // bevelEnabled true, no
            // disabled gate on the
            // field itself), host on the
            // field control, caption
            // label outside the
            // overlay, per field not to
            // the form body. The s2063
            // gate keeps
            // non-skeuomorph packs
            // unchanged (host nil on
            // shipped packs, G-544-1);
            // the overlay is decorative
            // and hit-test-transparent,
            // label and binding
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Automation.landmarkPlaceholder.key,
                text: $landmarkDestination,
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
                .linkpointFont(.body)
        case .presence:
            Picker(L10n.Shell.Automation.statusLabel.key, selection: $presenceChoice) {
                Text(L10n.Shell.Automation.presenceOnline.key).tag("online")
                Text(L10n.Shell.Automation.presenceAway.key).tag("away")
                Text(L10n.Shell.Automation.presenceBusy.key).tag("busy")
            }
        case .camera:
            Picker(L10n.Shell.Automation.cameraLabel.key, selection: $cameraChoice) {
                ForEach(["rear", "front", "side", "overhead", "mouselook"], id: \.self) { preset in
                    Text(preset.capitalized).tag(preset)
                }
            }
        case .weather:
            Picker(L10n.Shell.Automation.weatherLabel.key, selection: $weatherChoice) {
                ForEach(["clear", "light_rain", "heavy_rain", "snow", "fog"], id: \.self) { preset in
                    Text(preset.replacingOccurrences(of: "_", with: " ").capitalized).tag(preset)
                }
            }
        case .graphics:
            Picker(L10n.Shell.Automation.presetLabel.key, selection: $graphicsChoice) {
                Text(L10n.Shell.Automation.graphicsLow.key).tag("low")
                Text(L10n.Shell.Automation.graphicsMedium.key).tag("medium")
                Text(L10n.Shell.Automation.graphicsHigh.key).tag("high")
            }
            Stepper(
                L10n.Shell.Automation.drawDistance.formatted(in: locale, ["meters": "\(drawDistanceDraft)"]),
                value: $drawDistanceDraft,
                in: 64 ... 256,
                step: 32
            )
            AccessibleSwitchRow(
                title: L10n.Shell.Automation.batterySaverLabel.localized(in: locale),
                isOn: $batterySaverDraft
            )
        case .hudTap:
            if savedHudMacros.isEmpty {
                // Bevel per-field
                // adoption (s2228): the
                // routine builder
                // HUD-macro well takes
                // the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless, bevelEnabled
                // true, no disabled gate
                // on the field itself;
                // the saved-macros empty
                // branch stays the host
                // gate), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding and
                // identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Automation.hudMacroPlaceholder.key,
                    text: $hudMacroLabelDraft,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .linkpointFont(.body)
                .accessibilityIdentifier("routine_builder_hud_macro_field")
            } else {
                Picker(L10n.Shell.Automation.hudMacroLabel.key, selection: $selectedHudMacroId) {
                    ForEach(savedHudMacros) { macro in
                        Text(macro.label).tag(macro.id)
                    }
                }
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityIdentifier("routine_builder_hud_macro_picker")
            }
        case .stopMovement, .avatarPose, .cinematicLook:
            Text(
                L10n.Shell.Automation.appliesDefaultParameters.formatted(
                    in: locale,
                    ["action": selectedKind.displayName]
                )
            )
            .linkpointFont(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func buildDraftStep() -> QuickRoutineStep {
        switch selectedKind {
        case .outfit:
            return AutomationStepBuilders.outfitStep(outfitQuery: outfitQuery)
        case .aoSet:
            return AutomationStepBuilders.aoSetStep(setName: aoSetName)
        case .eepEnvironment:
            let mode = eepPreset == .region ? "shared" : "preset"
            return AutomationStepBuilders.eepEnvironmentStep(mode: mode, preset: eepPreset.label)
        case .landmark:
            return AutomationStepBuilders.landmarkStep(destination: landmarkDestination)
        case .presence:
            return AutomationStepBuilders.presenceStep(presence: presenceChoice)
        case .camera:
            return AutomationStepBuilders.cameraStep(preset: cameraChoice)
        case .weather:
            return AutomationStepBuilders.weatherStep(preset: weatherChoice)
        case .graphics:
            return AutomationStepBuilders.graphicsStep(
                graphicsPreset: graphicsChoice,
                drawDistanceMeters: drawDistanceDraft,
                batterySaverEnabled: batterySaverDraft
            )
        case .stopMovement:
            return AutomationStepBuilders.stopMovementStep()
        case .avatarPose:
            return QuickRoutineStep(
                label: "Avatar Pose",
                toolName: AutomationStepKind.avatarPose.toolName
            )
        case .cinematicLook:
            return QuickRoutineStep(
                label: "Cinematic Look",
                toolName: AutomationStepKind.cinematicLook.toolName
            )
        case .hudTap:
            if let matched = savedHudMacros.first(where: { $0.id == selectedHudMacroId }) {
                return AutomationStepBuilders.hudTapStep(
                    macroId: matched.id,
                    macroLabel: matched.label
                )
            }
            return AutomationStepBuilders.hudTapStep(
                macroId: nil,
                macroLabel: hudMacroLabelDraft
            )
        }
    }
}

// MARK: - Rule Editor Sheet (with Teleport Loop-Guard Warning)

struct RuleEditorSheet: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    let initialRule: AutomationRule?
    let availableRoutines: [QuickRoutine]
    let onSave: (AutomationRule) -> Void

    @State private var name: String
    @State private var triggerType: AutomationTriggerType
    @State private var matchValue: String
    @State private var selectedRoutineId: String
    @State private var enabled: Bool
    @State private var debounceSeconds: Int
    @State private var cooldownSeconds: Int

    init(
        initialRule: AutomationRule?,
        availableRoutines: [QuickRoutine],
        onSave: @escaping (AutomationRule) -> Void
    ) {
        self.initialRule = initialRule
        self.availableRoutines = availableRoutines
        self.onSave = onSave
        let initialTrigger = initialRule?.triggerType ?? .regionEnter
        _name = State(initialValue: initialRule?.name ?? "")
        _triggerType = State(initialValue: initialTrigger)
        _matchValue = State(initialValue: initialRule?.matchValue ?? "")
        _selectedRoutineId = State(initialValue: initialRule?.routineId ?? availableRoutines.first?.id ?? "")
        _enabled = State(initialValue: initialRule?.enabled ?? true)
        _debounceSeconds = State(initialValue: Int((initialRule?.debounceMs ?? initialTrigger.defaultDebounceMs) / 1_000))
        _cooldownSeconds = State(initialValue: Int((initialRule?.cooldownMs ?? AutomationTriggerType.defaultCooldownMs) / 1_000))
    }

    private var selectedRoutine: QuickRoutine? {
        availableRoutines.first(where: { $0.id == selectedRoutineId })
    }

    private var hasTeleportLoopConflict: Bool {
        guard let routine = selectedRoutine else { return false }
        return triggerType.blocksTeleportSteps && AutomationStepBuilders.containsTeleportStep(routine)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && selectedRoutine != nil
            && !hasTeleportLoopConflict
    }

    var body: some View {
        Form {
            Section(L10n.Shell.Automation.ruleHeader.key) {
                // Bevel per-field
                // adoption (s2229): the
                // rule editor name well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless, bevelEnabled
                // true, no disabled gate
                // on the field itself;
                // canSave stays the host
                // gate), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding and
                // identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Automation.ruleNamePlaceholder.key,
                    text: $name,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                    .linkpointFont(.body)
                    .accessibilityIdentifier("rule_editor_name_field")

                AccessibleSwitchRow(
                    title: L10n.Shell.Automation.enabledLabel.localized(in: locale),
                    isOn: $enabled
                )
            }

            Section(L10n.Shell.Automation.whenHeader.key) {
                Picker(L10n.Shell.Automation.triggerLabel.key, selection: $triggerType) {
                    ForEach(AutomationTriggerType.allCases, id: \.self) { trigger in
                        Label(trigger.displayName, systemImage: trigger.systemImage)
                            .tag(trigger)
                    }
                }
                .onChange(of: triggerType) { _, next in
                    if initialRule == nil {
                        debounceSeconds = Int(next.defaultDebounceMs / 1_000)
                    }
                }

                if triggerType.requiresLocationMatch {
                    // Bevel per-field
                    // adoption (c1257): the
                    // rule editor match well
                    // takes the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken,
                    // rimless, bevelEnabled
                    // true, no disabled gate
                    // on the field itself;
                    // canSave stays the host
                    // gate), host on the
                    // field control, caption
                    // label outside the
                    // overlay, per field not
                    // to the form body. The
                    // s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs,
                    // G-544-1); the overlay
                    // is decorative and
                    // hit-test-transparent,
                    // label, binding and
                    // identifier untouched.
                    AccessibleLabeledTextField(
                        triggerType == .regionEnter
                            ? L10n.Shell.Automation.regionMatchPlaceholder.key
                            : L10n.Shell.Automation.parcelMatchPlaceholder.key,
                        text: $matchValue,
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .linkpointFont(.body)
                    .accessibilityIdentifier("rule_editor_match_field")
                }
            }

            Section(L10n.Shell.Automation.runRoutineHeader.key) {
                Picker(L10n.Shell.Automation.routineLabel.key, selection: $selectedRoutineId) {
                    ForEach(availableRoutines) { routine in
                        Text(routine.name).tag(routine.id)
                    }
                }

                if hasTeleportLoopConflict {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .linkpointFont(.headline)
                            .foregroundStyle(theme.scheme.error.color)
                            .accessibilityHidden(true)
                        Text(L10n.Shell.Automation.teleportLoopGuardWarning.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(theme.scheme.error.color)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("rule_editor_teleport_loop_warning")
                }
            }

            Section(L10n.Shell.Automation.safetyTimersHeader.key) {
                Stepper(
                    L10n.Shell.Automation.debounceSeconds.formatted(in: locale, ["seconds": "\(debounceSeconds)"]),
                    value: $debounceSeconds,
                    in: 0 ... 120,
                    step: 1
                )
                .accessibilityHint(L10n.Shell.Automation.debounceHint.key)
                Stepper(
                    L10n.Shell.Automation.cooldownSeconds.formatted(in: locale, ["seconds": "\(cooldownSeconds)"]),
                    value: $cooldownSeconds,
                    in: 5 ... 3600,
                    step: 5
                )
                .accessibilityHint(L10n.Shell.Automation.cooldownHint.key)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(
            initialRule == nil
                ? L10n.Shell.Automation.newAutoRuleTitle.key
                : L10n.Shell.Automation.editAutoRuleTitle.key
        )
        #if canImport(UIKit)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.cancel.key) { dismiss() }
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Common.save.key) {
                    let rule = AutomationRule(
                        id: initialRule?.id ?? "rule_\(UUID().uuidString.prefix(8))",
                        name: name,
                        routineId: selectedRoutineId,
                        triggerType: triggerType,
                        matchValue: triggerType.requiresLocationMatch ? matchValue : "",
                        enabled: enabled,
                        debounceMs: Int64(debounceSeconds) * 1_000,
                        cooldownMs: Int64(cooldownSeconds) * 1_000
                    )
                    onSave(rule)
                    dismiss()
                }
                .disabled(!canSave)
                .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                .accessibilityIdentifier("rule_editor_save_button")
            }
        }
        .linkpointSheetChrome(
            title: initialRule == nil
                ? L10n.Shell.Automation.newAutoRuleTitle
                : L10n.Shell.Automation.editAutoRuleTitle,
            showsDismissButton: false
        )
    }
}
