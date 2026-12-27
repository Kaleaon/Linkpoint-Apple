// Linkpoint for iOS — App Store update check: the controller.
//
// Mirrors Linkpoint-Android remote main 93fcd098 (mirror cycle 76,
// self-update) in iOS parameters. Android's `UpdateController`
// owns the GitHub-release flow: throttled automatic checks at
// launch, manual checks from Settings, APK download with progress,
// and the hand-off to the system installer (via the per-app
// install-permission detour when Android requires it). The iOS
// controller owns the same shape minus the parts iOS cannot have:
// there is no download and no install step, so there are NO
// Downloading / NeedsInstallPermission states — the hand-off is a
// single `openAppStore()` that opens the listing's own App Store
// page (F76.5). All network failures are silent for automatic
// checks and plain-language `failed` states for user-visible ones.
//
// State machine (the Android `UpdateUiState` shape, iOS edition):
// idle -> checking -> upToDate | available | failed. `available`
// is the only state that pops the gate alert; `failed` pops only
// after a manual check (an automatic failure stays silent, the
// state returns to idle, exactly as Android's auto check leaves
// the state untouched on failure).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import Foundation
import Observation

/// UI states for the App Store update flow, observed by both the
/// gate alert and the Settings sheet. Downloading and
/// NeedsInstallPermission have no iOS counterpart and are absent
/// by design — see the file header (F76.5).
enum AppUpdateState: Equatable {
    case idle
    case checking

    /// A manual check finished and the installed build is the latest one.
    case upToDate(version: String)

    case available(release: AppStoreRelease, currentVersion: String)

    case failed(message: String, release: AppStoreRelease? = nil)
}

/// Owns the App Store update flow: throttled automatic checks at
/// launch, manual checks from Settings, and the hand-off to the
/// App Store app. Persistence is UserDefaults (the update state
/// is device-local, not per-account — the same keys Android's
/// `Prefs` holds, renamed to the iOS version string).
@MainActor
@Observable
final class AppUpdateController {
    /// Automatic checks hit the network at most once per 6 hours
    /// (the Android `AUTO_CHECK_INTERVAL_MS` rule, unchanged).
    static let autoCheckIntervalSeconds: TimeInterval = 6 * 60 * 60

    /// UserDefaults keys. The skipped value is the App Store
    /// VERSION string, not a tag — a newer version supersedes it.
    static let lastCheckDefaultsKey = "linkpoint.update.lastCheckMs"
    static let skippedVersionDefaultsKey = "linkpoint.update.skippedVersion"

    private(set) var state: AppUpdateState = .idle

    @ObservationIgnored private let checker: AppUpdateChecker
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var autoCheckDone = false

    /// The in-flight check, retained so it can be cancelled
    /// (session 2034, Android 8041a326: the controller retains
    /// the download Job; iOS retains the lookup Task). Before
    /// this the Task was discarded and a hanging check could
    /// neither be cancelled nor dismissed -- `dismiss()` was a
    /// no-op while `.checking`.
    @ObservationIgnored private var checkTask: Task<Void, Never>?

    /// Bumped on every check start and every cancel, so a
    /// result that lands after cancellation (or after a newer
    /// check started) can never resurrect or overwrite the
    /// current state -- Android's progress/failure callbacks
    /// guard on still-Downloading the same way.
    @ObservationIgnored private var checkGeneration = 0

    init(
        checker: AppUpdateChecker = AppUpdateChecker(),
        defaults: UserDefaults = .standard
    ) {
        self.checker = checker
        self.defaults = defaults
    }

    private var currentVersion: String { installedAppVersion() }

    private var lastCheckMs: Double {
        get { defaults.double(forKey: Self.lastCheckDefaultsKey) }
        set { defaults.set(newValue, forKey: Self.lastCheckDefaultsKey) }
    }

    private var skippedVersion: String? {
        get {
            let value = defaults.string(forKey: Self.skippedVersionDefaultsKey)
            return value.flatMap { $0.isEmpty ? nil : $0 }
        }
        set {
            if let value = newValue {
                defaults.set(value, forKey: Self.skippedVersionDefaultsKey)
            } else {
                defaults.removeObject(forKey: Self.skippedVersionDefaultsKey)
            }
        }
    }

    private var busy: Bool {
        state == .checking
    }

    /// Once-per-launch automatic check. Throttled to one network
    /// hit per 6 hours and fully silent: offline, unlisted, or
    /// skipped releases change nothing on screen — the state
    /// stays idle, exactly as Android's auto check leaves the
    /// state untouched on failure.
    func checkAuto(now: Date = Date()) {
        guard !autoCheckDone, !busy else { return }
        autoCheckDone = true
        let nowMs = now.timeIntervalSince1970 * 1000
        guard nowMs - lastCheckMs >= Self.autoCheckIntervalSeconds * 1000 else { return }
        lastCheckMs = nowMs
        checkGeneration += 1
        let generation = checkGeneration
        checkTask = Task { [weak self] in
            guard let self else { return }
            let result = await checker.fetchLatest()
            guard Self.shouldApplyCheckResult(
                generation: generation,
                currentGeneration: checkGeneration,
                isCancelled: Task.isCancelled
            ) else { return }
            checkTask = nil
            guard case .release(let release) = result else { return }
            if isUpdateAvailable(
                appStoreVersion: release.version,
                installedVersion: currentVersion,
                skippedVersion: skippedVersion
            ) {
                state = .available(release: release, currentVersion: currentVersion)
            }
        }
    }

