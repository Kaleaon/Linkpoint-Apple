// Linkpoint for iOS — login screen.
//
// Mirrors the login milestone shipped on Windows (linkpoint-pc
// 6.0.0: the app's login path ran end-to-end over HTTP against the
// local OpenSim, full login response incl. the 19-char password
// case) and live on Android (Linkpoint-Android LoginScreen.kt),
// re-expressed in iOS parameters — never copied from either shell.
//
// iOS parameters honoured:
// - Touch-first: 44pt minimum touch targets (controlSize .large,
//   borderedProminent Log in button), no hover/focus affordances,
//   no keyboard shortcuts.
// - Single-window phone/tablet form factor: one scrolling column,
//   centred, safe-area aware. Content scrolls under the keyboard
//   (ScrollView + .scrollDismissesKeyboard(.interactively)) instead
//   of assuming a resizable desktop window.
// - Safe areas / notch: the form sits inside the safe area; only
//   the background extends under it. No content is placed where
//   the Dynamic Island, notch or Home indicator lives.
// - Keyboard: name field is .textInputAutocapitalization(.never) +
//   .autocorrectionDisabled(); password uses .password
//   content type with secure entry; MFA code uses the numeric
//   keypad (.numberPad) with one-time-code content type.
// - Errors: the base LoginFailure message is shown verbatim in
//   the failure state; the MFA branch shows the message plus the
//   authenticator-code field, exactly as Android's NeedsMfa does.
// - Passwords are never stored and never leave the login call
//   except to the grid's login service (same footer as Android).
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. Layout and
// wiring were checked by careful review against SwiftUI
// documentation only.

import linkpoint_base
import SwiftUI

