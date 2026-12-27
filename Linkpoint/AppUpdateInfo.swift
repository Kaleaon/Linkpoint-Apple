// Linkpoint for iOS — App Store update check: pure release logic.
//
// Mirrors Linkpoint-Android remote main 93fcd098 (mirror cycle 76,
// self-update) in iOS parameters. Android downloads an APK from a
// GitHub release and hands it to the system installer; iOS has no
// in-app installer (App Store distribution), so the honest iOS
// equivalent is: check the App Store version, offer the update, and
// hand off to the App Store app. There is NO downloader, NO
// FileProvider, NO install-permission detour and NO APK asset
// handling on iOS — see docs/SELF-UPDATE-IOS.md (F76.5).
//
// iOS versioning rule (F76.3 — pinned, do not copy the Android
// CI-stamp rule blindly): the installed version is the marketing
// version, Info.plist CFBundleShortVersionString (2.0.0 today, from
// the project MARKETING_VERSION). There is no CI run stamp and no
// versionCode on iOS; the build number (CFBundleVersion) is display
// only and is NEVER compared — the App Store serves by marketing
// version. Comparison is component-wise numeric on dotted versions
// ("2.0.0" < "2.0.1", "2.0.0" < "2.0.0.15"); a version with a
// non-numeric or empty component is unparseable and never counts as
// an update.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import Foundation

/// One App Store listing for this bundle, as the iTunes Lookup API
/// reports it: the published marketing version and the canonical
/// App Store page for it. The page URL comes from Apple's own
/// lookup response (`trackViewUrl`) — no App Store id is hardcoded,
/// so the hand-off works the moment the first listing exists.
struct AppStoreRelease: Equatable {
    /// The App Store marketing version, e.g. "2.0.1".
    let version: String
    /// The store listing name (`trackName`), or nil when absent.
    let name: String?
    /// The App Store page URL (`trackViewUrl`).
    let appStoreURL: URL
}

/// The outcome of reading one iTunes Lookup payload. A payload with
/// no results is NOT malformed — it means the app has no App Store
/// listing yet, which is a distinct, plain-language state, never a
/// crash and never "up to date".
enum AppStoreLookupResult: Equatable {
    /// A listing exists; this is its published version.
    case release(AppStoreRelease)
    /// The lookup answered but lists no version of this bundle.
    case notListed
    /// The payload was not JSON, or carried no usable version/URL.
    case invalid
    /// The check was cancelled by the user (session 2034,
    /// Android 8041a326 cancellable self-update download in
    /// iOS parameters: there is no download to cancel, the
    /// lookup itself is). Never produced by `parseLookupJson`
    /// and never a failure -- a cancelled check returns
    /// silently to idle.
    case cancelled
}

/// Parse one iTunes Lookup API payload
/// (`GET https://itunes.apple.com/lookup?bundleId=…`).
/// Returns `.invalid` on any malformed input — a bad payload reads
/// as "no update", never as a crash. Returns `.notListed` when the
/// lookup answered with zero results.
func parseLookupJson(_ json: String) -> AppStoreLookupResult {
    guard let data = json.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
        return .invalid
    }
    guard let results = root["results"] as? [[String: Any]] else {
        return .invalid
    }
    guard let first = results.first else {
        return .notListed
    }
    guard let version = first["version"] as? String,
          !version.trimmingCharacters(in: .whitespaces).isEmpty,
          versionComponents(version) != nil,
          let urlString = first["trackViewUrl"] as? String,
          let url = URL(string: urlString),
          url.scheme == "https"
    else {
        return .invalid
    }
    let name = (first["trackName"] as? String)
        .flatMap { $0.trimmingCharacters(in: .whitespaces) }
        .flatMap { $0.isEmpty ? nil : $0 }
    return .release(AppStoreRelease(version: version, name: name, appStoreURL: url))
}

/// The dotted version as numeric components, or nil when any
/// component is empty or not a number ("2.0.0" -> [2, 0, 0];
/// "2.0.0.x", "2.0.0.", "garbage" -> nil). Mirrors Android's
/// `runFromVersion` null-on-malformed rule, generalised to every
/// component: iOS compares whole versions, not a trailing run.
func versionComponents(_ version: String?) -> [Int]? {
    guard let clean = version?.trimmingCharacters(in: .whitespaces),
          !clean.isEmpty
    else {
        return nil
    }
    var parts: [Int] = []
    for piece in clean.split(separator: ".", omittingEmptySubsequences: false) {
        guard !piece.isEmpty, piece.allSatisfy({ $0.isNumber }),
              let value = Int(piece)
        else {
            return nil
        }
        parts.append(value)
    }
    return parts
}

/// Component-wise numeric comparison of two dotted versions, or
/// nil when either side is unparseable. Missing components count
/// as zero, so "2.0" == "2.0.0" and "2.0.0" < "2.0.0.15".
func compareVersions(_ a: String, _ b: String) -> ComparisonResult? {
    guard let aParts = versionComponents(a),
          let bParts = versionComponents(b)
    else {
        return nil
    }
    let count = max(aParts.count, bParts.count)
    for i in 0 ..< count {
        let av = i < aParts.count ? aParts[i] : 0
        let bv = i < bParts.count ? bParts[i] : 0
        if av < bv { return .orderedAscending }
        if av > bv { return .orderedDescending }
    }
    return .orderedSame
}

/// An update is offered iff the App Store version is strictly
/// newer than the installed version and the user has not skipped
/// exactly this version. A newer release has a different version
/// string, so a skip never hides future releases (the Android
/// `isUpdateAvailable` rule, with the tag replaced by the App
/// Store version — there is no APK asset to require on iOS).
func isUpdateAvailable(
    appStoreVersion: String,
    installedVersion: String,
    skippedVersion: String?
) -> Bool {
    guard let order = compareVersions(appStoreVersion, installedVersion),
          order == .orderedDescending
    else {
        return false
    }
    if let skipped = skippedVersion, !skipped.isEmpty, skipped == appStoreVersion {
        return false
    }
    return true
}

/// The installed build's marketing version: Info.plist
/// CFBundleShortVersionString, validated through
/// `VersionMetadataIntegrityPolicy` with its canonical fallback.
func installedAppVersion() -> String {
    if let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
       VersionMetadataIntegrityPolicy.isWellFormedMarketingVersion(raw) {
        return raw
    }
    return VersionMetadataIntegrityPolicy.fallbackShortVersion
}

/// The installed build number (CFBundleVersion): display only.
/// It is NEVER compared — the App Store serves by marketing
/// version (F76.3).
func installedBuildNumber() -> String {
    if let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
       VersionMetadataIntegrityPolicy.isWellFormedBuildNumber(raw) {
        return raw
    }
    return VersionMetadataIntegrityPolicy.fallbackBuildNumber
}

/// iOS enforces code signing in the OS; in-app self-install is disabled
/// unless a future downloaded-code path flips `SignerGate.selfInstallPathExists`
/// and routes payloads through `SignerGate.signaturesMatch(installed:candidate:)`.
func supportsInAppSelfInstall() -> Bool {
    SignerGate.selfInstallPathExists
}