    /// Manual check from Settings: ignores the throttle and the
    /// skip list (the user explicitly asked), and reports "up to
    /// date" as a state so the Settings sheet can say so.
    func checkManual() {
        guard !busy else { return }
        lastCheckMs = Date().timeIntervalSince1970 * 1000
        state = .checking
        checkGeneration += 1
        let generation = checkGeneration
        checkTask = Task { [weak self] in
            guard let self else { return }
            let result = await checker.fetchLatest()
            guard Self.shouldApplyCheckResult(
                generation: generation,
                currentGeneration: checkGeneration,
                isCancelled: Task.isCancelled
            ) else { return }
            checkTask = nil
            switch result {
            case .release(let release):
                if isUpdateAvailable(
                    appStoreVersion: release.version,
                    installedVersion: currentVersion,
                    skippedVersion: nil
                ) {
                    state = .available(release: release, currentVersion: currentVersion)
                } else {
                    state = .upToDate(version: currentVersion)
                }
            case .notListed:
                state = .failed(
                    message: "Linkpoint isn't listed on the App Store yet — there is no published iOS release to update to.",
                    release: nil
                )
            case .invalid:
                state = .failed(
                    message: "Couldn't check for updates — the App Store didn't answer. Check your connection and try again.",
                    release: nil
                )
            case .cancelled:
                // A user cancel already returned to idle; never
                // overwrite it with a failure notice.
                state = .idle
            }
        }
    }

    /// Whether a finished check may still write state: only
    /// the latest generation, and never after cancellation.
    nonisolated static func shouldApplyCheckResult(
        generation: Int,
        currentGeneration: Int,
        isCancelled: Bool
    ) -> Bool {
        !isCancelled && generation == currentGeneration
    }

    /// Cancel an in-flight check (Android 8041a326
    /// `cancelDownload()` in iOS parameters): the lookup task
    /// is cancelled and the flow returns to idle so the user
    /// can retry or dismiss. No-op (returns false) unless a
    /// check is actually running -- a manual check shows as
    /// `.checking`; an automatic one runs silently from idle.
    @discardableResult
    func cancelCheck() -> Bool {
        guard state == .checking || checkTask != nil else {
            return false
        }
        checkGeneration += 1
        checkTask?.cancel()
        checkTask = nil
        if state == .checking {
            state = .idle
        }
        return true
    }

    /// Test seam (Android `setStateForTest` parity).
    func setStateForTest(_ newState: AppUpdateState) {
        state = newState
    }

    /// Ask-before-install gate (Android f64ce4e9, session
    /// 1879): a found update waits in `.available` -- the
    /// iOS analogue of Android's `ReadyToInstall` -- and
    /// only an explicit user tap may open the installer
    /// hand-off. Joe's self-update order is check, show,
    /// download, verify signature, ask, install; on iOS
    /// the App Store owns download + signature verify, so
    /// the ask is the gate alert's "Update now" tap or the
    /// Settings sheet's "Open App Store" tap. Automatic
    /// and manual checks only ever reach `.available`;
    /// they never confirm an install.
    nonisolated static func mayOpenAppStore(
        state: AppUpdateState,
        userConfirmedInstall: Bool
    ) -> Bool {
        guard userConfirmedInstall,
              case .available = state else { return false }
        return true
    }

    /// Open the release's App Store page in the App Store app.
    /// This is the whole install step on iOS: the App Store
    /// downloads and installs the update; Linkpoint never touches
    /// the package itself. Fails closed unless the caller is
    /// an explicit install tap (`userConfirmedInstall`), so a
    /// future automatic caller cannot launch the hand-off
    /// the moment a check succeeds.
    func openAppStore(userConfirmedInstall: Bool = false) {
        guard Self.mayOpenAppStore(
                  state: state,
                  userConfirmedInstall: userConfirmedInstall),
              case .available(let release, _) = state
        else { return }
        PlatformBridge.openExternalURL(release.appStoreURL)
    }

    /// "Skip this version": never pop this version again (a newer
    /// version still pops).
    func skip(release: AppStoreRelease) {
        skippedVersion = release.version
        state = .idle
    }

    /// "Later" / dismiss: close the popup without recording a
    /// skip. While checking, dismiss cancels the check instead
    /// of trapping the user in it (session 2034).
    func dismiss() {
        if state == .checking {
            cancelCheck()
        } else {
            state = .idle
        }
    }

    /// Retry from a failure: re-run the manual check.
    func retry() {
        guard case .failed = state else { return }
        checkManual()
    }
}
