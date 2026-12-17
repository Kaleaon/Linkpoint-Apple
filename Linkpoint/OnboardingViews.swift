// Linkpoint for iOS — Contextual first-run welcome sheet and 3D controls overlay.
//
// Presents a brief, skippable 2-card welcome sheet through `LaunchModalCoordinator`
// on clean installs with zero saved profiles, and a dismissible first-entry 3D
// gesture coach-mark overlay inside `WorldViewportHostView`.

import SwiftUI

// MARK: - First-Run Welcome Sheet

struct FirstRunWelcomeSheetView: View {
    let onContinueToLogin: () -> Void
    let onCreateAccount: () -> Void
    let onSkip: () -> Void

    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    welcomeCard(
                        icon: "globe.americas.fill",
                        title: L10n.Shell.Onboarding.welcomeCard1Title.key,
                        detail: L10n.Shell.Onboarding.welcomeCard1Body.key,
                        identifier: "welcome_card_grids"
                    )

                    welcomeCard(
                        icon: "person.crop.circle.badge.plus",
                        title: L10n.Shell.Onboarding.welcomeCard2Title.key,
                        detail: L10n.Shell.Onboarding.welcomeCard2Body.key,
                        identifier: "welcome_card_account"
                    )

                    VStack(spacing: 12) {
                        Button {
                            onContinueToLogin()
                        } label: {
                            Text(L10n.Shell.Onboarding.welcomeContinueLogin.key)
                                .linkpointFont(.body, weight: .semibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel(L10n.Shell.Onboarding.welcomeContinueLogin.key)
                        .accessibilityIdentifier("welcome_continue_login_button")

                        Button {
                            onCreateAccount()
                        } label: {
                            Text(L10n.Shell.Onboarding.welcomeCreateAccount.key)
                                .linkpointFont(.body, weight: .medium)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L10n.Shell.Onboarding.welcomeCreateAccount.key)
                        .accessibilityIdentifier("welcome_create_account_button")
                    }
                    .padding(.top, 8)
                }
                .frame(maxWidth: 480, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .navigationTitle(L10n.Shell.Onboarding.welcomeTitle.key)
            #if os(iOS) || os(visionOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Shell.Onboarding.welcomeSkip.key) {
                            onSkip()
                        }
                        .frame(minHeight: 44)
                        .accessibilityLabel(L10n.Shell.Onboarding.welcomeSkip.key)
                        .accessibilityIdentifier("welcome_skip_button")
                    }
                }
                .linkpointScreenSurface()
                .linkpointFont(.body)
        }
        .accessibilityIdentifier("first_run_welcome_sheet")
    }

    private func welcomeCard(
        icon: String,
        title: LocalizedStringKey,
        detail: LocalizedStringKey,
        identifier: String
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .linkpointFont(.title2)
                .foregroundStyle(theme.scheme.primary.color)
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .linkpointFont(.headline)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .accessibilityAddTraits(.isHeader)

                Text(detail)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .fill(theme.scheme.surfaceContainer.color)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .strokeBorder(theme.scheme.outlineVariant.color, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Root First-Run Welcome Gate

/// Root-level first-run welcome gate serialized through `LaunchModalCoordinator`
/// with lower priority than update and crash prompts, and automatically deferred
/// or cancelled when SLurl handoffs or auto-reconnect sessions are active.
struct FirstRunWelcomeGateModifier: ViewModifier {
    var coordinator: LaunchModalCoordinator
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @State private var showingWelcomeSheet = false
    @State private var pendingCreateAccountOnDismiss = false
    @State private var suppressedByHigherPriorityFlow = false

    private var isLoginWorking: Bool {
        lifecycleStore.state == .working
    }

    private var hasActiveShellSession: Bool {
        lifecycleStore.activeShellSession != nil
    }

    private var hasPendingLoginDestination: Bool {
        lifecycleStore.pendingLoginDestination != nil
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showingWelcomeSheet, onDismiss: handleWelcomeSheetDismissed) {
                FirstRunWelcomeSheetView(
                    onContinueToLogin: {
                        lifecycleStore.markFirstRunWelcomeCompleted()
                        showingWelcomeSheet = false
                    },
                    onCreateAccount: {
                        pendingCreateAccountOnDismiss = true
                        lifecycleStore.markFirstRunWelcomeCompleted()
                        showingWelcomeSheet = false
                    },
                    onSkip: {
                        lifecycleStore.markFirstRunWelcomeCompleted()
                        showingWelcomeSheet = false
                    }
                )
            }
            .onAppear {
                syncWelcomeModal()
            }
            .onChange(of: lifecycleStore.savedProfiles.count) { _, _ in
                syncWelcomeModal()
            }
            .onChange(of: lifecycleStore.isAutoReconnecting) { _, _ in
                syncWelcomeModal()
            }
            .onChange(of: lifecycleStore.state) { _, _ in
                syncWelcomeModal()
            }
            .onChange(of: lifecycleStore.pendingLoginDestination) { _, _ in
                syncWelcomeModal()
            }
            .onChange(of: coordinator.activeModal) { _, _ in
                presentActiveWelcomeIfReady()
            }
            .onChange(of: coordinator.isExternalOverlayOpen) { _, open in
                if !open {
                    syncWelcomeModal()
                    presentActiveWelcomeIfReady()
                }
            }
    }

    private func syncWelcomeModal() {
        if FirstRunWelcomeGatePolicy.shouldCancelWelcome(
            isAutoReconnecting: lifecycleStore.isAutoReconnecting,
            hasActiveShellSession: hasActiveShellSession,
            hasPendingLoginDestination: hasPendingLoginDestination,
            isLoginWorking: isLoginWorking
        ) {
            if showingWelcomeSheet {
                suppressedByHigherPriorityFlow = true
                showingWelcomeSheet = false
            }
            coordinator.cancelAll { modal in
                if case .firstRunWelcome = modal { return true }
                return false
            }
            return
        }

        guard !showingWelcomeSheet else { return }

        guard FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
            hasSavedProfiles: !lifecycleStore.savedProfiles.isEmpty,
            isAutoReconnecting: lifecycleStore.isAutoReconnecting,
            hasActiveShellSession: hasActiveShellSession,
            hasPendingLoginDestination: hasPendingLoginDestination,
            isLoginWorking: isLoginWorking,
            isExternalOverlayOpen: coordinator.isExternalOverlayOpen,
            hasCompletedWelcome: lifecycleStore.hasCompletedFirstRunWelcome()
        ) else {
            coordinator.cancelAll { modal in
                if case .firstRunWelcome = modal { return true }
                return false
            }
            return
        }

        coordinator.enqueue(.firstRunWelcome)
        presentActiveWelcomeIfReady()
    }

    private func presentActiveWelcomeIfReady() {
        guard !showingWelcomeSheet else { return }
        guard coordinator.isFirstRunWelcomeActive else { return }
        guard FirstRunWelcomeGatePolicy.shouldEnqueueWelcome(
            hasSavedProfiles: !lifecycleStore.savedProfiles.isEmpty,
            isAutoReconnecting: lifecycleStore.isAutoReconnecting,
            hasActiveShellSession: hasActiveShellSession,
            hasPendingLoginDestination: hasPendingLoginDestination,
            isLoginWorking: isLoginWorking,
            isExternalOverlayOpen: coordinator.isExternalOverlayOpen,
            hasCompletedWelcome: lifecycleStore.hasCompletedFirstRunWelcome()
        ) else {
            return
        }
        showingWelcomeSheet = true
    }

    private func handleWelcomeSheetDismissed() {
        let shouldPersistCompletion = !suppressedByHigherPriorityFlow
        let shouldOpenAccountCreation = pendingCreateAccountOnDismiss
        suppressedByHigherPriorityFlow = false
        pendingCreateAccountOnDismiss = false

        if shouldPersistCompletion {
            lifecycleStore.markFirstRunWelcomeCompleted()
        }

        coordinator.cancelAll { modal in
            if case .firstRunWelcome = modal { return true }
            return false
        }

        if shouldOpenAccountCreation {
            lifecycleStore.requestAccountCreationFromWelcome()
        }
    }
}

