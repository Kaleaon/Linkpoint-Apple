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
// - Keyboard: name field is .autocapitalization(.none) +
//   .disableAutocorrection(true); password uses .password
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
    @EnvironmentObject private var launchModals: LaunchModalCoordinator
    /// External-browser opener for FORGOT PASSWORD? (U-64 core:
    /// the official viewer opens it via LLWeb::loadURLExternal —
    /// never in a floater, never in the WKWebView sheet).
    @Environment(\.openURL) private var openURL
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    @State private var grid: linkpoint_base.Grid
    @State private var name: String
    @State private var password = ""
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
    @State private var remember: Bool
    @State private var gridMenuOpen = false
    @State private var addingCustomGrid = false
    @State private var customGridName = ""
    @State private var customGridUri = ""
    @State private var logoAnimationEnabled = true
    @State private var startMenuOpen = false
    @State private var joinSheetOpen = false
    @State private var languageSheetOpen = false
    @State private var appearanceSheetOpen = false
    /// The "Bug reports" sheet, opened from the login screen's
    /// "Send bug report" button (mirror cycle 84, PR #20).
    @State private var bugReportsSheetOpen = false
    /// The post-crash dialog, driven by LOCAL state (D84.9):
    /// set on appear when the prompt logic holds, cleared by
    /// the dialog's own onClose — never bound directly to the
    /// prompt, so a cleared prompt cannot tear a nested share
    /// sheet down mid-share.
    @State private var crashDialogReport: BugReport?
    /// Tracks the presented crash report ID so sheet `onDismiss`
    /// can acknowledge it even after SwiftUI clears `crashDialogReport`
    /// during an interactive swipe dismissal.
    @State private var presentedCrashReportId: String?
    @State private var savedProfilesExpanded = false
    @State private var tosStatusAnnouncement: String?

    @FocusState private var focusedField: Field?

    private enum Field {
        case name, password, mfa
    }

    init() {
        // Seeded from the same persisted preferences the bridge
        // owns (SessionBridge.Prefs keys); the bridge stays the
        // source of truth for the stored values.
        let defaults = UserDefaults.standard
        // Mirror cycle 180 (Android PR #23): a stored `mock`
        // grid key resolves to the `local` on-device region.
        let gridKey = SessionBridge.migratedGridKey(defaults.string(forKey: SessionBridge.Prefs.gridKey) ?? "agni")
        _grid = State(initialValue: SessionBridge.grid(forKey: gridKey))
        _name = State(initialValue: defaults.string(forKey: SessionBridge.Prefs.rememberedName) ?? "")
        _remember = State(initialValue: defaults.bool(forKey: SessionBridge.Prefs.rememberName))
        _profiles = State(initialValue: LoginProfileStore.load())
        _tosAccepted = State(initialValue: TosAcceptance.isAccepted(gridKey: gridKey))
        let storedStart = defaults.string(forKey: SessionBridge.Prefs.startLocation) ?? "last"
        _start = State(initialValue: storedStart)
        // Custom start seeding (mirror cycle 74, Android
        // LoginScreen.kt:65-80): a stored `uri:` start reopens in
        // custom mode with the destination's coordinate path in
        // the field; an unparseable stored `uri:` keeps its raw
        // remainder so nothing the user typed is silently lost.
        if storedStart.lowercased().hasPrefix("uri:") {
            _customStartMode = State(initialValue: true)
            if let dest = SlurlParser.parse(storedStart) {
                _customStartInput = State(initialValue: dest.toCoordinatePath())
                _selectedDest = State(initialValue: dest)
            } else {
                _customStartInput = State(initialValue: String(storedStart.dropFirst(4)).replacingOccurrences(of: "&", with: "/"))
            }
        }
    }

    private var working: Bool {
        if case .working = lifecycleStore.state { return true }
        return false
    }

    private var loginValidationInput: LoginFormValidator.Input {
        LoginFormValidator.Input(
            isWorking: working,
            avatarName: name,
            password: password,
            tosAccepted: tosAccepted,
            customStartMode: customStartMode,
            customStartInput: customStartInput,
            selectedDestination: selectedDest
        )
    }

    private var canSubmitLogin: Bool {
        LoginFormValidator.canSubmit(loginValidationInput)
    }

    private var isAnySecondarySheetOpen: Bool {
        joinSheetOpen || languageSheetOpen || appearanceSheetOpen || bugReportsSheetOpen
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

    private var failureMessage: String? {
        if case .failed(let message) = lifecycleStore.state { return message }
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
        LoginGatingPolicy.disabledReason(
            working: working,
            name: name,
            password: password,
            tosAccepted: tosAccepted
        )
    }

    private var startLabel: String {
        switch start {
        case "home": return String(localized: "shell.login.start_home", locale: locale)
        case let value where value.hasPrefix("uri:"):
            if customStartMode, let dest = selectedDest { return dest.toDisplayLabel() }
            if customStartMode { return String(localized: "shell.login.start_custom", locale: locale) }
            if let dest = selectedDest { return dest.toDisplayLabel() }
            let region = String(value.dropFirst(4).split(separator: "&").first ?? "")
            return String(
                format: String(localized: "shell.login.start_region", locale: locale),
                locale: locale,
                region
            )
        default: return String(localized: "shell.login.start_last_location", locale: locale)
        }
    }

    private var viewerVersionLine: String {
        String(
            localized: "shell.login.viewer_version",
            defaultValue: "Linkpoint Viewer {version}",
            bundle: .main,
            locale: locale
        ).substitutingPlaceholders(["version": installedAppVersion()])
    }

    private func profileChipLabel(_ profile: LoginProfile) -> String {
        "\(profile.name) · \(SessionBridge.grid(forKey: profile.gridKey).label)"
    }

    private func saveCustomGridFromForm() {
        let trimmedName = customGridName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUri = customGridUri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedUri.isEmpty else { return }
        grid = linkpoint_base.Grid(key: "custom", label: trimmedName, loginUrl: trimmedUri)
        customGridName = ""
        customGridUri = ""
        addingCustomGrid = false
    }

    /// Applies an external SLurl destination received while
    /// disconnected (mirror cycle 74, Android
    /// LoginScreen.kt:92-100 `LaunchedEffect(pendingLoginDest)`):
    /// the matched grid key switches the grid picker, the
    /// destination becomes the custom start, and the pending
    /// destination is consumed so it applies exactly once.
    private func applyPendingLoginDestination(_ dest: SlurlDestination) {
        if let key = SlurlParser.matchKnownGridKey(dest.gridHost) {
            grid = SessionBridge.grid(forKey: key)
        }
        selectedDest = dest
        customStartMode = true
        customStartInput = dest.toCoordinatePath()
        start = dest.toStartLocationUri()
        lifecycleStore.consumePendingLoginDestination()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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

                    LoginPackFormContainerView(navChrome: theme.layout.navChrome) {
                        // Grid picker — Menu is the iOS-native picker for a
                        // short list; no custom dropdown is invented.
                        VStack(alignment: .leading, spacing: 4) {
                            Text(LocalizedStringKey("shell.login.grid"))
                                .linkpointFont(12)
                                .foregroundStyle(.secondary)
                                .linkpointHeading(.h2)
                            Menu {
                                ForEach(SessionBridge.grids, id: \.key) { candidate in
                                    Button(candidate.label) { grid = candidate }
                                }
                                Divider()
                                Button(LocalizedStringKey("login.add_custom_grid")) {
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
                                .frame(minHeight: 44)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                            }
                            .disabled(working)

                            if addingCustomGrid {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(LocalizedStringKey("login.grid_name"))
                                        .linkpointFont(12)
                                        .foregroundStyle(.secondary)
                                    TextField(
                                        LocalizedStringKey("login.grid_name_placeholder"),
                                        text: $customGridName
                                    )
                                    .textInputAutocapitalization(.words)
                                    .disableAutocorrection(true)
                                    .disabled(working)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                                    Text(LocalizedStringKey("login.login_uri"))
                                        .linkpointFont(12)
                                        .foregroundStyle(.secondary)
                                    TextField(
                                        LocalizedStringKey("login.login_uri_placeholder"),
                                        text: $customGridUri
                                    )
                                    .textInputAutocapitalization(.never)
                                    .disableAutocorrection(true)
                                    .keyboardType(.URL)
                                    .disabled(working)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                                    HStack(spacing: 8) {
                                        Button(LocalizedStringKey("login.save_custom_grid")) {
                                            saveCustomGridFromForm()
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.large)
                                        .disabled(
                                            working
                                                || customGridName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                                || customGridUri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        )
                                        Button(LocalizedStringKey("login.cancel_adding_grid"), role: .cancel) {
                                            addingCustomGrid = false
                                            customGridName = ""
                                            customGridUri = ""
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.large)
                                        .disabled(working)
                                    }
                                }
                                .padding(.top, 4)
                            }
                        }

                        // Saved profiles stay hidden on first run when no
                        // profiles exist. When at least one profile is saved,
                        // present selection in a compact disclosure group
                        // below the grid selector so credentials remain
                        // prominent and uncluttered.
                        if !profiles.isEmpty {
                            DisclosureGroup(isExpanded: $savedProfilesExpanded) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(LocalizedStringKey("shell.login.saved_accounts"))
                                        .linkpointFont(12)
                                        .foregroundStyle(.secondary)
                                        .linkpointHeading(.h2)
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(profiles, id: \.label) { profile in
                                                let selected = profile.gridKey.lowercased() == grid.key.lowercased()
                                                    && profile.name.lowercased() == name.trimmingCharacters(in: .whitespaces).lowercased()
                                                Button {
                                                    applyProfile(profile)
                                                } label: {
                                                    HStack(spacing: 4) {
                                                        Image(systemName: "person.crop.circle.badge.checkmark")
                                                        Text(profileChipLabel(profile))
                                                    }
                                                    .padding(.horizontal, 12)
                                                    .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                                    .background(
                                                        selected ? theme.scheme.primary.color : .quaternary,
                                                        in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                                                    )
                                                    .foregroundStyle(
                                                        selected ? theme.scheme.onPrimary.color : theme.scheme.onSurface.color
                                                    )
                                                }
                                                .disabled(working)
                                                .accessibilityIdentifier("login_saved_account_\(profile.gridKey)_\(profile.name)")
                                            }
                                        }
                                    }
                                    HStack(spacing: 8) {
                                        Menu {
                                            Button(LocalizedStringKey("shell.login.custom_profile")) { applyProfile(nil) }
                                            ForEach(profiles, id: \.label) { profile in
                                                Button(profile.label) { applyProfile(profile) }
                                            }
                                        } label: {
                                            HStack {
                                                Text(selectedProfile?.label ?? String(localized: "shell.login.custom_profile", locale: locale))
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                                Spacer()
                                                Image(systemName: "chevron.up.chevron.down")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.horizontal, 12)
                                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                            .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                                        }
                                        .layoutPriority(1)
                                        .disabled(working)
                                        .accessibilityLabel(Text(LocalizedStringKey("login.select_saved_profile")))
                                        .accessibilityIdentifier("login_profile_picker")
                                        Button { saveProfileFromForm() } label: {
                                            Text(LocalizedStringKey("login.save_profile"))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.75)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.large)
                                        .disabled(working || name.trimmingCharacters(in: .whitespaces).isEmpty)
                                        .accessibilityIdentifier("login_save_profile")
                                        Button { removeSelectedProfile() } label: {
                                            Text(LocalizedStringKey("login.remove_profile"))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.75)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.large)
                                        .disabled(working || selectedProfile == nil)
                                        .accessibilityIdentifier("login_remove_profile")
                                    }
                                }
                                .padding(.top, 6)
                            } label: {
                                Text(verbatim: "\(String(localized: "login.saved_profile", locale: locale)) (\(profiles.count))")
                            }
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityIdentifier("login_saved_profiles_disclosure")
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(LocalizedStringKey("login.avatar_name"))
                                .linkpointFont(12)
                                .foregroundStyle(.secondary)
                            TextField(
                                text: $name,
                                prompt: Text(LocalizedStringKey("login.avatar_name_example"))
                            ) {
                                Text(LocalizedStringKey("login.avatar_name"))
                            }
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                            .textContentType(.username)
                            .focused($focusedField, equals: .name)
                            .disabled(working)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                            .submitLabel(.next)
                            .onSubmit { focusedField = .password }
                        }

                        if hasAvatarName {
                            HStack {
                                Spacer()
                                Button { saveProfileFromForm() } label: {
                                    Text(LocalizedStringKey("common.save"))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                                .disabled(working)
                                .accessibilityIdentifier("login_save_profile")
                            }
                        }

                        SecureField(LocalizedStringKey("login.password"), text: $password)
                            .textContentType(.password)
                            .focused($focusedField, equals: .password)
                            .disabled(working)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                            .submitLabel(.go)
                            .onSubmit {
                                if canSubmitLogin {
                                    attemptLogin()
                                }
                            }

                        if let mfaMessage {
                            Text(mfaMessage)
                                .linkpointFont(15)
                                .foregroundStyle(.orange)
                                // Mirror cycle 90 (PR #12): the NeedsMfa
                                // message is a polite live region on the
                                // trunk (linkpointPoliteStatus) — the iOS
                                // translation posts it to VoiceOver when
                                // it appears or changes.
                                .linkpointPoliteStatus(mfaMessage)
                            TextField(LocalizedStringKey("shell.login.authenticator_code"), text: $mfaCode)
                                .keyboardType(.numberPad)
                                .textContentType(.oneTimeCode)
                                .focused($focusedField, equals: .mfa)
                                .numericKeyboardDismissToolbar { focusedField = nil }
                                .disabled(working)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                        }

                        // LINKS row (U-64, mirror cycle 26): CREATE ACCOUNT
                        // + FORGOT PASSWORD?, visible ONLY on Linden system
                        // grids — the core JoinFlow gate
                        // (AccountCreationGate, remote main 0f915818). On
                        // OpenSim / custom grids the row does not exist:
                        // hidden, never greyed — a greyed button there would
                        // imply the viewer could create the account and
                        // refuses to. Changing the grid recomputes the gate
                        // at once. FORGOT PASSWORD? opens EXTERNALLY via
                        // openURL (`AccountCreationURLs.forgotPassword`,
                        // upgraded to HTTPS); it never opens in a floater
                        // or the WKWebView sheet. Both buttons are disabled while a login
                        // is in flight.
                        if createAccountAvailable || forgotPasswordAvailable {
                            HStack(spacing: 24) {
                                if createAccountAvailable {
                                    Button(LocalizedStringKey("shell.login.create_account")) {
                                        joinSheetOpen = true
                                    }
                                    .linkpointFont(15)
                                    .fontWeight(.semibold)
                                    .disabled(working)
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("create-account")
                                }
                                if forgotPasswordAvailable {
                                    Button(LocalizedStringKey("shell.login.forgot_password")) {
                                        openURL(AccountCreationURLs.forgotPassword)
                                    }
                                    .linkpointFont(15)
                                    .fontWeight(.semibold)
                                    .disabled(working)
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("forgot-password")
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(LocalizedStringKey("shell.login.start_at"))
                                .linkpointFont(12)
                                .foregroundStyle(.secondary)
                                .linkpointHeading(.h2)
                            Menu {
                                Button(LocalizedStringKey("shell.login.start_last_location")) {
                                    customStartMode = false
                                    selectedDest = nil
                                    start = "last"
                                }
                                Button(LocalizedStringKey("shell.login.start_home")) {
                                    customStartMode = false
                                    selectedDest = nil
                                    start = "home"
                                }
                                // Custom region or SLurl (mirror cycle 74,
                                // Android LoginScreen.kt:299-315): opens
                                // custom mode; a parseable field becomes
                                // the start at once, and a matched grid
                                // key switches the grid picker.
                                Button(LocalizedStringKey("shell.login.start_custom_ellipsis")) {
                                    customStartMode = true
                                    let parsed = SlurlParser.parse(customStartInput)
                                    selectedDest = parsed
                                    if let parsed {
                                        start = parsed.toStartLocationUri()
                                        if let key = SlurlParser.matchKnownGridKey(parsed.gridHost) {
                                            grid = SessionBridge.grid(forKey: key)
                                        }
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
                                TextField(LocalizedStringKey("shell.login.custom_start_placeholder"), text: $customStartInput)
                                    .textInputAutocapitalization(.never)
                                    .disableAutocorrection(true)
                                    .disabled(working)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(.quaternary, in: RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                                    .accessibilityIdentifier("login_custom_start_input")
                                    .onChange(of: customStartInput) { _, raw in
                                        let parsed = SlurlParser.parse(raw)
                                        selectedDest = parsed
                                        if let parsed {
                                            start = parsed.toStartLocationUri()
                                            if let key = SlurlParser.matchKnownGridKey(parsed.gridHost) {
                                                grid = SessionBridge.grid(forKey: key)
                                            }
                                        }
                                    }
                                if customStartInput.isEmpty {
                                    Text(LocalizedStringKey("shell.login.custom_start_hint"))
                                        .linkpointFont(13)
                                        .foregroundStyle(.secondary)
                                } else if let dest = selectedDest {
                                    Text(String(
                                        format: String(localized: "shell.login.custom_start_destination", locale: locale),
                                        locale: locale,
                                        dest.toDisplayLabel()
                                    ))
                                    .linkpointFont(13)
                                    .foregroundStyle(.secondary)
                                } else {
                                    Text(LocalizedStringKey("shell.login.custom_start_error"))
                                        .linkpointFont(13)
                                        .foregroundStyle(.red)
                                        // Mirror cycle 90 (PR #12): a
                                        // validation error is a polite live
                                        // region on the trunk — posted here
                                        // when the error line appears.
                                        .linkpointPoliteStatus(String(localized: "shell.login.custom_start_error", locale: locale))
                                }
                            }
                        }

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
                        Toggle(LocalizedStringKey("shell.login.remember_name"), isOn: $remember)
                            .disabled(working)
                            .frame(minHeight: AccessibleControlsDefaults.minControlRowHeight)
                            .accessibilityLabel(String(localized: "shell.login.remember_name", locale: locale))
                            .accessibilityValue(
                                remember
                                    ? String(localized: "shell.login.toggle_on", locale: locale)
                                    : String(localized: "shell.login.toggle_off", locale: locale)
                            )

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
                        VStack(alignment: .leading, spacing: 8) {
                            if let termsUrl = GridTerms.termsUrl(forGridKey: grid.key) {
                                Button(String(
                                    format: String(localized: "shell.login.tos_read", locale: locale),
                                    locale: locale,
                                    grid.label
                                )) {
                                    openURL(termsUrl)
                                }
                                .linkpointFont(15)
                                .disabled(working)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("login_tos_link")
                            } else {
                                Text(String(
                                    format: String(localized: "shell.login.tos_website_notice", locale: locale),
                                    locale: locale,
                                    grid.label
                                ))
                                .linkpointFont(13)
                                .foregroundStyle(.secondary)
                            }
                            Toggle(LocalizedStringKey("shell.login.tos_agree"), isOn: Binding(
                                get: { tosAccepted },
                                set: { accepted in
                                    tosAccepted = accepted
                                    TosAcceptance.setAccepted(accepted, gridKey: grid.key)
                                    tosStatusAnnouncement = LoginGatingPolicy.tosAnnouncement(
                                        accepted: accepted,
                                        gridLabel: grid.label
                                    )
                                }
                            ))
                            .disabled(working)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("login_tos_checkbox")
                        }
                        .linkpointPoliteStatus(tosStatusAnnouncement)

                        if let disconnectNotice = lifecycleStore.sessionDisconnectNotice {
                            ActionErrorBanner(
                                message: disconnectNotice,
                                onDismiss: { lifecycleStore.dismissSessionDisconnectNotice() },
                                messageAccessibilityIdentifier: "login_disconnect_notice"
                            )
                        }

                        if let failureMessage {
                            Text(failureMessage)
                                .linkpointFont(15)
                                .foregroundStyle(.red)
                                .accessibilityIdentifier("login-error")
                                // Mirror cycle 90 (PR #12): LoginUi.Failed
                                // is an assertive live region on the trunk
                                // (linkpointAssertiveAlert) — the iOS
                                // translation posts it to VoiceOver when
                                // it appears or changes.
                                .linkpointAssertiveAlert(failureMessage)
                        }

                        Button {
                            attemptLogin()
                        } label: {
                            if working {
                                ProgressView()
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    // Mirror cycle 90 (PR #12): the working
                                    // state is an indeterminate progress
                                    // with a polite live region on the trunk
                                    // (LinkpointLoadingState) — the iOS
                                    // translation speaks "Logging in" when
                                    // the spinner appears.
                                    .linkpointLoadingStatus(String(localized: "shell.login.logging_in", locale: locale))
                            } else {
                                Text(LocalizedStringKey("shell.login.log_in"))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!canSubmitLogin)

                        if let loginDisabledReason {
                            Text(loginDisabledReason)
                                .linkpointFont(13)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("login_disabled_reason")
                        }

                        Text(LocalizedStringKey("shell.login.password_notice"))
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
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            languageSheetOpen = true
                        } label: {
                            Label {
                                Text(LocalizedStringKey("shell.language.title"))
                            } icon: {
                                Image(systemName: "globe")
                            }
                        }
                        .accessibilityHint(Text(LocalizedStringKey("login.open_settings")))
                        .accessibilityIdentifier("language-settings")

                        Button {
                            appearanceSheetOpen = true
                        } label: {
                            Label {
                                Text(LocalizedStringKey("shell.login.appearance"))
                            } icon: {
                                Image(systemName: "paintbrush")
                            }
                        }
                        .accessibilityHint(Text(LocalizedStringKey("login.open_settings")))
                        .accessibilityIdentifier("appearance-settings")

                        Button {
                            bugReportsSheetOpen = true
                        } label: {
                            Label(
                                lifecycleStore.diagnosticsCrashCount > 0
                                    ? String(
                                        format: String(localized: "shell.login.send_bug_report_count", locale: locale),
                                        locale: locale,
                                        Int64(lifecycleStore.diagnosticsCrashCount)
                                    )
                                    : String(localized: "shell.login.send_bug_report", locale: locale),
                                systemImage: "ladybug"
                            )
                        }
                        .accessibilityIdentifier("login_send_bug_report_button")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "ellipsis.circle")
                            if lifecycleStore.diagnosticsCrashCount > 0 {
                                Text(verbatim: "\(lifecycleStore.diagnosticsCrashCount)")
                                    .linkpointFont(.caption2)
                                    .fontWeight(.bold)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(.red, in: Capsule())
                                    .foregroundStyle(.white)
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
            // External SLurl while disconnected (mirror cycle 74):
            // a pending login destination from the bridge applies
            // here and is consumed — the grid + start switch to it.
            .onChange(of: lifecycleStore.pendingLoginDestination) { _, dest in
                if let dest { applyPendingLoginDestination(dest) }
            }
            // TPV compliance (mirror cycle 110): switching grids
            // reloads THAT grid's stored ToS acceptance — accepting
            // on one grid never accepts on another. Keyed on
            // grid.key (String, Equatable) rather than the Grid
            // itself: a Kotlin data class carries no Swift
            // Equatable conformance to hang onChange on.
            .onChange(of: grid.key) { _, newGridKey in
                tosAccepted = TosAcceptance.isAccepted(gridKey: newGridKey)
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
            LanguageSettingsView()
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
        // Post-crash popup (mirror cycle 84, Android PR #20):
        // the dialog appears on login-screen appearance when an
        // unacknowledged crash awaits review — never while a
        // login is in flight, never over another open sheet,
        // and serialized with root update alerts via launchModals.
        .sheet(item: $crashDialogReport, onDismiss: handleCrashSheetDismissed) { report in
            CrashDetectedDialog(report: report) { crashDialogReport = nil }
                .linkpointScreenSurface()
        }
        .onAppear {
            lifecycleStore.refreshDiagnosticsState()
            refreshCrashDialog()
        }
        .onChange(of: lifecycleStore.diagnosticsPendingCrashPrompt) { _, _ in
            refreshCrashDialog()
        }
        .onChange(of: launchModals.activeModal) { _, _ in
            presentActiveCrashModalIfReady()
        }
        .onChange(of: isAnySecondarySheetOpen) { _, open in
            if !open {
                refreshCrashDialog()
                presentActiveCrashModalIfReady()
            }
        }
    }

    /// Enqueue the post-crash dialog with `launchModals` when the
    /// pure prompt logic holds (Android `LoginCrashPromptLogic`, PR #20).
    /// Actual presentation is driven by local `crashDialogReport` state
    /// only when the coordinator makes this crash modal active, so root
    /// update alerts and the crash sheet never collide and clearing the
    /// prompt never tears down a nested share sheet mid-share.
    private func refreshCrashDialog() {
        guard crashDialogReport == nil else { return }
        guard let prompt = lifecycleStore.diagnosticsPendingCrashPrompt else { return }
        guard LoginCrashPromptLogic.shouldShowPostCrashPopup(
            pendingCrash: prompt,
            isLoginWorking: working,
            isOverlayOpen: isAnySecondarySheetOpen,
            isUnacknowledged: AutoBugReporter.shared.isUnacknowledgedCrash(prompt)
        ) else { return }
        launchModals.enqueue(.crashReport(prompt))
        presentActiveCrashModalIfReady()
    }

    private func presentActiveCrashModalIfReady() {
        guard crashDialogReport == nil else { return }
        guard let activeReport = launchModals.activeCrashReport else { return }
        guard LoginCrashPromptLogic.shouldShowPostCrashPopup(
            pendingCrash: activeReport,
            isLoginWorking: working,
            isOverlayOpen: isAnySecondarySheetOpen,
            isUnacknowledged: AutoBugReporter.shared.isUnacknowledgedCrash(activeReport)
        ) else { return }
        presentedCrashReportId = activeReport.id
        crashDialogReport = activeReport
    }

    /// Acknowledge the crash report on any dismissal (including
    /// interactive swipe-down) and advance the launch modal queue.
    private func handleCrashSheetDismissed() {
        let dismissedId = presentedCrashReportId
        presentedCrashReportId = nil
        if let dismissedId {
            lifecycleStore.dismissCrashPrompt(reportId: dismissedId)
            launchModals.cancelAll { modal in
                if case .crashReport(let report) = modal {
                    return report.id == dismissedId
                }
                return false
            }
        } else {
            launchModals.cancelAll { modal in
                if case .crashReport = modal { return true }
                return false
            }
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

    /// Apply a saved profile to the form (O3 spec §3): fills
    /// avatar name, grid and start — never the password (none
    /// is stored). The neutral entry (nil) leaves the form
    /// alone. A profile naming `custom` — or any key the iOS
    /// picker does not carry — applies as Agni
    /// (`SessionBridge.grid(forKey:)` fail-open); the stored
    /// customUrl is preserved in the profile but has no iOS
    /// field to fill. Changing the grid reloads that grid's
    /// ToS acceptance via the existing onChange.
    private func applyProfile(_ profile: LoginProfile?) {
        selectedProfile = profile
        guard let profile else { return }
        name = profile.name
        grid = SessionBridge.grid(forKey: profile.gridKey)
        if profile.start == "last" || profile.start == "home" {
            customStartMode = false
            selectedDest = nil
            start = profile.start
        } else if let dest = SlurlParser.parse(profile.start) {
            customStartMode = true
            customStartInput = dest.toCoordinatePath()
            selectedDest = dest
            start = dest.toStartLocationUri()
        } else {
            customStartMode = false
            selectedDest = nil
            start = "last"
        }
    }

    /// SAVE PROFILE (O3 spec §3/§6): store the form's current
    /// name + grid + start (the `start` state already holds
    /// the resolved value in every path — last/home or the
    /// parsed custom destination). Upsert by name + grid, then
    /// select the saved profile.
    private func saveProfileFromForm() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let profile = LoginProfile.sanitized(
            name: trimmed, gridKey: grid.key, customUrl: "", start: start
        )
        profiles = upsertLoginProfile(profiles, profile)
        LoginProfileStore.save(profiles)
        selectedProfile = profile
    }

    /// REMOVE (O3 spec §3): delete the selected profile and
    /// clear the selection back to the neutral entry.
    private func removeSelectedProfile() {
        guard let selected = selectedProfile else { return }
        profiles = removeLoginProfile(profiles, name: selected.name, gridKey: selected.gridKey)
        LoginProfileStore.save(profiles)
        selectedProfile = nil
    }

    private func attemptLogin() {
        guard canSubmitLogin else { return }
        focusedField = nil
        let submittedMfaCode = mfaMessage != nil ? mfaCode : ""
        if mfaMessage == nil {
            mfaCode = ""
        }
        lifecycleStore.login(
            grid: grid,
            name: name,
            password: password,
            start: start,
            mfaToken: submittedMfaCode,
            rememberName: remember
        )
    }
}