struct LoginView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(LaunchModalCoordinator.self) private var launchModals
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(SocialChatStore.self) private var socialChatStore
    /// External-browser opener for FORGOT PASSWORD? (U-64 core:
    /// the official viewer opens it via LLWeb::loadURLExternal —
    /// never in a floater, never in the WKWebView sheet).
    @Environment(\.openURL) private var openURL
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.locale) private var locale

    @State private var grid: linkpoint_base.Grid
    @State private var name: String
    @State private var password = ""
    @State private var passwordVisible = false
    @State private var passwordEditedManually = false
    @State private var unlockedAccountKey: LoginDraftAccountKey?
    @State private var lastDraftAccountKey: LoginDraftAccountKey?
    @State private var didSeedFromHostDraft = false
    @State private var isProgrammaticPasswordUpdate = false
    @State private var savePassword = false
    @State private var hasSavedPassword = false
    @State private var isUnlockingSavedPassword = false
    @State private var biometricUnlockFeedback: BiometricUnlockFeedback?
    /// Persisted feedback identity + announce-once token
    /// (Android `rememberSaveable`, 9924e50a, mirror
    /// cycle 728): scene/process recreation restores the
    /// banner instead of dropping it silently, and the
    /// restored token suppresses a duplicate VoiceOver
    /// announcement. Only the message-key raw value is
    /// stored — never a password or error detail.
    @SceneStorage("login.biometricUnlockMessageKey")
    private var biometricUnlockMessageKeyRawValue = ""
    @SceneStorage("login.biometricUnlockToken")
    private var biometricUnlockToken = 0
    @State private var biometricUnlockRestoredToken: Int?
    @State private var mfaCode = ""
    @State private var start = "last"
    /// Saved login profiles (O3 spec §6, mirror cycle 137):
    /// the stored list, loaded once at login-screen build;
    /// Save/Remove update it in place.
    @State private var profiles: [LoginProfile]
    /// The profile the picker currently selects, if any — the
    /// neutral "-- Custom profile --" entry is nil.
    @State private var selectedProfile: LoginProfile?
    /// TPV compliance (mirror cycle 110, Android LoginScreen.kt,
    /// 41e8d244): the grid's Terms of Service must be presented
    /// and explicitly accepted before login may assert
    /// agree_to_tos. Acceptance is per grid and persisted
    /// (TosAcceptance); switching grids reloads that grid's
    /// stored acceptance, so accepting on one grid never accepts
    /// on another.
    @State private var tosAccepted: Bool
    /// Custom start mode (mirror cycle 74): the "Custom region
    /// or SLurl" start choice, mirroring Android LoginScreen's
    /// `customStartMode` (LoginScreen.kt:60-80, 9fc18230). When on,
    /// the text field below parses region / Region/x/y/z / SLurl
    /// input live through SlurlParser and the login `start` is the
    /// parsed destination's `uri:Region&x&y&z` form.
    @State private var customStartMode = false
    @State private var customStartInput = ""
    @State private var selectedDest: SlurlDestination?
    @State private var selectedDestLabel: String?
    @State private var loginDestinationMenu: LoginDestinationMenuSnapshot
    @State private var remember: Bool
    @State private var addingCustomGrid = false
    @State private var editingCustomGridKey: String?
    @State private var customGrids: [CustomGridRecord]
    @State private var customGridName = ""
    @State private var customGridUri = ""
    @State private var customGridError: String?
    @State private var customGridStatusMessage: String?
    @State private var customGridAllowInsecureHTTP = false
    @State private var customGridAllowInsecureTls = false
    @State private var fetchingGridInfo = false
    @State private var refreshingCustomGrid = false
    @State private var stagedGridInfo: OpenSimGridInfo?
    @State private var fetchedGridInfoInForm = false
    @State private var unresolvedSlurlNotice: UnresolvedSlurlNotice?
    @State private var pendingInsecureHTTPConfirmation: InsecureHTTPConfirmation?
    @State private var logoAnimationEnabled = true
    @State private var joinSheetOpen = false
    @State private var languageSheetOpen = false
    @State private var appearanceSheetOpen = false
    /// The "Bug reports" sheet, opened from the login screen's
    /// "Send bug report" button (mirror cycle 84, PR #20).
    @State private var bugReportsSheetOpen = false
    /// The unified "Help & About" sheet, opened from the login options menu.
    @State private var helpSheetOpen = false
    /// Pre-login Backup & Restore sheet so fresh installs can import custom
    /// grids, saved login profiles, and account settings before signing in.
    @State private var backupRestoreSheetOpen = false
    /// Post-disconnect retained-chat sheet (G-698-1),
    /// opened from the disconnect banner's View-chat
    /// strip; read-only, like Android's sheet.
    @State private var retainedChatSheetOpen = false
    /// Pre-login Offline Companion Hub sheet (chat logs, lookbook, encrypted outbox).
    @State private var offlineHubSheetOpen = false
    @State private var offlineOutboxPendingCount = 0
    @State private var savedProfilesExpanded = false
    @State private var tosStatusAnnouncement: String?
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    @FocusState private var focusedField: Field?

    private enum Field {
        case name, password, mfa
    }

    private struct InsecureHTTPConfirmation: Identifiable {
        let id = UUID()
        let host: String
    }

    private enum UnresolvedSlurlNotice: Equatable {
        case unknown(host: String, destination: SlurlDestination)
        case ambiguous(host: String, records: [CustomGridRecord], destination: SlurlDestination)

        var destination: SlurlDestination {
            switch self {
            case .unknown(_, let destination), .ambiguous(_, _, let destination):
                return destination
            }
        }
    }

    init() {
        // Seeded from the same persisted preferences the bridge
        // owns (SessionBridge.Prefs keys); the bridge stays the
        // source of truth for the stored values.
        let defaults = UserDefaults.standard
        // Load profiles first so any legacy `custom` profile with a
        // customUrl migrates into CustomGridStore before grid lookup.
        let loadedProfiles = LoginProfileStore.load(from: defaults)
        _profiles = State(initialValue: loadedProfiles)
        _customGrids = State(initialValue: CustomGridStore.load(from: defaults))
        // Mirror cycle 180 (Android PR #23): a stored `mock`
        // grid key resolves to the `local` on-device region.
        let gridKey = SessionBridge.migratedGridKey(defaults.string(forKey: SessionBridge.Prefs.gridKey) ?? "agni")
        let storedCustomUrl = defaults.string(forKey: SessionBridge.Prefs.customGridUrl) ?? ""
        let storedCustomLabel = defaults.string(forKey: SessionBridge.Prefs.customGridLabel) ?? ""
        let initialGrid = SessionBridge.grid(
            forKey: gridKey,
            fallbackCustomUrl: storedCustomUrl.isEmpty ? nil : storedCustomUrl,
            fallbackLabel: storedCustomLabel.isEmpty ? nil : storedCustomLabel
        )
        _grid = State(initialValue: initialGrid)
        let initialName = defaults.string(forKey: SessionBridge.Prefs.rememberedName) ?? ""
        _name = State(initialValue: initialName)
        _loginDestinationMenu = State(
            initialValue: LoginDestinationStore.menuSnapshot(
                gridKey: initialGrid.key,
                name: initialName,
                defaults: defaults
            )
        )
        _remember = State(initialValue: defaults.bool(forKey: SessionBridge.Prefs.rememberName))
        _tosAccepted = State(initialValue: TosAcceptance.isAccepted(gridKey: initialGrid.key))
        let storedStart = defaults.string(forKey: SessionBridge.Prefs.startLocation) ?? "last"
        _start = State(initialValue: storedStart)
        // Custom start seeding (mirror cycle 74 + cycle 619
        // LoginDraftRestorePolicy.resolveRestoredDestination):
        // a stored `uri:` start reopens in custom mode with the
        // destination's coordinate path in the field; an
        // unparseable stored `uri:` keeps its raw remainder so
        // nothing the user typed is silently lost.
        if storedStart.lowercased().hasPrefix("uri:") {
            _customStartMode = State(initialValue: true)
            switch LoginDraftRestorePolicy.resolveRestoredDestination(
                customStartMode: false,
                customStartInput: "",
                start: storedStart
            ) {
            case .destination(let dest):
                _customStartInput = State(initialValue: dest.toCoordinatePath())
                _selectedDest = State(initialValue: dest)
            case .none, .invalidCustomInput:
                _customStartInput = State(initialValue: String(storedStart.dropFirst(4)).replacingOccurrences(of: "&", with: "/"))
            }
        }
    }

    private var working: Bool {
        if case .working = lifecycleStore.state { return true }
        return false
    }

    private var gridOrigin: LocalSimulatorAutoStartPolicy.GridOrigin {
        SessionBridge.gridOrigin(for: grid)
    }

    private var customStartGridMismatch: SlurlGridMismatch? {
        guard customStartMode else { return nil }
        return SlurlGridResolver.mismatch(
            for: selectedDest,
            activeGridKey: grid.key,
            customGrids: customGrids
        )
    }

    private var loginValidationInput: LoginFormValidator.Input {
        LoginFormValidator.Input(
            isWorking: working,
            avatarName: name,
            password: password,
            tosAccepted: tosAccepted,
            customStartMode: customStartMode,
            customStartInput: customStartInput,
            selectedDestination: selectedDest,
            needsMfa: mfaMessage != nil,
            mfaInput: mfaCode,
            gridKey: grid.key,
            gridOrigin: gridOrigin,
            customGrids: customGrids,
            customStartGridMismatch: customStartGridMismatch
        )
    }

    private var canSubmitLogin: Bool {
        LoginFormValidator.canSubmit(loginValidationInput)
    }

    private var isAnySecondarySheetOpen: Bool {
        joinSheetOpen || languageSheetOpen || appearanceSheetOpen || bugReportsSheetOpen || helpSheetOpen || backupRestoreSheetOpen
            || retainedChatSheetOpen || offlineHubSheetOpen
    }

    private var currentOfflineOutboxScope: String {
        OfflineOutboxStore.canonicalAccountScope(gridKey: grid.key, accountName: name)
    }

    private var offlineHubAccountOptions: [OfflineHubAccountOption] {
        var options: [OfflineHubAccountOption] = []
        var seenScopes = Set<String>()
        let currentScope = currentOfflineOutboxScope
        if !currentScope.isEmpty {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            options.append(
                OfflineHubAccountOption(
                    gridKey: grid.key,
                    accountName: trimmedName,
                    displayLabel: "\(trimmedName) (\(grid.label))",
                    canonicalScope: currentScope
                )
            )
            seenScopes.insert(currentScope)
        }
        for profile in profiles {
            let scope = OfflineOutboxStore.canonicalAccountScope(
                gridKey: profile.gridKey,
                accountName: profile.name
            )
            guard !scope.isEmpty, seenScopes.insert(scope).inserted else { continue }
            let gridLabel = SessionBridge.displayLabel(forProfile: profile)
            options.append(
                OfflineHubAccountOption(
                    gridKey: profile.gridKey,
                    accountName: profile.name,
                    displayLabel: "\(profile.name) (\(gridLabel))",
                    canonicalScope: scope
                )
            )
        }
        return options
    }

    private func refreshOfflineOutboxPendingCount() {
        let scope = currentOfflineOutboxScope
        offlineOutboxPendingCount = scope.isEmpty
            ? 0
            : OfflineOutboxStore.shared.pendingCount(accountScope: scope)
    }

    /// The core JoinFlow gate for this grid (system grids only).
    private var createAccountAvailable: Bool {
        AccountCreationGate.isAccountCreationAvailable(grid: grid)
    }

    /// The core JoinFlow gate for the forgot-password offer — the
    /// same system-grid gate as create-account, per the core.
    private var forgotPasswordAvailable: Bool {
        AccountCreationGate.isForgotPasswordAvailable(grid: grid)
    }

    private var selectedCustomGridRecord: CustomGridRecord? {
        guard CustomGridRecord.isCustomGridKey(grid.key) else { return nil }
        return customGrids.first(where: { $0.key == grid.key })
            ?? CustomGridStore.record(forKey: grid.key)
    }

    private var customGridAccountLinks: OpenSimAccountLinks.ResolvedLinks {
        OpenSimAccountLinks.resolve(for: selectedCustomGridRecord)
    }

    private var failureMessage: String? {
        if case .failed(let message) = lifecycleStore.state {
            // Mirror cycle 814: a blank core failure renders
            // the localized could-not-connect / unknown-error
            // copy; a real server message shows verbatim.
            if message.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty {
                return LoginFailureLabels.localized(in: locale)
                    .connectionErrorMessage(detail: nil)
            }
            return message
        }
        return nil
    }

    private var mfaMessage: String? {
        if case .needsMfa(let message) = lifecycleStore.state { return message }
        return nil
    }

    private var hasAvatarName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var loginDisabledReason: String? {
        // Mirror cycle 814: when ToS acceptance is the only
        // blocker (validator precedence puts name/password
        // first), show the localized Android tos-required
        // copy naming this grid.
        if LoginFormValidator.blockingReason(
            for: loginValidationInput
        ) == .tosNotAccepted {
            return LoginFailureLabels.localized(in: locale)
                .tosRequiredMessage(gridLabel: grid.label)
        }
        return LoginGatingPolicy.disabledReason(
            for: loginValidationInput
        )
    }

    private var startLabel: String {
        switch start {
        case "home": return L10n.Shell.Login.home.localized(in: locale)
        case let value where value.hasPrefix("uri:"):
            if customStartMode, let dest = selectedDest { return dest.toDisplayLabel() }
            if customStartMode { return L10n.Shell.Login.customRegionOrSlurl.localized(in: locale) }
            if let label = selectedDestLabel, !label.isEmpty { return label }
            if let dest = selectedDest { return dest.toDisplayLabel() }
            let region = String(value.dropFirst(4).split(separator: "&").first ?? "")
            return L10n.Shell.Connected.regionValue.formatted(in: locale, values: ["region": region])
        default: return L10n.Shell.Login.lastLocation.localized(in: locale)
        }
    }

    private var viewerVersionLine: String {
        L10n.Shell.Login.viewerVersion.formatted(in: locale, ["version": installedAppVersion()])
    }

    private func profileChipLabel(_ profile: LoginProfile) -> String {
        "\(profile.name) · \(SessionBridge.displayLabel(forProfile: profile))"
    }

    private func selectGrid(_ candidate: linkpoint_base.Grid) {
        grid = candidate
        let defaults = UserDefaults.standard
        defaults.set(candidate.key, forKey: SessionBridge.Prefs.gridKey)
        let isCustom = SessionBridge.gridOrigin(for: candidate) == .custom
        defaults.set(isCustom ? candidate.loginUrl : "", forKey: SessionBridge.Prefs.customGridUrl)
        defaults.set(isCustom ? candidate.label : "", forKey: SessionBridge.Prefs.customGridLabel)
    }

    /// Resolves a parsed custom-start SLurl through `SlurlGridResolver` before
    /// updating active grid or start state. Matched built-in and saved custom
    /// grids switch via `selectGrid(_:)` (which reloads per-grid ToS and clears
    /// MFA codes). Unrecognized hosts fail closed without overwriting `grid` or
    /// `start`.
    private func applyResolvedCustomStartDestination(_ dest: SlurlDestination, persistStart: Bool) {
        let latestCustomGrids = CustomGridStore.load()
        customGrids = latestCustomGrids
        selectedDest = dest
        let resolution = SlurlGridResolver.resolve(gridHost: dest.gridHost, customGrids: latestCustomGrids)
        switch resolution {
        case .unspecified:
            start = dest.toStartLocationUri()
            if persistStart {
                UserDefaults.standard.set(start, forKey: SessionBridge.Prefs.startLocation)
            }
        case .builtIn(let key):
            selectGrid(SessionBridge.grid(forKey: key))
            start = dest.toStartLocationUri()
            if persistStart {
                UserDefaults.standard.set(start, forKey: SessionBridge.Prefs.startLocation)
            }
        case .custom(let record):
            selectGrid(linkpoint_base.Grid(key: record.key, label: record.label, loginUrl: record.loginUrl))
            start = dest.toStartLocationUri()
            if persistStart {
                UserDefaults.standard.set(start, forKey: SessionBridge.Prefs.startLocation)
            }
        case .unrecognized:
            // Fail closed: keep the prior grid and start location intact while
            // surfacing the inline warning and Add Custom Grid onboarding action.
            break
        }
    }

    private func prefillCustomGridForm(forHost host: String) {
        editingCustomGridKey = nil
        stagedGridInfo = nil
        fetchedGridInfoInForm = false
        if let prefill = SlurlGridResolver.prefillCustomGrid(forHost: host) {
            customGridName = prefill.label
            customGridUri = prefill.loginUrl
        } else {
            customGridName = host
            customGridUri = ""
        }
        customGridAllowInsecureHTTP = false
        customGridAllowInsecureTls = false
        customGridError = nil
        customGridStatusMessage = nil
        addingCustomGrid = true
    }

    private func resetCustomGridForm() {
        addingCustomGrid = false
        editingCustomGridKey = nil
        customGridName = ""
        customGridUri = ""
        customGridError = nil
        customGridStatusMessage = nil
        customGridAllowInsecureHTTP = false
        customGridAllowInsecureTls = false
        stagedGridInfo = nil
        fetchedGridInfoInForm = false
    }

    private func openEditCustomGridForm() {
        guard let record = selectedCustomGridRecord else { return }
        editingCustomGridKey = record.key
        customGridName = record.label
        customGridUri = record.loginUrl
        customGridAllowInsecureHTTP = record.allowInsecureHTTP
        customGridAllowInsecureTls = record.allowInsecureTls
        stagedGridInfo = OpenSimGridInfo(
            gridName: record.label,
            gridNick: record.gridNick,
            loginUrl: record.loginUrl,
            welcomeUrl: record.welcomeUrl,
            economyUrl: record.economyUrl,
            helpUrl: record.helpUrl,
            registerUrl: record.registerUrl,
            passwordUrl: record.passwordUrl
        )
        fetchedGridInfoInForm = false
        customGridError = nil
        customGridStatusMessage = nil
        addingCustomGrid = true
    }

    private func fetchGridInfoForForm() {
        let trimmedUri = customGridUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUri.isEmpty, !fetchingGridInfo else { return }
        fetchingGridInfo = true
        customGridError = nil
        customGridStatusMessage = nil
        let allowHTTP = customGridAllowInsecureHTTP
        Task {
            do {
                let result = try await OpenSimGridInfoClient.fetch(
                    loginURL: trimmedUri,
                    allowInsecureHTTP: allowHTTP
                )
                await MainActor.run {
                    fetchingGridInfo = false
                    if let resolvedName = result.resolvedGridName, !resolvedName.isEmpty {
                        customGridName = resolvedName
                    }
                    customGridUri = result.resolvedLoginUrl
                    stagedGridInfo = result.info
                    fetchedGridInfoInForm = true
                    customGridError = nil
                    customGridStatusMessage = L10n.Login.gridInfoLoaded.localized(in: locale)
                }
            } catch is CancellationError {
                await MainActor.run {
                    fetchingGridInfo = false
                }
            } catch {
                await MainActor.run {
                    fetchingGridInfo = false
                    customGridError = error.localizedDescription
                }
            }
        }
    }

    private func refreshSelectedCustomGrid() {
        guard let record = selectedCustomGridRecord, !refreshingCustomGrid else { return }
        refreshingCustomGrid = true
        customGridError = nil
        customGridStatusMessage = nil
        Task {
            do {
                let result = try await OpenSimGridInfoClient.fetch(
                    loginURL: record.loginUrl,
                    allowInsecureHTTP: record.allowInsecureHTTP
                )
                await MainActor.run {
                    refreshingCustomGrid = false
                    let updatedLabel = result.resolvedGridName ?? record.label
                    if let updated = CustomGridStore.upsert(
                        label: updatedLabel,
                        loginUrl: result.resolvedLoginUrl,
                        allowInsecureHTTP: record.allowInsecureHTTP,
                        gridNick: result.info.gridNick,
                        welcomeUrl: result.info.welcomeUrl,
                        registerUrl: result.info.registerUrl,
                        passwordUrl: result.info.passwordUrl,
                        helpUrl: result.info.helpUrl,
                        economyUrl: result.info.economyUrl,
                        preserveExistingMetadata: false,
                        key: record.key
                    ) {
                        customGrids = CustomGridStore.load()
                        selectGrid(linkpoint_base.Grid(
                            key: updated.key,
                            label: updated.label,
                            loginUrl: updated.loginUrl
                        ))
                        customGridStatusMessage = L10n.Login.gridInfoLoaded.localized(in: locale)
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    refreshingCustomGrid = false
                }
            } catch {
                await MainActor.run {
                    refreshingCustomGrid = false
                    customGridError = error.localizedDescription
                }
            }
        }
    }

    private func saveCustomGridFromForm() {
        let trimmedName = customGridName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUri = customGridUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedUri.isEmpty else {
            // Mirror cycle 814: blank name/URI is invalid
            // input, not a silent no-op.
            customGridError = LoginFailureLabels
                .localized(in: locale)
                .invalidInputMessage(detail: nil)
            return
        }
        if let failureMessage = LoginTransportSecurity.validateLoginURL(
            trimmedUri,
            gridKey: CustomGridStore.legacyCustomKey,
            allowInsecureHTTP: true
        ).failureMessage {
            customGridError = failureMessage
            return
        }
        guard let record = CustomGridStore.upsert(
            label: trimmedName,
            loginUrl: trimmedUri,
            allowInsecureHTTP: customGridAllowInsecureHTTP,
            allowInsecureTls: customGridAllowInsecureTls,
            gridNick: stagedGridInfo?.gridNick,
            welcomeUrl: stagedGridInfo?.welcomeUrl,
            registerUrl: stagedGridInfo?.registerUrl,
            passwordUrl: stagedGridInfo?.passwordUrl,
            helpUrl: stagedGridInfo?.helpUrl,
            economyUrl: stagedGridInfo?.economyUrl,
            preserveExistingMetadata: !fetchedGridInfoInForm,
            key: editingCustomGridKey
        ) else {
            return
        }
        customGrids = CustomGridStore.load()
        selectGrid(linkpoint_base.Grid(key: record.key, label: record.label, loginUrl: record.loginUrl))
        if let pendingNotice = unresolvedSlurlNotice {
            applyResolvedDestination(pendingNotice.destination, fromExternalLink: true)
            unresolvedSlurlNotice = nil
        }
        resetCustomGridForm()

        // Re-evaluate any pending custom start destination so saving a matching
        // custom grid immediately clears the warning and applies the target region.
        if customStartMode, let pendingDest = selectedDest ?? SlurlParser.parse(customStartInput) {
            applyResolvedCustomStartDestination(pendingDest, persistStart: true)
        }
    }

    private func requestDeleteSelectedCustomGrid() {
        let deletedKey = grid.key
        let gridName = grid.label
        guard CustomGridRecord.isCustomGridKey(deletedKey) else { return }
        pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
            .deleteCustomGrid,
            name: gridName,
            cancelLabel: L10n.Common.cancel.localized(in: locale)
        ) {
            deleteCustomGrid(key: deletedKey)
        }
    }

    private func deleteCustomGrid(key deletedKey: String) {
        guard CustomGridRecord.isCustomGridKey(deletedKey) else { return }
        customGrids = CustomGridStore.remove(key: deletedKey)
        _ = OfflineOutboxStore.shared.clearGrid(gridKey: deletedKey)
        if grid.key == deletedKey {
            selectGrid(SessionBridge.builtInGrids[0])
        }
        refreshOfflineOutboxPendingCount()
    }

    private func confirmInsecureHTTPLogin() {
        if CustomGridRecord.isCustomGridKey(grid.key) {
            CustomGridStore.setAllowInsecureHTTP(true, forKey: grid.key)
            customGrids = CustomGridStore.load()
        }
        pendingInsecureHTTPConfirmation = nil
        attemptLogin(allowInsecureHTTP: true)
    }

    /// Applies an external SLurl destination received while
    /// disconnected (mirror cycle 74, Android
    /// LoginScreen.kt:92-100 `LaunchedEffect(pendingLoginDest)`):
    /// resolves the host through `GridRegistry` across built-in
    /// and saved custom grids, switches the grid picker and start
    /// location on a unique match, or surfaces an inline recovery
    /// notice on unknown/ambiguous hosts without overwriting the
    /// active start location.
    private func applyPendingLoginDestination(_ dest: SlurlDestination) {
        customStartMode = true
        customStartInput = SlurlGridResolver.editableInput(for: dest)
        applySlurlDestination(dest, fromExternalLink: true)
        lifecycleStore.consumePendingLoginDestination()
    }

    private func applySlurlDestination(_ dest: SlurlDestination, fromExternalLink: Bool) {
        let trimmedHost = dest.gridHost?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedHost.isEmpty else {
            unresolvedSlurlNotice = nil
            applyResolvedDestination(dest, fromExternalLink: fromExternalLink)
            return
        }

        switch GridRegistry.resolveHost(trimmedHost) {
        case .builtIn(let key):
            unresolvedSlurlNotice = nil
            selectGrid(SessionBridge.grid(forKey: key))
            applyResolvedDestination(dest, fromExternalLink: fromExternalLink)
        case .custom(let record):
            unresolvedSlurlNotice = nil
            customGrids = CustomGridStore.load()
            selectGrid(linkpoint_base.Grid(key: record.key, label: record.label, loginUrl: record.loginUrl))
            applyResolvedDestination(dest, fromExternalLink: fromExternalLink)
        case .ambiguous(let records):
            selectedDest = dest
            unresolvedSlurlNotice = .ambiguous(host: trimmedHost, records: records, destination: dest)
        case .unknown(let host):
            selectedDest = dest
            unresolvedSlurlNotice = .unknown(host: host, destination: dest)
        }
    }

    private func applyResolvedDestination(_ dest: SlurlDestination, fromExternalLink: Bool) {
        selectedDest = dest
        selectedDestLabel = nil
        start = dest.toStartLocationUri()
        if fromExternalLink {
            UserDefaults.standard.set(start, forKey: SessionBridge.Prefs.startLocation)
            customStartMode = true
            customStartInput = SlurlGridResolver.editableInput(for: dest)
        }
    }

    private func selectLoginMenuDestination(_ destination: SlurlDestination, label: String) {
        customStartMode = false
        unresolvedSlurlNotice = nil
        selectedDest = destination
        selectedDestLabel = label
        start = destination.toStartLocationUri()
    }

    private func reloadLoginDestinations() {
        loginDestinationMenu = LoginDestinationStore.menuSnapshot(
            gridKey: grid.key,
            name: name
        )
    }

    private func clearLoginDestinationHistory() {
        let isStarterSelected = loginDestinationMenu.starterDestinations.contains {
            $0.startLocationUri == start
        }
        LoginDestinationStore.clear(gridKey: grid.key, name: name)
        if !customStartMode && start.hasPrefix("uri:") && !isStarterSelected {
            selectedDest = nil
            selectedDestLabel = nil
            start = "last"
        }
        reloadLoginDestinations()
    }

    private func openAddCustomGridForm(forHost host: String) {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let derivedName = CustomGridStore.parsedHostAuthority(from: trimmedHost)?.host ?? trimmedHost
        customGridName = derivedName
        customGridUri = trimmedHost.contains("://") ? trimmedHost : "https://\(trimmedHost)/"
        customGridError = nil
        customGridAllowInsecureHTTP = false
        customGridAllowInsecureTls = false
        addingCustomGrid = true
    }

    var body: some View {
        // linkpoint-theme-opt-out: root navigation host for the login flow
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    loginHeaderSection

                    LoginPackFormContainerView(navChrome: theme.layout.navChrome) {
                        loginGridSection

                        loginProfilesSection

                        loginCredentialsSection

                        loginMfaAccountSection

                        loginStartSection

                        loginRememberTosSection

                        loginStatusActionsSection
                    }
                }
                // O3 §7 fullscreen-capable (mirror cycle 137): the
                // login IS fullscreen on iOS by form factor — a
                // single scrolling column — so the form column caps
                // at 480pt on wide screens (iPad) instead of
                // stretching; the 24pt outer padding is the
                // safe-area margin, not form width. On a phone the
                // cap never binds and the layout is unchanged.
                .frame(maxWidth: CGFloat(loginFormColumnMaxWidth))
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                loginToolbarContent
            }
            // CRT overlay (mirror cycle 358, Android
            // LoginScreen.kt:1082): Pip-Boy only, per the cycle-353
            // CRT reconciliation (one rule, default TRUE at every
            // layer, Pip-Boy only).
            .overlay {
                LoginCrtOverlayMountView(
                    navChrome: theme.layout.navChrome,
                    crtEnabled: CrtEffectsPreference.shared.isEnabled
                )
            }
            // External SLurl while disconnected or after cross-grid
            // logout handoff: a pending login destination from the
            // lifecycle store applies immediately on appear and on
            // subsequent changes, then is consumed.
            .onChange(of: lifecycleStore.pendingLoginDestination, initial: true) { _, dest in
                if let dest { applyPendingLoginDestination(dest) }
            }
            .onChange(of: lifecycleStore.pendingAccountCreationRequest, initial: true) { _, requested in
                if requested, lifecycleStore.consumeAccountCreationRequest() {
                    joinSheetOpen = true
                }
            }
            // TPV compliance (mirror cycle 110): switching grids
            // reloads THAT grid's stored ToS acceptance — accepting
            // on one grid never accepts on another. Keyed on
            // grid.key (String, Equatable) rather than the Grid
            // itself: a Kotlin data class carries no Swift
            // Equatable conformance to hang onChange on.
            .onChange(of: grid.key) { _, newGridKey in
                tosAccepted = TosAcceptance.isAccepted(gridKey: newGridKey)
                mfaCode = ""
                handleAccountIdentityChanged()
            }
            .onChange(of: name) { _, _ in
                mfaCode = ""
                handleAccountIdentityChanged()
            }
            .onChange(of: password) { _, newPassword in
                if !isProgrammaticPasswordUpdate {
                    passwordEditedManually = !newPassword.isEmpty
                    unlockedAccountKey = nil
                    biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
                        current: biometricUnlockFeedback,
                        event: .manualPasswordEdit
                    )
                }
                syncLoginDraftToHost()
            }
            .onChange(of: passwordVisible) { _, _ in
                syncLoginDraftToHost()
            }
            .onChange(of: customStartMode) { _, _ in
                syncLoginDraftToHost()
            }
            .onChange(of: customStartInput) { _, _ in
                syncLoginDraftToHost()
            }
            .onChange(of: start) { _, _ in
                syncLoginDraftToHost()
            }
            // Mirror cycle 341: the login list follows the bridge's
            // published saved profiles (a login-time record lands
            // here), and the Remember toggle flows into the bridge
            // so the login-time record + MFA-hash save gate on the
            // user's choice (O-341-1).
            .onChange(of: lifecycleStore.savedProfiles) { _, next in
                profiles = next
            }
            .onChange(of: remember) { _, next in
                lifecycleStore.setRememberName(next)
            }
            // Layout packs + theme (mirror cycle 35): the login screen
            // wears the current theme — background from the scheme,
            // field corners from the layout pack.
            .linkpointScreenSurface()
            .linkpointFont(.body)
        }
        // Single instance: the sheet is driven by one Bool, so a
        // second CREATE ACCOUNT tap while it is open does nothing.
        .sheet(isPresented: $joinSheetOpen) {
            AccountCreationSheetView(
                onJoin: applyJoinPrefill,
                onClose: { joinSheetOpen = false }
            )
            .linkpointScreenSurface()
        }
        .sheet(isPresented: $languageSheetOpen) {
            LanguagePickerSheet(
                selectedTag: renderingSettingsStore.activeLanguagePickerTag,
                onSelect: { tag in
                    renderingSettingsStore.applyAppLanguageSelection(tag: tag)
                }
            )
            .linkpointScreenSurface()
        }
        .sheet(isPresented: $appearanceSheetOpen) {
            AppearanceView()
                .linkpointScreenSurface()
        }
        .sheet(isPresented: $bugReportsSheetOpen) {
            BugReportsView()
                .linkpointScreenSurface()
        }
        .sheet(isPresented: $helpSheetOpen) {
            HelpAndAboutView()
                .linkpointScreenSurface()
        }
        .sheet(isPresented: $backupRestoreSheetOpen) {
            SettingsBackupView(
                embeddedInNavigationStack: false,
                preLoginMode: true,
                onRestoreCompleted: {
                    reloadAfterBackupRestore()
                }
            )
            .linkpointScreenSurface()
        }
        .sheet(isPresented: $retainedChatSheetOpen) {
            RetainedChatSheetView(
                lines: socialChatStore.retainedChatSnapshot?.lines
                    ?? []
            )
            .linkpointScreenSurface()
        }
        .sheet(
            isPresented: $offlineHubSheetOpen,
            onDismiss: { refreshOfflineOutboxPendingCount() },
            content: {
                OfflineCompanionHubView(
                    accountOptions: offlineHubAccountOptions,
                    initialScope: currentOfflineOutboxScope
                )
                .linkpointScreenSurface()
            }
        )
        .destructiveConfirmation($pendingDestructiveAction)
        .onAppear {
            lifecycleStore.refreshDiagnosticsState()
            launchModals.setExternalOverlayOpen(isAnySecondarySheetOpen)
            seedFromHostDraftIfNeeded()
            reloadLoginDestinations()
            refreshOfflineOutboxPendingCount()
            if let pendingDest = lifecycleStore.pendingLoginDestination {
                applyPendingLoginDestination(pendingDest)
            }
        }
        .onChange(of: name) { _, _ in
            refreshOfflineOutboxPendingCount()
        }
        .onChange(of: grid.key) { _, _ in
            refreshOfflineOutboxPendingCount()
        }
        .onChange(of: isAnySecondarySheetOpen) { _, open in
            launchModals.setExternalOverlayOpen(open)
        }
        .onDisappear {
            launchModals.setExternalOverlayOpen(false)
        }
        .alert(
            L10n.Login.insecureHttpTitle.key,
            isPresented: Binding(
                get: { pendingInsecureHTTPConfirmation != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingInsecureHTTPConfirmation = nil
                    }
                }
            ),
            presenting: pendingInsecureHTTPConfirmation
        ) { _ in
            Button(L10n.Login.insecureHttpConfirm.key, role: .destructive) {
                confirmInsecureHTTPLogin()
            }
            .accessibilityIdentifier("login_insecure_http_confirm")
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingInsecureHTTPConfirmation = nil
            }
            .accessibilityIdentifier("login_insecure_http_cancel")
        } message: { confirmation in
            Text(L10n.Login.insecureHttpMessage.formatted(in: locale, values: ["host": confirmation.host]))
        }
    }

    // Body sections split verbatim (Appetize step 12: the compiler
    // could not type-check the single ~740-line body expression in
    // reasonable time). Content is unchanged; only scaffolding added.

    @ViewBuilder
    private var loginHeaderSection: some View {
        // Pack header (mirror cycle 358, Android
        // LoginScreen.kt:327): the four new packs carry
        // their own header above the logo lockup; the
        // eight legacy chromes render nothing here, so
        // their header is unchanged. `crtEnabled` is
        // passed explicitly (D357-1 precedent).
        LoginPackHeaderView(
            navChrome: theme.layout.navChrome,
            crtEnabled: CrtEffectsPreference.shared.isEnabled
        )
        VStack(alignment: .leading, spacing: 4) {
            // PR #7 logo lockup (mirror cycle 81): the
            // title/subtitle colours resolve through the
            // lockup spec (ink/ink2 enforced to WCAG AA
            // 4.5:1 against bg and surf), and the pair is
            // ONE image-role VoiceOver stop carrying the
            // Full-variant description. The version line
            // stays a separate, ordinary text stop below
            // it. Text styles scale with Dynamic Type, so
            // the lockup holds at 200% with no font-scale
            // division anywhere (the Android bug PR #7
            // fixes has no iOS analogue).
            let lockupColours = LinkpointLogoSpec.resolveLockupTextColours(
                ink: theme.scheme.onSurface, ink2: theme.scheme.onSurfaceVariant,
                bg: theme.scheme.background, surf: theme.scheme.surface
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(LinkpointLogoSpec.lockupTitle)
                    .linkpointFont(34)
                    .fontWeight(.bold)
                    .foregroundStyle(lockupColours.title.color)
                Text(LinkpointLogoSpec.lockupSubtitle)
                    .linkpointFont(15)
                    .fontWeight(.medium)
                    .foregroundStyle(lockupColours.subtitle.color)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LinkpointLogoSpec.defaultFullContentDescription)
            .accessibilityHint(Text(LocalizedStringKey("login.toggle_logo_animation")))
            .accessibilityAddTraits(.isImage)
            .onTapGesture {
                logoAnimationEnabled.toggle()
            }
            Text(viewerVersionLine)
                .linkpointFont(15)
                .foregroundStyle(.secondary)
            // O3 spec §3 (mirror cycle 137, pc e044a841): the logo
            // lockup and version line serve as the production header;
            // the internal screen code (LOGIN · 4010) is not rendered.
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var loginGridSection: some View {
        // Grid picker — Menu is the iOS-native picker for a
        // short list; no custom dropdown is invented.
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.Shell.Login.grid.key)
                .linkpointFont(12)
                .foregroundStyle(.secondary)
                .linkpointHeading(.h2)
            Menu {
                ForEach(SessionBridge.builtInGrids, id: \.key) { candidate in
                    Button(candidate.label) { selectGrid(candidate) }
                }
                if !customGrids.isEmpty {
                    Divider()
                    ForEach(customGrids) { record in
                        Button(record.label) {
                            selectGrid(linkpoint_base.Grid(
                                key: record.key,
                                label: record.label,
                                loginUrl: record.loginUrl
                            ))
                        }
                    }
                }
                Divider()
                Button(LocalizedStringKey("login.add_custom_grid")) {
                    resetCustomGridForm()
                    addingCustomGrid = true
                }
            } label: {
                HStack {
                    Text(grid.label)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            }
            .disabled(working)
            .accessibilityIdentifier("login_grid_picker")

            if CustomGridRecord.isCustomGridKey(grid.key) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: grid.loginUrl)
                        .linkpointFont(12)
                        .foregroundStyle(.secondary)
                        .accessibleLineLimit(1)
                        .truncationMode(.middle)
                    AccessibleAdaptiveStack(
                        horizontalAlignment: .center,
                        verticalAlignment: .leading,
                        spacing: 12,
                        verticalSpacing: 8
                    ) {
                        AccessibleFittingStack(spacing: 12, verticalSpacing: 8) {
                            Button {
                                openEditCustomGridForm()
                            } label: {
                                Text(L10n.Login.editCustomGrid.key)
                                    .linkpointFont(13)
                            }
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .disabled(working || refreshingCustomGrid)
                            .accessibilityLabel(Text(L10n.Login.editCustomGrid.key))
                            .accessibilityIdentifier("login_edit_custom_grid")

                            Button {
                                refreshSelectedCustomGrid()
                            } label: {
                                Text(
                                    refreshingCustomGrid
                                        ? L10n.Login.refreshingGridInfo.key
                                        : L10n.Login.refreshCustomGrid.key
                                )
                                .linkpointFont(13)
                            }
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .disabled(working || refreshingCustomGrid)
                            .accessibilityLabel(Text(L10n.Login.refreshCustomGrid.key))
                            .accessibilityIdentifier("login_refresh_custom_grid")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Button(role: .destructive) {
                            requestDeleteSelectedCustomGrid()
                        } label: {
                            Text(L10n.Login.deleteCustomGrid.key)
                                .linkpointFont(13)
                        }
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .disabled(working || refreshingCustomGrid)
                        .accessibilityLabel(Text(L10n.Login.deleteCustomGrid.key))
                        .accessibilityHint(AppLocalization.string(.loginDeleteCustomGridHint, locale: locale))
                        .accessibilityIdentifier("login_delete_custom_grid")
                    }
                    if !addingCustomGrid, let customGridError {
                        Text(customGridError)
                            .linkpointFont(13)
                            .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                            .linkpointPoliteStatus(customGridError)
                            .accessibilityIdentifier("login_custom_grid_error")
                    } else if !addingCustomGrid, let customGridStatusMessage {
                        Text(customGridStatusMessage)
                            .linkpointFont(13)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(customGridStatusMessage)
                            .accessibilityIdentifier("login_custom_grid_status")
                    }
                }
            }

            if let notice = unresolvedSlurlNotice {
                unresolvedSlurlNoticeView(for: notice)
            }

            if addingCustomGrid {
                VStack(alignment: .leading, spacing: 8) {
                    AccessibleLabeledField(
                        LocalizedStringKey("login.grid_name"),
                        accessibilityIdentifier: "login_custom_grid_name"
                    ) {
                        TextField(
                            LocalizedStringKey("login.grid_name_placeholder"),
                            text: $customGridName
                        )
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .disabled(working || fetchingGridInfo)
                        .padding(.horizontal, 12)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                        // Bevel per-field adoption
                        // (session 2254): the
                        // login custom-grid name
                        // field takes the s2066
                        // text-field bevel host
                        // (sunken, rimless),
                        // applied on the field
                        // control, label wrapper
                        // and URI sibling
                        // outside. One hundred
                        // eighty-seventh per-
                        // field adoption site,
                        // twentieth plain-field
                        // census gap after the
                        // labeled census
                        // completed at 144 opt-in
                        // call sites (session
                        // 2253 filter date days
                        // nineteenth; AO rename,
                        // Graphics preset-name
                        // and inventory alert
                        // fields deferred,
                        // system alert chrome;
                        // crash share editor is
                        // macOS fallback).
                        // Enabled forwarded from
                        // !working &&
                        // !fetchingGridInfo,
                        // matching the disabled
                        // gate; theme env
                        // already present on
                        // LoginView. The s2063
                        // gate keeps non-
                        // skeuomorph packs
                        // unchanged (host nil on
                        // shipped packs,
                        // G-544-1); overlay
                        // decorative and hit-
                        // test-transparent,
                        // label, binding,
                        // capitalization,
                        // autocorrection,
                        // disabled gate, padding,
                        // frame and background
                        // untouched.
                        .textFieldWellBevelHost(
                            enabled: !working && !fetchingGridInfo,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                    }
                    AccessibleLabeledField(
                        LocalizedStringKey("login.login_uri"),
                        accessibilityIdentifier: "login_custom_grid_uri"
                    ) {
                        TextField(
                            LocalizedStringKey("login.login_uri_placeholder"),
                            text: $customGridUri
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .disabled(working || fetchingGridInfo)
                        .padding(.horizontal, 12)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                        // Bevel per-field adoption
                        // (mirror cycle 1274):
                        // the login custom-grid
                        // URI field takes the
                        // s2066 text-field bevel
                        // host (sunken, rimless),
                        // applied on the field
                        // control, label wrapper
                        // outside and the name
                        // sibling already
                        // adopted (session
                        // 2254). One hundred
                        // eighty-eighth per-
                        // field adoption site,
                        // twenty-first plain-
                        // field census gap after
                        // the labeled census
                        // completed at 144 opt-in
                        // call sites (session
                        // 2254 custom-grid name
                        // twentieth; AO rename,
                        // Graphics preset-name
                        // and inventory alert
                        // fields deferred,
                        // system alert chrome;
                        // crash share editor is
                        // macOS fallback).
                        // Enabled forwarded from
                        // !working &&
                        // !fetchingGridInfo,
                        // matching the disabled
                        // gate; theme env
                        // already present on
                        // LoginView. The s2063
                        // gate keeps non-
                        // skeuomorph packs
                        // unchanged (host nil on
                        // shipped packs,
                        // G-544-1); overlay
                        // decorative and hit-
                        // test-transparent,
                        // label, binding,
                        // capitalization,
                        // autocorrection,
                        // keyboard type,
                        // disabled gate, padding,
                        // frame and background
                        // untouched.
                        .textFieldWellBevelHost(
                            enabled: !working && !fetchingGridInfo,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                    }
                    Button(
                        fetchingGridInfo
                            ? L10n.Login.fetchingGridInfo.key
                            : L10n.Login.fetchGridInfo.key
                    ) {
                        fetchGridInfoForForm()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(
                        working
                            || fetchingGridInfo
                            || customGridUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    .accessibilityLabel(Text(L10n.Login.fetchGridInfo.key))
                    .accessibilityIdentifier("login_fetch_grid_info")
                    if let customGridError {
                        Text(customGridError)
                            .linkpointFont(13)
                            .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                            .linkpointPoliteStatus(customGridError)
                            .accessibilityIdentifier("login_custom_grid_error")
                    } else if let customGridStatusMessage {
                        Text(customGridStatusMessage)
                            .linkpointFont(13)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(customGridStatusMessage)
                            .accessibilityIdentifier("login_custom_grid_status")
                    }
                    AccessibleSwitchRow(
                        title: L10n.Login.allowInsecureHttp.localized(in: locale),
                        isOn: $customGridAllowInsecureHTTP,
                        enabled: !working && !fetchingGridInfo,
                        accessibilityIdentifier: "login_custom_grid_allow_http"
                    )
                    // s1828: unverified-TLS opt-in for
                    // self-signed OpenSim https (Android
                    // 13c99ecc custom-grid toggle).
                    AccessibleSwitchRow(
                        title: L10n.Login.allowInsecureTls.localized(in: locale),
                        isOn: $customGridAllowInsecureTls,
                        enabled: !working && !fetchingGridInfo,
                        accessibilityIdentifier: "login_custom_grid_allow_insecure_tls"
                    )
                    HStack(spacing: 8) {
                        Button(LocalizedStringKey("login.save_custom_grid")) {
                            saveCustomGridFromForm()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .disabled(
                            working
                                || fetchingGridInfo
                                || customGridName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || customGridUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                        .accessibilityIdentifier("login_save_custom_grid")
                        Button(LocalizedStringKey("login.cancel_adding_grid"), role: .cancel) {
                            resetCustomGridForm()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        .disabled(working || fetchingGridInfo)
                        .accessibilityIdentifier("login_cancel_adding_grid")
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    @ViewBuilder
    private func unresolvedSlurlNoticeView(for notice: UnresolvedSlurlNotice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch notice {
            case .unknown(let host, let destination):
                let message = L10n.Shell.Login.unrecognizedGridHostMessage.formatted(
                    in: locale,
                    values: [
                        "host": host,
                        "destination": destination.toDisplayLabel(),
                    ]
                )
                Text(message)
                    .linkpointFont(13)
                    .foregroundStyle(.primary)
                    .linkpointPoliteStatus(message)
                    .accessibilityIdentifier("login_unresolved_grid_notice")
                HStack(spacing: 8) {
                    Button(L10n.Shell.Login.addCustomGridAction.key) {
                        openAddCustomGridForm(forHost: host)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(working)
                    .accessibilityIdentifier("login_add_grid_for_slurl")
                    Button(L10n.Common.dismiss.key, role: .cancel) {
                        unresolvedSlurlNotice = nil
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(working)
                    .accessibilityIdentifier("login_dismiss_unresolved_grid_notice")
                }
            case .ambiguous(let host, let records, let destination):
                let message = L10n.Shell.Login.ambiguousGridHostMessage.formatted(
                    in: locale,
                    values: [
                        "host": host,
                        "destination": destination.toDisplayLabel(),
                    ]
                )
                Text(message)
                    .linkpointFont(13)
                    .foregroundStyle(.primary)
                    .linkpointPoliteStatus(message)
                    .accessibilityIdentifier("login_ambiguous_grid_notice")
                ForEach(records) { record in
                    Button(record.label) {
                        customGrids = CustomGridStore.load()
                        selectGrid(linkpoint_base.Grid(
                            key: record.key,
                            label: record.label,
                            loginUrl: record.loginUrl
                        ))
                        applyResolvedDestination(destination, fromExternalLink: true)
                        unresolvedSlurlNotice = nil
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .disabled(working)
                    .accessibilityIdentifier("login_pick_ambiguous_grid_\(record.key)")
                }
                Button(L10n.Common.dismiss.key, role: .cancel) {
                    unresolvedSlurlNotice = nil
                }
                .buttonStyle(.bordered)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(working)
                .accessibilityIdentifier("login_dismiss_unresolved_grid_notice")
            }
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
        .padding(.top, 4)
    }

    @ViewBuilder
    private var loginProfilesSection: some View {
        // Saved profiles stay hidden on first run when no
        // profiles exist. When at least one profile is saved,
        // present selection in a compact disclosure group
        // below the grid selector so credentials remain
        // prominent and uncluttered.
        if !profiles.isEmpty {
            DisclosureGroup(isExpanded: $savedProfilesExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.Shell.Login.savedAccounts.key)
                        .linkpointFont(12)
                        .foregroundStyle(.secondary)
                        .linkpointHeading(.h2)
                    AccessibleAdaptiveStack(
                        horizontalAlignment: .center,
                        verticalAlignment: .leading,
                        spacing: 8
                    ) {
                        Menu {
                            Button(L10n.Shell.Login.customProfile.key) { applyProfile(nil) }
                            ForEach(profiles, id: \.label) { profile in
                                Button(profileChipLabel(profile)) { applyProfile(profile) }
                            }
                        } label: {
                            HStack {
                                Text(selectedProfile.map(profileChipLabel) ?? L10n.Shell.Login.customProfile.localized(in: locale))
                                    .accessibleLineLimit(1)
                                    .truncationMode(.tail)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down")
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight, alignment: .leading)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                        }
                        .layoutPriority(1)
                        .disabled(working)
                        .accessibilityLabel(Text(LocalizedStringKey("login.select_saved_profile")))
                        .accessibilityIdentifier("login_profile_picker")
                        AccessibleFittingStack(spacing: 8) {
                            Button { saveProfileFromForm() } label: {
                                Text(LocalizedStringKey("login.save_profile"))
                                    .accessibleLineLimit(1)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .disabled(working || name.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("login_save_profile")
                            Button(role: .destructive) { requestRemoveSelectedProfile() } label: {
                                Text(L10n.Login.removeProfile.key)
                                    .accessibleLineLimit(1)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .disabled(working || selectedProfile == nil)
                            .accessibilityIdentifier("login_remove_profile")
                        }
                    }
                }
                .padding(.top, 6)
            } label: {
                Text(verbatim: "\(L10n.Login.savedProfile.localized(in: locale)) (\(profiles.count))")
            }
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .accessibilityIdentifier("login_saved_profiles_disclosure")
        }
    }

    @ViewBuilder
    private var loginCredentialsSection: some View {
        AccessibleLabeledField(L10n.Login.avatarName.key) {
            TextField(
                text: $name,
                prompt: Text(L10n.Login.avatarNameExample.key)
            ) {
                Text(L10n.Login.avatarName.key)
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textContentType(.username)
            .focusEffectDisabled()
            .focused($focusedField, equals: .name)
            .disabled(working)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .linkpointFocusRing(
                isFocused: focusedField == .name,
                shape: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
            )
            .submitLabel(.next)
            .onSubmit { focusedField = .password }
            // Bevel per-field adoption
            // (session 2255): the login
            // avatar-name field takes
            // the s2066 text-field bevel
            // host (sunken, rimless),
            // applied on the field
            // control, label wrapper
            // outside. One hundred
            // eighty-ninth per-field
            // adoption site, twenty-
            // second plain-field census
            // gap after the labeled
            // census completed at 144
            // opt-in call sites (mirror
            // cycle 1274 custom-grid URI
            // twenty-first; AO rename,
            // Graphics preset-name and
            // inventory alert fields
            // deferred, system alert
            // chrome; crash share editor
            // is macOS fallback).
            // Enabled forwarded from
            // !working, matching the
            // disabled gate; theme env
            // already present on
            // LoginView. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host nil
            // on shipped packs,
            // G-544-1); overlay
            // decorative and hit-test-
            // transparent, label,
            // binding, capitalization,
            // autocorrection, content
            // type, focus, disabled
            // gate, padding, frame,
            // background, focus ring
            // and submit untouched.
            .textFieldWellBevelHost(
                enabled: !working,
                isRectangular: theme.layout.cornerSmall == 0,
                cornerSmallPt: theme.layout.cornerSmall)
        }

        if hasAvatarName {
            HStack {
                Spacer()
                Button { saveProfileFromForm() } label: {
                    Text(L10n.Common.save.key)
                        .accessibleLineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                .disabled(working)
                .accessibilityIdentifier("login_quick_save_profile")
            }
        }

        let passwordLabelKey = LocalSimulatorAutoStartPolicy.passwordLabelKey(
            gridKey: grid.key,
            origin: gridOrigin
        )
        let passwordHintKey = LocalSimulatorAutoStartPolicy.passwordHintKey(
            gridKey: grid.key,
            origin: gridOrigin
        )
        AccessibleLabeledField(LocalizedStringKey(passwordLabelKey)) {
            HStack(spacing: 4) {
                Group {
                    if passwordVisible {
                        TextField(LocalizedStringKey(passwordLabelKey), text: $password)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    } else {
                        SecureField(LocalizedStringKey(passwordLabelKey), text: $password)
                    }
                }
                .textContentType(.password)
                .focused($focusedField, equals: .password)
                .disabled(working)
                .accessibilityHint(passwordHintKey.map { Text(LocalizedStringKey($0)) } ?? Text(verbatim: ""))
                .submitLabel(.go)
                .onSubmit {
                    if canSubmitLogin {
                        attemptLogin()
                    }
                }
                .focusEffectDisabled()
                // Bevel per-field adoption
                // (mirror cycle 1275): the
                // login password field
                // (visible TextField /
                // SecureField group) takes
                // the s2066 text-field bevel
                // host (sunken, rimless),
                // applied on the field
                // control, label wrapper
                // and visibility toggle
                // outside. One hundred
                // ninetieth per-field
                // adoption site, twenty-
                // third plain-field census
                // gap after the labeled
                // census completed at 144
                // opt-in call sites
                // (session 2255 avatar name
                // twenty-second; AO rename,
                // Graphics preset-name and
                // inventory alert fields
                // deferred, system alert
                // chrome; crash share
                // editor is macOS
                // fallback). Enabled
                // forwarded from !working,
                // matching the disabled
                // gate; theme env already
                // present on LoginView.
                // The s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs, G-544-1);
                // overlay decorative and
                // hit-test-transparent,
                // label, binding,
                // capitalization,
                // autocorrection, content
                // type, focus, disabled
                // gate, hint, submit,
                // toggle, padding, frame,
                // background and focus
                // ring untouched.
                .textFieldWellBevelHost(
                    enabled: !working,
                    isRectangular: theme.layout.cornerSmall == 0,
                    cornerSmallPt: theme.layout.cornerSmall)

                passwordVisibilityToggleButton
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            .linkpointFocusRing(
                isFocused: focusedField == .password,
                shape: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
            )
        }
    }

    private var passwordVisibilityToggleButton: some View {
        Button {
            let wasFocused = (focusedField == .password)
            passwordVisible.toggle()
            if wasFocused {
                focusedField = .password
            }
        } label: {
            Image(systemName: passwordVisible ? "eye.slash" : "eye")
                .foregroundStyle(.secondary)
                .frame(
                    minWidth: AccessibleControlsDefaults.minControlRowHeight,
                    minHeight: AccessibleControlsDefaults.minControlRowHeight
                )
        }
        .buttonStyle(.linkpointFocusable)
        .disabled(working)
        .accessibilityLabel(
            passwordVisible
                ? L10n.Shell.Login.hidePassword.localized(in: locale)
                : L10n.Shell.Login.showPassword.localized(in: locale)
        )
        .accessibilityIdentifier("login_password_visibility_toggle")
    }

    @ViewBuilder
    private var loginMfaAccountSection: some View {
        if let mfaMessage {
            Text(mfaMessage)
                .linkpointFont(15)
                .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                // Mirror cycle 90 (PR #12): the NeedsMfa
                // message is a polite live region on the
                // trunk (linkpointPoliteStatus) — the iOS
                // translation posts it to VoiceOver when
                // it appears or changes.
                .linkpointPoliteStatus(mfaMessage)
        }

        if MfaHardeningPolicy.showsMfaField(
            needsMfa: mfaMessage != nil,
            grid: grid.key,
            input: mfaCode
        ) {
            AccessibleLabeledField(L10n.Login.authenticatorCode.key) {
                TextField(L10n.Login.authenticatorCode.key, text: $mfaCode)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.oneTimeCode)
                    .focusEffectDisabled()
                    // Bevel per-field adoption
                    // (session 2256): the login
                    // MFA authenticator-code
                    // field takes the s2066
                    // text-field bevel host
                    // (sunken, rimless), applied
                    // on the field control, label
                    // wrapper outside. One
                    // hundred ninety-first
                    // per-field adoption site,
                    // twenty-fourth plain-field
                    // census gap after the
                    // labeled census completed
                    // at 144 opt-in call sites
                    // (mirror cycle 1275 login
                    // password twenty-third; AO
                    // rename, Graphics preset-
                    // name and inventory alert
                    // fields deferred, system
                    // alert chrome; crash share
                    // editor is macOS fallback).
                    // Enabled forwarded from
                    // !working, matching the
                    // disabled gate; theme env
                    // already present on
                    // LoginView. The s2063 gate
                    // keeps non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // overlay decorative and
                    // hit-test-transparent,
                    // label, binding, keyboard,
                    // capitalization,
                    // autocorrection, content
                    // type, focus, disabled
                    // gate, padding, frame,
                    // background, focus ring,
                    // submit and change handler
                    // untouched.
                    .textFieldWellBevelHost(
                        enabled: !working,
                        isRectangular: theme.layout.cornerSmall == 0,
                        cornerSmallPt: theme.layout.cornerSmall)
                    .focused($focusedField, equals: .mfa)
                    .disabled(working)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                    .linkpointFocusRing(
                        isFocused: focusedField == .mfa,
                        shape: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                    )
                    .submitLabel(.go)
                    .onSubmit {
                        if canSubmitLogin {
                            attemptLogin()
                        }
                    }
                    .onChange(of: mfaCode) { _, newValue in
                        let filtered = MfaHardeningPolicy.filterMfaInput(newValue)
                        if filtered != newValue {
                            mfaCode = filtered
                        }
                    }
            }
        }

        // LINKS row: CREATE ACCOUNT + FORGOT PASSWORD?
        // - Linden system grids continue to follow `AccountCreationGate`
        //   (opening the Linden join sheet or Linden forgot-password URL).
        // - Custom OpenSim grids show Create Account / Forgot Password only
        //   when `/get_grid_info` provided a validated `registerUrl` or
        //   `passwordUrl`, opening both externally via `openURL` (never in
        //   the Linden WKWebView join sheet). When absent, buttons stay hidden.
        let customRegisterURL = createAccountAvailable ? nil : customGridAccountLinks.registerURL
        let customPasswordURL = forgotPasswordAvailable ? nil : customGridAccountLinks.passwordURL
        let showCreateAccount = createAccountAvailable || customRegisterURL != nil
        let showForgotPassword = forgotPasswordAvailable || customPasswordURL != nil
        if showCreateAccount || showForgotPassword {
            HStack(spacing: 24) {
                if showCreateAccount {
                    Button(L10n.Shell.Login.createAccount.key) {
                        if createAccountAvailable {
                            joinSheetOpen = true
                        } else if let customRegisterURL {
                            openURL(customRegisterURL)
                        }
                    }
                    .linkpointFont(15)
                    .fontWeight(.semibold)
                    .disabled(working)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityIdentifier("create-account")
                }
                if showForgotPassword {
                    Button(L10n.Shell.Login.forgotPassword.key) {
                        if forgotPasswordAvailable {
                            openURL(AccountCreationURLs.forgotPassword)
                        } else if let customPasswordURL {
                            openURL(customPasswordURL)
                        }
                    }
                    .linkpointFont(15)
                    .fontWeight(.semibold)
                    .disabled(working)
                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    .accessibilityIdentifier("forgot-password")
                }
            }
        }
    }

    @ViewBuilder
    private var loginStartSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L10n.Shell.Login.startAt.key)
                .linkpointFont(12)
                .foregroundStyle(.secondary)
                .linkpointHeading(.h2)
            Menu {
                Button(L10n.Shell.Login.lastLocation.key) {
                    customStartMode = false
                    selectedDest = nil
                    selectedDestLabel = nil
                    unresolvedSlurlNotice = nil
                    start = "last"
                }
                Button(L10n.Shell.Login.home.key) {
                    customStartMode = false
                    selectedDest = nil
                    selectedDestLabel = nil
                    unresolvedSlurlNotice = nil
                    start = "home"
                }
                if loginDestinationMenu.showPersonalDestinations,
                   !loginDestinationMenu.favorites.isEmpty {
                    Section(L10n.Shell.Login.favoritesSection.key) {
                        ForEach(loginDestinationMenu.favorites) { favorite in
                            Button {
                                selectLoginMenuDestination(
                                    favorite.destination,
                                    label: favorite.menuLabel
                                )
                            } label: {
                                Label(favorite.menuLabel, systemImage: "star.fill")
                            }
                        }
                    }
                }
                if loginDestinationMenu.showPersonalDestinations,
                   !loginDestinationMenu.recentRegions.isEmpty {
                    Section(L10n.Shell.Login.recentRegionsSection.key) {
                        ForEach(loginDestinationMenu.recentRegions) { recent in
                            Button {
                                selectLoginMenuDestination(
                                    recent.destination,
                                    label: recent.menuLabel
                                )
                            } label: {
                                Label(recent.menuLabel, systemImage: "clock")
                            }
                        }
                    }
                }
                if !loginDestinationMenu.starterDestinations.isEmpty {
                    Section(L10n.Shell.Login.starterDestinationsSection.key) {
                        ForEach(loginDestinationMenu.starterDestinations) { starter in
                            Button {
                                selectLoginMenuDestination(
                                    starter.destination,
                                    label: starter.label
                                )
                            } label: {
                                Label(starter.label, systemImage: "mappin.and.ellipse")
                            }
                        }
                    }
                }
                Divider()
                // Custom region or SLurl (mirror cycle 74,
                // Android LoginScreen.kt:299-315): opens
                // custom mode; a parseable field resolves its
                // grid host via GridRegistry and becomes the
                // start on a unique match.
                Button(L10n.Shell.Login.customRegionOrSlurl.key) {
                    customStartMode = true
                    selectedDestLabel = nil
                    if let parsed = SlurlParser.parse(customStartInput) {
                        applySlurlDestination(parsed, fromExternalLink: false)
                    } else {
                        selectedDest = nil
                        unresolvedSlurlNotice = nil
                    }
                }
                if loginDestinationMenu.showPersonalDestinations,
                   loginDestinationMenu.hasStoredPersonalHistory {
                    Button(L10n.Shell.Login.clearDestinationHistory.key, role: .destructive) {
                        clearLoginDestinationHistory()
                    }
                }
            } label: {
                HStack {
                    Text(startLabel)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
            }
            .disabled(working)
        }

        // Custom start field (mirror cycle 74, Android
        // LoginScreen.kt:323-355): region, Region/x/y/z,
        // or SLurl, parsed live. A parseable value becomes
        // the login `start` at once (and switches the grid
        // when the SLurl names a known grid); a non-blank
        // unparseable value shows the error line and the
        // login still uses the last valid start — it never
        // sends a malformed `uri:` to the grid.
        if customStartMode {
            VStack(alignment: .leading, spacing: 4) {
                AccessibleLabeledField(
                    L10n.Shell.Login.customStartLabel.key,
                    accessibilityIdentifier: "login_custom_start_input"
                ) {
                    TextField(L10n.Shell.Login.regionRegionXYZ.key, text: $customStartInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(working)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                        // Bevel per-field adoption
                        // (session 2257): the login
                        // custom-start field takes
                        // the s2066 text-field bevel
                        // host (sunken, rimless),
                        // applied on the field
                        // control, label wrapper
                        // outside. One hundred
                        // ninety-second per-field
                        // adoption site, twenty-
                        // fifth plain-field census
                        // gap after the labeled
                        // census completed at 144
                        // opt-in call sites (session
                        // 2256 login MFA twenty-
                        // fourth; AO rename,
                        // Graphics preset-name and
                        // inventory alert fields
                        // deferred, system alert
                        // chrome; crash share editor
                        // is macOS fallback).
                        // Enabled forwarded from
                        // !working, matching the
                        // disabled gate; theme env
                        // already present on
                        // LoginView. The s2063 gate
                        // keeps non-skeuomorph packs
                        // unchanged (host nil on
                        // shipped packs, G-544-1);
                        // overlay decorative and
                        // hit-test-transparent,
                        // label, binding,
                        // capitalization,
                        // autocorrection, disabled
                        // gate, padding, frame,
                        // background and change
                        // handler untouched.
                        .textFieldWellBevelHost(
                            enabled: !working,
                            isRectangular: theme.layout.cornerSmall == 0,
                            cornerSmallPt: theme.layout.cornerSmall)
                        .onChange(of: customStartInput) { _, raw in
                            if let parsed = SlurlParser.parse(raw) {
                                applySlurlDestination(parsed, fromExternalLink: false)
                            } else {
                                selectedDest = nil
                                unresolvedSlurlNotice = nil
                            }
                        }
                }
                if customStartInput.isEmpty {
                    Text(LocalizedStringKey("shell.login.custom_start_hint"))
                        .linkpointFont(13)
                        .foregroundStyle(.secondary)
                } else if unresolvedSlurlNotice == nil, let mismatch = customStartGridMismatch {
                    switch mismatch {
                    case .unrecognizedHost(let host):
                        let warningText = L10n.Shell.Login.unrecognizedGridHostWarning.formatted(
                            in: locale,
                            values: ["host": host]
                        )
                        VStack(alignment: .leading, spacing: 8) {
                            Text(warningText)
                                .linkpointFont(13)
                                .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                                .linkpointPoliteStatus(warningText)
                                .accessibilityIdentifier("login_custom_start_unrecognized_host_warning")
                            Button(L10n.Login.addCustomGrid.key) {
                                prefillCustomGridForm(forHost: host)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .disabled(working)
                            .accessibilityIdentifier("login_custom_start_add_grid")
                        }
                    case .mismatchedGrid(let host, let expectedGridKey):
                        let warningText = L10n.Shell.Login.mismatchedGridHostWarning.formatted(
                            in: locale,
                            values: ["host": host]
                        )
                        VStack(alignment: .leading, spacing: 8) {
                            Text(warningText)
                                .linkpointFont(13)
                                .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                                .linkpointPoliteStatus(warningText)
                                .accessibilityIdentifier("login_custom_start_mismatched_grid_warning")
                            Button(L10n.Shell.Login.switchToMatchedGrid.key) {
                                selectGrid(SessionBridge.grid(forKey: expectedGridKey))
                                if let dest = selectedDest {
                                    applyResolvedCustomStartDestination(dest, persistStart: false)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .disabled(working)
                            .accessibilityIdentifier("login_custom_start_switch_grid")
                        }
                    }
                } else if let dest = selectedDest {
                    Text(L10n.Shell.Login.destinationValue.formatted(in: locale, values: ["destination": dest.toDisplayLabel()]))
                        .linkpointFont(13)
                        .foregroundStyle(.secondary)
                } else if unresolvedSlurlNotice == nil {
                    Text(L10n.Shell.Login.enterAValidRegionName.key)
                        .linkpointFont(13)
                        .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                        // Mirror cycle 90 (PR #12): a
                        // validation error is a polite live
                        // region on the trunk — posted here
                        // when the error line appears.
                        .linkpointPoliteStatus(L10n.Shell.Login.enterAValidRegionName.localized(in: locale))
                }
            }
        }
    }

    @ViewBuilder
    private var loginRememberTosSection: some View {
        // Mirror cycle 90 (PR #12): the trunk's Remember
        // checkbox is a ThemedCheckboxRow — one merged
        // Role.Checkbox stop, >= 48dp. The iOS translation
        // is the native Toggle (D90.7/D90.9): it already
        // carries the toggle trait and the on/off value,
        // so the row adds only the 44pt floor (D90.1) and
        // the explicit label + value pinning the single
        // stop. The trunk's "Save password (encrypted)"
        // checkbox has NO iOS host — iOS stores no
        // password (see applyJoinPrefill) — and neither
        // does its "Clear saved" button (D90.9).
        AccessibleSwitchRow(
            title: L10n.Shell.Login.rememberMyNameOnThis.localized(in: locale),
            isOn: $remember,
            enabled: !working
        )
        .accessibilityValue(
            remember
                ? L10n.Shell.Common.onTitle.localized(in: locale)
                : L10n.Shell.Common.offTitle.localized(in: locale)
        )

        if !LocalSimulatorAutoStartPolicy.isPasswordOptional(gridKey: grid.key, origin: gridOrigin) {
            AccessibleSwitchRow(
                title: L10n.Shell.Login.savePasswordEncrypted.localized(in: locale),
                isOn: $savePassword,
                enabled: !working,
                accessibilityIdentifier: "login_save_password_toggle"
            )
            .accessibilityValue(
                savePassword
                    ? L10n.Shell.Common.onTitle.localized(in: locale)
                    : L10n.Shell.Common.offTitle.localized(in: locale)
            )

            if hasSavedPassword {
                HStack(spacing: 12) {
                    if password.isEmpty {
                        Button {
                            unlockSavedPasswordAndSignIn()
                        } label: {
                            Label {
                                Text(L10n.Shell.Login.unlockSavedPassword.key)
                            } icon: {
                                Image(systemName: "faceid")
                            }
                            .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(
                            working
                                || isUnlockingSavedPassword
                                || biometricUnlockFeedback?.canRetry == false
                        )
                        .accessibilityIdentifier("login_biometric_unlock_button")
                    }

                    Button(role: .destructive) {
                        requestClearSavedPasswordForCurrentAccount()
                    } label: {
                        Text(L10n.Shell.Login.clearSavedPassword.key)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(working || isUnlockingSavedPassword)
                    .accessibilityIdentifier("login_clear_saved_password")
                }
            }

            if let feedback = biometricUnlockFeedback {
                // Session 2077: ThemedInline adoption,
                // login biometric-unlock feedback (only
                // incumbent banner in this file). The
                // dynamic bannerRole maps through the
                // adoption plan (status -> neutral,
                // warning keeps its assertive override,
                // error assertive), font .footnote and
                // the token-gated announceInitial pass
                // through unchanged, no bottom action,
                // identifier and .id token keying below
                // preserved.
                let plan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: feedback.bannerRole,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message: feedback.messageKey
                        .localized(in: locale),
                    tone: plan.tone,
                    announcementOverride:
                        plan.announcementOverride,
                    announceInitial:
                        BiometricUnlockFeedbackPolicy
                        .shouldAnnounce(
                            token: biometricUnlockToken,
                            restoredToken:
                                biometricUnlockRestoredToken
                                ?? biometricUnlockToken
                        ),
                    font: .footnote
                )
                .accessibilityIdentifier("login_biometric_unlock_feedback")
                // Keyed by token: a new identical failure
                // is a new node and re-announces; a
                // restored banner keeps its token and
                // announceInitial=false, so recreation
                // stays silent.
                .id(biometricUnlockToken)
            }
            Color.clear
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
                .onAppear {
                    guard biometricUnlockRestoredToken == nil
                    else { return }
                    biometricUnlockRestoredToken =
                        biometricUnlockToken
                    guard biometricUnlockFeedback == nil
                    else { return }
                    if let restored = BiometricUnlockFeedbackPolicy
                        .feedback(
                            forMessageKeyRawValue: biometricUnlockMessageKeyRawValue
                                .isEmpty
                                ? nil
                                : biometricUnlockMessageKeyRawValue
                        ) {
                        biometricUnlockFeedback = restored
                    } else if !biometricUnlockMessageKeyRawValue
                        .isEmpty {
                        biometricUnlockMessageKeyRawValue = ""
                    }
                }
                .onChange(of: biometricUnlockFeedback) { _, newValue in
                    biometricUnlockMessageKeyRawValue =
                        newValue?.messageKey.rawValue ?? ""
                }
        }

        // Terms of Service presentation + explicit
        // acceptance (TPV compliance, mirror cycle 110,
        // Android LoginScreen.kt, 41e8d244). Login stays
        // blocked until the user accepts THIS grid's terms;
        // acceptance is persisted per grid and is the only
        // source of the agree_to_tos assertion (base
        // follow-up F110.2 — base still hardcodes it, so
        // this gate is the shell's honest half until base
        // lands the field). The ToS link opens EXTERNALLY
        // via openURL — never in a floater or WKWebView
        // sheet (the U-64 rule, same as FORGOT PASSWORD?).
        if LocalSimulatorAutoStartPolicy.requiresTermsAcceptance(gridKey: grid.key, origin: gridOrigin) {
            VStack(alignment: .leading, spacing: 8) {
                if let termsUrl = GridTerms.termsUrl(forGridKey: grid.key) {
                    Button(L10n.Shell.Login.readTosGrid.formatted(in: locale, values: ["grid": grid.label])) {
                        openURL(termsUrl)
                    }
                    .linkpointFont(15)
                    .disabled(working)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("login_tos_link")
                } else {
                    Text(L10n.Shell.Login.readTosWebsite.formatted(in: locale, values: ["grid": grid.label]))
                        .linkpointFont(13)
                        .foregroundStyle(.secondary)
                }
                AccessibleSwitchRow(
                    title: L10n.Shell.Login.iAgreeToTheTerms.localized(in: locale),
                    isOn: Binding(
                        get: { tosAccepted },
                        set: { accepted in
                            tosAccepted = accepted
                            TosAcceptance.setAccepted(accepted, gridKey: grid.key)
                            tosStatusAnnouncement = LoginGatingPolicy.tosAnnouncement(
                                accepted: accepted,
                                gridLabel: grid.label
                            )
                        }
                    ),
                    enabled: !working,
                    accessibilityIdentifier: "login_tos_checkbox"
                )
            }
            .linkpointPoliteStatus(tosStatusAnnouncement)
        }
    }

    @ViewBuilder
    private var loginStatusActionsSection: some View {
        if let disconnectNotice = lifecycleStore.sessionDisconnectNotice {
            let bannerActions = NetworkHandoverRecoveryPolicy
                .disconnectBannerActions(
                    kicked: disconnectNotice.kicked,
                    hasRetainedChat: socialChatStore
                        .retainedChatSnapshot?.isEmpty == false
                )
            let noticeStrings = NetworkHandoverRecoveryPolicy
                .DisconnectNoticeStrings(
                    defaultReason: L10n.Session.disconnectedNoResponse
                        .localized(in: locale),
                    kickedTitle: L10n.Session.disconnectKickedTitle
                        .localized(in: locale),
                    acknowledgeLabel: L10n.Session.disconnectAcknowledge
                        .localized(in: locale),
                    reconnectLabel: L10n.Session.disconnectReconnect
                        .localized(in: locale),
                    reconnectToRegionTemplate: L10n.Session
                        .disconnectReconnectToRegion.localized(in: locale),
                    detailInRegionTemplate: L10n.Session
                        .disconnectDetailInRegion.localized(in: locale)
                )
            ActionErrorBanner(
                message: disconnectNotice
                    .localizedBannerMessage(strings: noticeStrings),
                retryLabel: disconnectNotice
                    .localizedPrimaryBannerLabel(strings: noticeStrings),
                onRetry: bannerActions.showAcknowledge
                    ? {
                        lifecycleStore.dismissSessionDisconnectNotice()
                        socialChatStore.clearRetainedChat()
                    }
                    : (bannerActions.showReconnect && canSubmitLogin
                        ? { attemptLogin() } : nil),
                onDismiss: bannerActions.showDismiss
                    ? {
                        lifecycleStore.dismissSessionDisconnectNotice()
                        socialChatStore.clearRetainedChat()
                    }
                    : nil,
                messageAccessibilityIdentifier: "login_disconnect_notice",
                retryAccessibilityIdentifier: bannerActions.showAcknowledge
                    ? "login_disconnect_acknowledge"
                    : "login_disconnect_reconnect",
                dismissAccessibilityIdentifier: "login_disconnect_dismiss"
            )
            if bannerActions.showViewChat {
                Button {
                    retainedChatSheetOpen = true
                } label: {
                    Label(
                        L10n.Session.disconnectViewChat
                            .localized(in: locale),
                        systemImage: "text.bubble"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier(
                    "login_disconnect_view_chat"
                )
            }
        }

        if let failureMessage {
            Text(failureMessage)
                .linkpointFont(15)
                .foregroundStyle(theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast))
                .accessibilityIdentifier("login-error")
                // Mirror cycle 90 (PR #12): LoginUi.Failed
                // is an assertive live region on the trunk
                // (linkpointAssertiveAlert) — the iOS
                // translation posts it to VoiceOver when
                // it appears or changes.
                .linkpointAssertiveAlert(failureMessage)
        }

        if working {
            HStack(spacing: 12) {
                Button {} label: {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 44)
                        // Mirror cycle 90 (PR #12): the working
                        // state is an indeterminate progress
                        // with a polite live region on the trunk
                        // (LinkpointLoadingState) — the iOS
                        // translation speaks "Logging in" when
                        // the spinner appears.
                        .linkpointLoadingStatus(L10n.Shell.Login.loggingIn.localized(in: locale))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(true)

                Button(role: .cancel) {
                    lifecycleStore.cancelLogin()
                } label: {
                    Text(L10n.Common.cancel.key)
                        .linkpointFont(.body)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("login_cancel_button")
                .accessibilityLabel(L10n.Common.cancel.localized(in: locale))
            }
        } else {
            Button {
                attemptLogin()
            } label: {
                Text(mfaMessage != nil ? L10n.Shell.Login.verifyAndLogIn.key : L10n.Shell.Login.logIn.key)
                    .linkpointFont(.body)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!canSubmitLogin)
        }

        if let loginDisabledReason {
            Text(loginDisabledReason)
                .linkpointFont(13)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("login_disabled_reason")
        }

        Button {
            offlineHubSheetOpen = true
        } label: {
            let hubTitle: String = if offlineOutboxPendingCount > 0 {
                L10n.Shell.OfflineOutbox.hubButtonWithCount.localized(in: locale).substitutingPlaceholders(
                    ["count": "\(offlineOutboxPendingCount)"]
                )
            } else {
                L10n.Shell.OfflineOutbox.hubButton.localized(in: locale)
            }
            Label(hubTitle, systemImage: "tray.full")
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(working)
        .accessibilityIdentifier("login_offline_companion_hub")

        Button {
            backupRestoreSheetOpen = true
        } label: {
            Label(L10n.Shell.Login.restoreBackup.key, systemImage: "arrow.counterclockwise.circle")
                .linkpointFont(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .disabled(working)
        .accessibilityIdentifier("login_restore_backup_button")

        Text(L10n.Shell.Login.passwordsAreSentOnlyTo.key)
            .linkpointFont(13)
            .foregroundStyle(.secondary)

        // Not-Linden-Lab disclosure (TPV compliance,
        // mirror cycle 110, Android LoginScreen.kt,
        // 41e8d244 — same wording as the repo README).
        Text(TpvDisclosure.text)
            .linkpointFont(13)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("login_linden_disclosure")
    }

    private var loginLanguagePillPlan: AppLanguagePillPolicy.PillPlan {
        AppLanguagePillPolicy.pillPlan(
            selectedTag: renderingSettingsStore.activeLanguagePickerTag,
            systemTag: LanguageResolverValue.systemLanguageCode()
        )
    }

    @ToolbarContentBuilder
    private var loginToolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                languageSheetOpen = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: loginLanguagePillPlan.symbolName)
                    Text(verbatim: loginLanguagePillPlan.code)
                        .linkpointFont(.caption)
                        .fontWeight(.semibold)
                }
                .padding(.horizontal, 10)
                .frame(
                    minWidth: CGFloat(loginLanguagePillPlan.minTouchTargetPt),
                    minHeight: CGFloat(loginLanguagePillPlan.minTouchTargetPt)
                )
                .background(
                    theme.translucentSurfaceStyle(.ultraThinMaterial, reduceTransparency: reduceTransparency),
                    in: Capsule()
                )
            }
            .buttonStyle(.linkpointFocusableCapsule)
            .disabled(working)
            .accessibilityLabel(L10n.Shell.Language.pickerTitle.key)
            .accessibilityValue(
                LinkpointSpokenText.text(
                    loginLanguagePillPlan.accessibilityValue,
                    speechLanguageTag: loginLanguagePillPlan.speechLanguageTag
                )
            )
            .accessibilityIdentifier(loginLanguagePillPlan.accessibilityIdentifier)

            Menu {
                Button {
                    appearanceSheetOpen = true
                } label: {
                    Label {
                        Text(L10n.Shell.Connected.appearance.key)
                    } icon: {
                        Image(systemName: "paintbrush")
                    }
                }
                .accessibilityHint(Text(LocalizedStringKey("login.open_settings")))
                .accessibilityIdentifier("appearance-settings")

                Button {
                    backupRestoreSheetOpen = true
                } label: {
                    Label {
                        Text(L10n.Shell.Login.restoreBackup.key)
                    } icon: {
                        Image(systemName: "arrow.counterclockwise.circle")
                    }
                }
                .accessibilityIdentifier("login_menu_restore_backup_button")

                Button {
                    bugReportsSheetOpen = true
                } label: {
                    Label(
                        lifecycleStore.diagnosticsCrashCount > 0
                            ? L10n.Shell.Login.sendBugReportSaved.formatted(in: locale, values: ["count": "\(lifecycleStore.diagnosticsCrashCount)"])
                            : L10n.Shell.Crash.sendBugReport.localized(in: locale),
                        systemImage: "ladybug"
                    )
                }
                .accessibilityIdentifier("login_send_bug_report_button")

                Button {
                    helpSheetOpen = true
                } label: {
                    Label {
                        Text(L10n.Shell.Help.title.key)
                    } icon: {
                        Image(systemName: "questionmark.circle")
                    }
                }
                .accessibilityIdentifier("login_help_about_button")
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "ellipsis.circle")
                    if lifecycleStore.diagnosticsCrashCount > 0 {
                        let crashTokens = theme.statusTokens(
                            for: .error,
                            colourblindPreset: colourblindPreset,
                            highContrast: highContrast
                        )
                        Text(verbatim: "\(lifecycleStore.diagnosticsCrashCount)")
                            .linkpointFont(.caption2)
                            .fontWeight(.bold)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(crashTokens.foreground.color, in: Capsule())
                            .foregroundStyle(crashTokens.onSolid.color)
                    }
                }
                .frame(
                    minWidth: AccessibleControlsDefaults.minControlRowHeight,
                    minHeight: AccessibleControlsDefaults.minControlRowHeight
                )
            }
            .disabled(working)
            .accessibilityLabel(
                lifecycleStore.diagnosticsCrashCount > 0
                    ? "Options, \(lifecycleStore.diagnosticsCrashCount) crash reports saved"
                    : "Options"
            )
            .accessibilityIdentifier("login_options_menu")
        }
    }

    /// Reloads custom grids, saved login profiles, login destinations, and
    /// remembered pre-login settings immediately after a pre-login backup restore.
    private func reloadAfterBackupRestore() {
        let defaults = UserDefaults.standard
        let reloadedProfiles = LoginProfileStore.load(from: defaults)
        profiles = reloadedProfiles
        customGrids = CustomGridStore.load(from: defaults)
        if let currentSelection = selectedProfile,
           !reloadedProfiles.contains(where: { $0.normalizedIdentity() == currentSelection.normalizedIdentity() }) {
            selectedProfile = nil
        }
        grid = SessionBridge.grid(forKey: grid.key)
        reloadLoginDestinations()
        if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            renderingSettingsStore.loadRememberedPreLoginSettings(
                account: (gridKey: grid.key, name: name)
            )
        } else if let firstProfile = reloadedProfiles.first {
            renderingSettingsStore.loadRememberedPreLoginSettings(
                account: (gridKey: firstProfile.gridKey, name: firstProfile.name)
            )
        }
    }

    /// Credential prefill from a valid `join` handoff (U-64 §6):
    /// the decoded username fills the name field verbatim (no
    /// parseName normalisation at prefill time — the normal login
    /// path validates it when the user presses Log in), the decoded
    /// password fills the password field and lives ONLY there — it
    /// is never written to the remembered-name store, never logged,
    /// and is gone if the app closes without logging in. The
    /// remember-name half maps onto the existing per-name store:
    /// the toggle turns on and the name is saved, as if the user
    /// had typed it with Remember on. Remember-password has no M2
    /// effect (K-U64-4): there is no password store to set it on.
    /// The sheet closes; focus lands on Log in.
    private func applyJoinPrefill(username: String, password: String) {
        name = username
        self.password = password
        remember = true
        UserDefaults.standard.set(true, forKey: SessionBridge.Prefs.rememberName)
        UserDefaults.standard.set(username, forKey: SessionBridge.Prefs.rememberedName)
        focusedField = nil
    }

    private func currentAccountKey() -> LoginDraftAccountKey {
        LoginDraftAccountKey(gridKey: grid.key, avatarName: name)
    }

    private func refreshSavedPasswordState() {
        let hasSaved = lifecycleStore.hasSavedPassword(gridKey: grid.key, avatarName: name)
        hasSavedPassword = hasSaved
        savePassword = lifecycleStore.savePasswordPreference(gridKey: grid.key, avatarName: name)
    }

    private func seedFromHostDraftIfNeeded() {
        guard !didSeedFromHostDraft else {
            refreshSavedPasswordState()
            return
        }
        didSeedFromHostDraft = true
        lastDraftAccountKey = currentAccountKey()
        refreshSavedPasswordState()

        if let plan = lifecycleStore.restoreLoginDraftPlan(
            gridKey: grid.key,
            avatarName: name,
            biometricGateEnabled: true
        ) {
            isProgrammaticPasswordUpdate = true
            password = plan.password
            passwordVisible = plan.passwordVisible
            passwordEditedManually = plan.passwordEditedManually
            unlockedAccountKey = plan.unlockedAccountKey
            isProgrammaticPasswordUpdate = false
        }

        if let customStart = lifecycleStore.currentLoginDraftCustomStart() {
            customStartMode = customStart.customStartMode
            customStartInput = customStart.customStartInput
            start = customStart.start
            switch lifecycleStore.resolveRestoredLoginDestination(
                customStartMode: customStart.customStartMode,
                customStartInput: customStart.customStartInput,
                start: customStart.start
            ) {
            case .destination(let dest):
                selectedDest = dest
            case .none, .invalidCustomInput:
                selectedDest = nil
            }
        }
    }

    private func handleAccountIdentityChanged() {
        let currentKey = currentAccountKey()
        if LoginDraftRestorePolicy.isAccountChange(previous: lastDraftAccountKey, current: currentKey) {
            lifecycleStore.clearLoginDraft(reason: .accountChanged)
            isProgrammaticPasswordUpdate = true
            password = ""
            passwordVisible = false
            passwordEditedManually = false
            unlockedAccountKey = nil
            isProgrammaticPasswordUpdate = false
            if !customStartMode && start.hasPrefix("uri:") {
                selectedDest = nil
                selectedDestLabel = nil
                start = "last"
            }
            biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
                current: biometricUnlockFeedback,
                event: .accountOrGridChanged
            )
        }
        lastDraftAccountKey = currentKey
        refreshSavedPasswordState()
        reloadLoginDestinations()
    }

    private func syncLoginDraftToHost() {
        guard didSeedFromHostDraft else { return }
        lifecycleStore.syncLoginDraft(
            gridKey: grid.key,
            avatarName: name,
            password: password,
            passwordVisible: passwordVisible,
            passwordEditedManually: passwordEditedManually,
            unlockedAccountKey: unlockedAccountKey,
            customStartMode: customStartMode,
            customStartInput: customStartInput,
            start: start
        )
    }

    private func requestClearSavedPasswordForCurrentAccount() {
        let targetGridKey = grid.key
        let targetGridLabel = grid.label
        let targetName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
            .clearSavedPasswords,
            name: targetName,
            secondary: targetGridLabel,
            cancelLabel: L10n.Common.cancel.localized(in: locale)
        ) {
            clearSavedPassword(gridKey: targetGridKey, avatarName: targetName)
        }
    }

    private func clearSavedPassword(gridKey: String, avatarName: String) {
        _ = lifecycleStore.clearSavedPassword(gridKey: gridKey, avatarName: avatarName)
        hasSavedPassword = false
        savePassword = false
        unlockedAccountKey = nil
        biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
            current: biometricUnlockFeedback,
            event: .clearedSavedPassword
        )
        if !passwordEditedManually {
            isProgrammaticPasswordUpdate = true
            password = ""
            isProgrammaticPasswordUpdate = false
        }
    }

    private func unlockSavedPasswordAndSignIn() {
        let targetGridKey = grid.key
        let targetName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetName.isEmpty, !isUnlockingSavedPassword else { return }
        biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
            current: biometricUnlockFeedback,
            event: .unlockStarted
        )
        isUnlockingSavedPassword = true
        let reason = L10n.Shell.Login.biometricUnlockReason.formatted(
            in: locale,
            values: ["name": targetName]
        )
        Task { @MainActor in
            defer { isUnlockingSavedPassword = false }
            let outcome = await lifecycleStore.unlockSavedPassword(
                gridKey: targetGridKey,
                avatarName: targetName,
                reason: reason
            )
            // Ensure the user did not switch accounts while the prompt was visible.
            guard grid.key == targetGridKey,
                  name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetName.lowercased() else {
                return
            }
            switch outcome {
            case .unlocked(let unlockedPassword):
                biometricUnlockFeedback = nil
                isProgrammaticPasswordUpdate = true
                password = unlockedPassword
                passwordEditedManually = false
                unlockedAccountKey = LoginDraftAccountKey(gridKey: targetGridKey, avatarName: targetName)
                isProgrammaticPasswordUpdate = false
                savePassword = true
                hasSavedPassword = true
                if canSubmitLogin {
                    attemptLogin()
                }
            case .notFound, .cancelled, .unavailable, .failed:
                if let feedback = BiometricUnlockFeedbackPolicy.feedback(for: outcome) {
                    biometricUnlockToken = BiometricUnlockFeedbackPolicy
                        .nextAnnouncementToken(
                            current: biometricUnlockToken
                        )
                    biometricUnlockFeedback = feedback
                    if feedback.shouldClearSavedPasswordAvailability {
                        hasSavedPassword = false
                        savePassword = false
                    }
                    if feedback.shouldFocusPasswordField {
                        focusedField = .password
                    }
                }
            }
        }
    }

    /// Apply a saved profile to the form (O3 spec §3): fills
    /// avatar name, grid, and start location, and refreshes saved-password
    /// controls without prompting biometrics or submitting login so the
    /// user can edit start location, remove the profile, or explicitly
    /// tap `login_biometric_unlock_button` when ready.
    private func applyProfile(_ profile: LoginProfile?) {
        selectedProfile = profile
        biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
            current: biometricUnlockFeedback,
            event: .accountOrGridChanged
        )
        guard let profile else { return }
        mfaCode = ""
        let migrated = CustomGridStore.migrateLegacyCustomProfile(profile)
        customGrids = CustomGridStore.load()
        name = migrated.name
        selectGrid(SessionBridge.grid(forProfile: migrated))
        if migrated.start == "last" || migrated.start == "home" {
            customStartMode = false
            selectedDest = nil
            selectedDestLabel = nil
            start = migrated.start
        } else if let dest = SlurlParser.parse(migrated.start) {
            customStartMode = true
            customStartInput = dest.toCoordinatePath()
            selectedDest = dest
            selectedDestLabel = nil
            start = dest.toStartLocationUri()
        } else {
            customStartMode = false
            selectedDest = nil
            selectedDestLabel = nil
            start = "last"
        }
        refreshSavedPasswordState()
    }

    /// SAVE PROFILE (O3 spec §3/§6): store the form's current
    /// name + grid (including custom OpenSim URL and label) +
    /// start (the `start` state already holds the resolved value
    /// in every path — last/home or the parsed custom
    /// destination). Upsert by name + grid, then select the
    /// saved profile.
    private func saveProfileFromForm() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let isCustomGrid = gridOrigin == .custom
            || CustomGridRecord.isCustomGridKey(grid.key)
            || grid.key == CustomGridResolver.customGridKey
        let profile = LoginProfile.sanitized(
            name: trimmed,
            gridKey: grid.key,
            customUrl: isCustomGrid ? grid.loginUrl : "",
            customGridLabel: isCustomGrid ? grid.label : "",
            start: start
        )
        profiles = upsertLoginProfile(profiles, profile)
        LoginProfileStore.save(profiles)
        selectedProfile = profile
    }

    /// Presents a destructive confirmation alert before deleting
    /// the currently selected profile.
    private func requestRemoveSelectedProfile() {
        guard let selected = selectedProfile else { return }
        let gridLabel = SessionBridge.displayLabel(forProfile: selected)
        pendingDestructiveAction = PendingDestructiveAction.fromPolicy(
            .removeSavedAccount,
            name: selected.name,
            secondary: gridLabel
        ) {
            removeSelectedProfile(selected)
        }
    }

    /// REMOVE (O3 spec §3): delete the confirmed profile, its MFA
    /// hash, and any saved Keychain password, then clear the
    /// selection back to the neutral entry.
    private func removeSelectedProfile(_ profile: LoginProfile) {
        profiles = removeLoginProfile(profiles, name: profile.name, gridKey: profile.gridKey)
        LoginProfileStore.save(profiles)
        MfaHardeningPolicy.deleteMfaHash(gridKey: profile.gridKey, name: profile.name)
        LoginDestinationStore.clear(gridKey: profile.gridKey, name: profile.name)
        _ = OfflineOutboxStore.shared.clearAccount(gridKey: profile.gridKey, accountName: profile.name)
        _ = lifecycleStore.clearSavedPassword(gridKey: profile.gridKey, avatarName: profile.name)
        if selectedProfile?.normalizedIdentity() == profile.normalizedIdentity() {
            selectedProfile = nil
        }
        biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
            current: biometricUnlockFeedback,
            event: .clearedSavedPassword
        )
        refreshSavedPasswordState()
        reloadLoginDestinations()
        refreshOfflineOutboxPendingCount()
    }

    private func attemptLogin(allowInsecureHTTP: Bool? = nil) {
        guard canSubmitLogin else { return }
        biometricUnlockFeedback = BiometricUnlockFeedbackPolicy.reduce(
            current: biometricUnlockFeedback,
            event: .loginOrReconnectSubmitted
        )
        let storedAllowHTTP = CustomGridStore.record(forKey: grid.key)?.allowInsecureHTTP ?? false
        let resolvedAllowHTTP = allowInsecureHTTP ?? storedAllowHTTP
        if case .rejectInsecureHTTP(let host, _) = LoginTransportSecurity.validateLoginURL(
            grid.loginUrl,
            gridKey: grid.key,
            allowInsecureHTTP: resolvedAllowHTTP
        ) {
            pendingInsecureHTTPConfirmation = InsecureHTTPConfirmation(host: host)
            return
        }
        focusedField = nil
        let submittedMfaCode = MfaHardeningPolicy.sanitizeMfaToken(mfaCode)
        lifecycleStore.login(
            grid: grid,
            name: name,
            password: password,
            start: start,
            mfaToken: submittedMfaCode,
            rememberName: remember,
            savePassword: savePassword,
            allowInsecureHTTP: resolvedAllowHTTP
        )
    }
}

/// Read-only post-disconnect retained-chat sheet (G-698-1;
/// Android `PostDisconnectChatSheet`): the live lines from
/// before the drop, chronological across local / IM /
/// group, with no composer -- reconnecting is the way back
/// into the conversation.
private struct RetainedChatSheetView: View {
    let lines: [NetworkHandoverRecoveryPolicy.RetainedChatLine]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(ChatIntelligenceController.self) private var chatIntelligence

    // Decomposed (s1591): macOS CI still reported a
    // diagnostic-less type-checker failure at this `body`
    // (554625d2) after the chatScroll split, so the toolbar and
    // title get typed builders and each row is its own View type.
    private var sheetTitle: String {
        L10n.Session.disconnectViewChat.localized(in: locale)
    }

    private var retainedDigestMessages: [ChatDigestMessage] {
        lines.map { line in
            ChatDigestMessage(
                id: line.entryId,
                senderName: line.fromName,
                text: line.text,
                timestampMs: line.timestampMs,
                isOutgoing: line.outgoing,
                isSystem: false
            )
        }
    }

    @ToolbarContentBuilder
    private var closeToolbar: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button(L10n.Common.cancel.key) { dismiss() }
                .accessibilityIdentifier(
                    "login_disconnect_chat_close"
                )
        }
    }

    var body: some View {
        chatScroll
            .toolbar { closeToolbar }
            .linkpointSheetChrome(
                verbatimTitle: sheetTitle,
                showsDismissButton: false
            )
            .onAppear {
                _ = chatIntelligence.summarizeRetainedThread(
                    threadTitle: sheetTitle,
                    messages: retainedDigestMessages
                )
            }
            .onChange(of: lines.count) { _, _ in
                _ = chatIntelligence.summarizeRetainedThread(
                    threadTitle: sheetTitle,
                    messages: retainedDigestMessages
                )
            }
    }

    private var chatScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if let digestState = chatIntelligence.digestStates[ChatIntelligenceController.retainedThreadKey] {
                    ChatCatchUpDigestCard(
                        state: digestState,
                        isRetainedThread: true,
                        onToggleExpanded: {
                            chatIntelligence.toggleDigestExpanded(
                                threadKey: ChatIntelligenceController.retainedThreadKey
                            )
                        },
                        accessibilityPrefix: "retained_chat_digest_card"
                    )
                }
                ForEach(lines) { line in
                    RetainedChatLineView(line: line)
                }
            }
            .padding()
        }
    }
}

private struct RetainedChatLineView: View {
    let line: NetworkHandoverRecoveryPolicy.RetainedChatLine

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(channelLabel + " · " + line.fromName)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            Text(line.text)
                .linkpointFont(.body)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var channelLabel: String {
        switch line.channel {
        case .local: return "Local"
        case .im: return "IM"
        case .group: return "Group"
        }
    }
}