extension View {
    /// Attach the root first-run welcome gate, serialized with update and crash
    /// prompts through `coordinator`.
    func firstRunWelcomeGate(coordinator: LaunchModalCoordinator) -> some View {
        modifier(FirstRunWelcomeGateModifier(coordinator: coordinator))
    }
}

// MARK: - First-Entry 3D Controls Coach-Mark Overlay

struct WorldControlsOverlayView: View {
    let bottomClearance: CGFloat
    let onDismiss: () -> Void

    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        GeometryReader { proxy in
            let availableHeight = max(180, proxy.size.height - 76 - bottomClearance - 24)
            VStack(spacing: 0) {
                overlayCard(maxCardHeight: min(availableHeight, 440))
                    .frame(maxWidth: 400)
                    .padding(.top, 68)
                    .padding(.horizontal, 16)

                Spacer(minLength: bottomClearance + 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("world_controls_overlay")
    }

    private func overlayCard(maxCardHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.Shell.Onboarding.controlsTitle.key)
                        .linkpointFont(.headline)
                        .foregroundStyle(theme.scheme.onSurface.color)
                        .accessibilityAddTraits(.isHeader)

                    Text(L10n.Shell.Onboarding.controlsSubtitle.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .linkpointFont(.body, weight: .semibold)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                .accessibilityLabel(L10n.Shell.Onboarding.controlsCloseA11y.key)
                .accessibilityIdentifier("world_controls_overlay_close_button")
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    gestureRow(
                        icon: "rotate.3d",
                        title: L10n.Shell.Onboarding.controlsOrbitTitle.key,
                        detail: L10n.Shell.Onboarding.controlsOrbitDetail.key,
                        identifier: "world_controls_hint_orbit"
                    )
                    gestureRow(
                        icon: "arrow.up.left.and.arrow.down.right",
                        title: L10n.Shell.Onboarding.controlsZoomTitle.key,
                        detail: L10n.Shell.Onboarding.controlsZoomDetail.key,
                        identifier: "world_controls_hint_zoom"
                    )
                    gestureRow(
                        icon: "hand.tap",
                        title: L10n.Shell.Onboarding.controlsInteractTitle.key,
                        detail: L10n.Shell.Onboarding.controlsInteractDetail.key,
                        identifier: "world_controls_hint_interact"
                    )
                    gestureRow(
                        icon: "gamecontroller",
                        title: L10n.Shell.Onboarding.controlsMoveTitle.key,
                        detail: L10n.Shell.Onboarding.controlsMoveDetail.key,
                        identifier: "world_controls_hint_move"
                    )
                }
            }
            .frame(maxHeight: max(120, maxCardHeight - 130))

            Button {
                onDismiss()
            } label: {
                Text(L10n.Shell.Onboarding.controlsDone.key)
                    .linkpointFont(.body, weight: .semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(L10n.Shell.Onboarding.controlsDone.key)
            .accessibilityIdentifier("world_controls_overlay_done_button")
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: theme.layout.cornerLarge))
        .overlay(
            RoundedRectangle(cornerRadius: theme.layout.cornerLarge)
                .strokeBorder(theme.scheme.outlineVariant.color, lineWidth: 1)
        )
        .shadow(radius: 10)
    }

    private func gestureRow(
        icon: String,
        title: LocalizedStringKey,
        detail: LocalizedStringKey,
        identifier: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .linkpointFont(.body, weight: .semibold)
                .foregroundStyle(theme.scheme.primary.color)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .linkpointFont(.subheadline, weight: .semibold)
                    .foregroundStyle(theme.scheme.onSurface.color)

                Text(detail)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
