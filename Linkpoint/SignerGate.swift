// Linkpoint for iOS — Signer gate: the pure comparison half of the
// self-update verify gate.
//
// Mirrors Linkpoint-Android remote commit `76a562ab`
// (2026-12-05T17:00:01Z, parent `24c0ee3d`, tree `acd53acc`,
// ancestor of Android remote head `591704cf`): "feat(update):
// signer-match gate before install (TeleFlip parity)" —
// `UpdateSigner.kt` (new, +98), `UpdateController.kt` (+15/-1),
// `UpdateSignerTest.kt` (new, +91, 7 tests). Android's self-updater
// verified size + SHA-256 of the downloaded APK but handed it
// straight to the system installer; TeleFlip gates install on an
// explicit signer match, so Android added one: `UpdateSigner`
// compares the downloaded APK's signing certificates with the
// installed app's (SHA-256 digest sets, fail-closed on any read
// failure, GET_SIGNING_CERTIFICATES with the API 26/27
// GET_SIGNATURES fallback), and `UpdateController` runs it right
// after download — a mismatch deletes the file and surfaces a
// plain-language failure instead of an opaque installer refusal.
//
// iOS translation (honest, not faked): iOS enforces code signing
// in the OS — App Store / TestFlight / Appetize installs cannot be
// replaced by an in-app self-install, and this shell has NO
// self-updater and NO download-install flow (see
// docs/SELF-UPDATE-IOS.md, mirror cycle 76: the iOS update flow
// is a version check + an "Open App Store" hand-off, with no
// Downloading / NeedsInstallPermission states by design). There
// is therefore no install step for a gate to sit in front of
// today, and inventing one would be fake parity. What mirrors:
//
//  1. The portable pure comparison — `signaturesMatch` below —
//     is the same rule Android's `UpdateSigner.signaturesMatch`
//     states: two lists of raw signature bytes match when the
//     SETS of their SHA-256 digests are equal and neither side is
//     empty (order-insensitive; subset/superset never match;
//     duplicates collapse). It is landed here as a testable Swift
//     unit so any future in-app downloaded-code path has the gate
//     ready instead of re-deriving it.
//  2. The guard — `selfInstallPathExists` is false, pinned by
//     `SignerGateTests.testNoSelfInstallPathExistsToday`: no
//     in-app install path exists that could bypass the OS signer
//     check. Any future downloaded-code path MUST pass
//     `signaturesMatch` before install and flip this pin with
//     the gate wired in — the pin is a spec lock, not a runtime
//     proof; the real enforcement is iOS code signing itself.
//  3. The plain-language failure wording Android surfaces on a
//     mismatch is carried as `signerMismatchMessage`, for that
//     future path to use verbatim.
//
// Digest source: `AutoBugReporter.sha256Bytes` — CryptoKit's
// SHA-256 where available, with the pure-Swift portable fallback
// already in this tree for targets without CryptoKit (the same
// delegation `StreamingCache.hashedFileName` uses), so this file
// compiles everywhere LinkpointCore builds.
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator exists
// on the Linux VM where this was written. This file compiles under
// Xcode when the linkpoint-base XCFramework is linked — it has never
// been compiled here. Do not present a Linux-side check as an
// Apple build. First proof is Appetize run 151 (the Apple loop's
// read, not this leg's).

import Foundation

/// The signer-match gate, iOS edition.
///
/// The comparison is pure: it takes raw signature bytes on both
/// sides and says only whether the same signing key produced them.
/// Reading the installed app's certificates (iOS: the code-signing
/// identity the OS verified at install) and a candidate bundle's
/// certificates is platform work for the future path that needs it;
/// no such reader exists today because no such path exists.
enum SignerGate {

    /// Lower-case hex SHA-256 of `bytes` — the same digest Android's
    /// `UpdateSigner.sha256Hex` produces (`MessageDigest` SHA-256,
    /// `"%02x"` per byte).
    static func sha256Hex(_ bytes: Data) -> String {
        AutoBugReporter.sha256Bytes(bytes)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// True only when both sides carry at least one signature and
    /// the sets of SHA-256 digests of the raw signature bytes are
    /// equal. Order does not matter; an empty side never matches;
    /// a subset or superset never matches; duplicate certificates
    /// collapse into the set.
    ///
    /// Mirrors `UpdateSigner.signaturesMatch(installed:apk:)`
    /// exactly, including the fail-closed empty-side rule.
    static func signaturesMatch(installed: [Data], candidate: [Data]) -> Bool {
        guard !installed.isEmpty, !candidate.isEmpty else { return false }
        let installedDigests = Set(installed.map { sha256Hex($0) })
        let candidateDigests = Set(candidate.map { sha256Hex($0) })
        return installedDigests == candidateDigests
    }

    /// Spec pin: there is NO in-app self-install path in this shell
    /// today. iOS installs come only from the App Store / TestFlight
    /// / Appetize, where the OS itself verifies the signer — there
    /// is no download-install flow a gate could sit in front of
    /// (docs/SELF-UPDATE-IOS.md, cycle 76). Pinned by
    /// `SignerGateTests.testNoSelfInstallPathExistsToday`.
    ///
    /// Any future in-app downloaded-code path MUST flip this to
    /// `true` AND route the download through `signaturesMatch`
    /// before install, failing closed with `signerMismatchMessage`
    /// on any mismatch or read failure. Flipping the pin without
    /// the gate wired in is a spec violation, not a refactor.
    static let selfInstallPathExists = false

    /// Plain-language failure for a signer mismatch, carried
    /// verbatim from Android's `UpdateController` gate failure
    /// ("The downloaded update isn't signed with Linkpoint's key,
    /// so it wasn't installed.") for the future path that needs it.
    /// Unused today: no install step exists to fail.
    static let signerMismatchMessage =
        "The downloaded update isn't signed with Linkpoint's key, so it wasn't installed."
}
