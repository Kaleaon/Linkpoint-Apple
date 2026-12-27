// Linkpoint for iOS — App Store update check: the network half.
//
// Mirrors Linkpoint-Android remote main 93fcd098 (mirror cycle 76,
// self-update) in iOS parameters. Android fetches
// `GET /repos/Kaleaon/Linkpoint-Android/releases/latest` over
// OkHttp and downloads the APK; iOS fetches the iTunes Lookup API
// for this bundle and downloads nothing — the App Store app does
// the download and install. Every failure is a `.invalid` result,
// never a thrown error: an update check must never break app start
// or the settings screen.
//
// iOS parameters honoured (see docs/SELF-UPDATE-IOS.md, F76.7):
// - Foreground only: a plain `URLSession.shared` data task, run
//   while the app is foregrounded. No background session, no
//   BGAppRefreshTask, no `UIBackgroundModes` — a version check must
//   not run afoul of iOS background-execution limits.
// - The lookup URL is built from the live bundle id, so the check
//   follows the bundle whatever it is renamed to; the bundle id
//   today is `app.linkpoint.viewer`.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Thin URLSession wrapper over the iTunes Lookup API for this
/// bundle (public API — no auth, no key). Every failure is an
/// `.invalid` lookup result, never an exception escaping to the
/// caller.
struct AppUpdateChecker {
    /// The lookup endpoint for this bundle. Built from the live
    /// bundle identifier so the check follows the bundle id.
    static func lookupURL(bundleId: String = Bundle.main.bundleIdentifier ?? "app.linkpoint.viewer") -> URL? {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleId),
            URLQueryItem(name: "country", value: "US"),
        ]
        return components?.url
    }

    /// The latest App Store listing for this bundle, or `.invalid`
    /// when unreachable / unparsable, or `.notListed` when the app
    /// has no App Store listing yet.
    func fetchLatest() async -> AppStoreLookupResult {
        guard let url = Self.lookupURL() else {
            return .invalid
        }
        do {
            let (data, response) = try await URLSession.shared.boundedData(
                from: url,
                maxResponseBytes: HttpResponseCapPolicy.maxGridMetadataBytes
            )
            guard let http = response as? HTTPURLResponse,
                  (200 ..< 300).contains(http.statusCode),
                  let body = String(data: data, encoding: .utf8)
            else {
                return .invalid
            }
            if Task.isCancelled {
                return .cancelled
            }
            return parseLookupJson(body)
        } catch {
            return Self.result(for: error)
        }
    }

    /// Cancellation is not a lookup failure (Android 8041a326:
    /// the checker rethrows CancellationException instead of
    /// swallowing it via runCatching). URLSession surfaces a
    /// cancelled task as `URLError.cancelled`; structured
    /// concurrency surfaces `CancellationError`. Both map to
    /// `.cancelled`; every other error stays `.invalid`.
    static func result(for error: Error) -> AppStoreLookupResult {
        if error is CancellationError {
            return .cancelled
        }
        if let urlError = error as? URLError,
           urlError.code == .cancelled {
            return .cancelled
        }
        return .invalid
    }
}
