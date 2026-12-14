// Linkpoint for iOS — MFA hardening login contract
// (mirror cycle 418, STAGED).
//
// Swift translation of Android PR64 e46dd861 MFA hardening as
// briefed by the mirror coordinator. Landing is BLOCKED on the
// s896 execution-risk flag — staged only, not landed to
// Kaleaon/Linkpoint-Apple. Apple proof pending (no Xcode here).
//
// iOS parameters (translation, never a macOS/Android shell
// copy): Swift/SwiftUI, touch, single-window phone/tablet,
// safe areas owned by the shell. Pure value-type policy — no
// SwiftUI/UIKit. The shell binds a SwiftUI TextField with
// textContentType .oneTimeCode, keyboard .asciiCapable,
// autocapitalization .never, autocorrection disabled, and a
// 44pt minimum touch target inside the safe area; that live
// wiring is catch-up, not claimed here.

import Foundation

enum MfaHardeningPolicy {
    static let maxTokenLength = 32
    static let maxMfaHashLength = 256
    static let verifyLabel = "Verify & Log in"
    static let loginLabel = "Log in"

    // (1) Strip whitespace (incl. U+00A0/U+2007/U+202F),
    // '-' and U+2010...U+2015/U+2212, then cap at 32.
    static func sanitizeMfaToken(_ raw: String) -> String {
        let stripped: Set<Unicode.Scalar> = [
            "\u{00A0}", "\u{2007}", "\u{202F}",
            "-", "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}",
            "\u{2014}", "\u{2015}", "\u{2212}",
        ]
        var out = ""
        for scalar in raw.unicodeScalars {
            if stripped.contains(scalar) { continue }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            out.unicodeScalars.append(scalar)
            if out.count >= maxTokenLength { break }
        }
        return String(out.prefix(maxTokenLength))
    }

    // (5) Input filter: alphanumerics, space, '-' only, cap 32.
    static func filterMfaInput(_ raw: String) -> String {
        var out = ""
        for scalar in raw.unicodeScalars {
            let ok = CharacterSet.alphanumerics.contains(scalar)
                || scalar == " " || scalar == "-"
            if ok { out.unicodeScalars.append(scalar) }
            if out.count >= maxTokenLength { break }
        }
        return String(out.prefix(maxTokenLength))
    }

    static func trimmedOrNil(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    // (2) Source-verified s1014 vs Android Login.kt
    // describeFailure: reason/error_code are each trimmed +
    // lowercased, NO fallback between them; the known-reason
    // lookup tries reason first, then error_code, and the
    // derived code maps mfa_challenge -> mfa_required,
    // mfa_failure -> mfa_failed. mfa_hash trimmed, empty -> nil.
    struct LoginFailure: Equatable {
        var reason: String?
        var errorCode: String?
        var mfaHash: String?

        var normalizedReason: String {
            (reason ?? "").trimmingCharacters(
                in: .whitespacesAndNewlines
            ).lowercased()
        }

        var normalizedErrorCode: String {
            (errorCode ?? "").trimmingCharacters(
                in: .whitespacesAndNewlines
            ).lowercased()
        }

        var mfaRequired: Bool {
            ["mfa_challenge", "mfa_failure"].contains(normalizedReason)
                || ["mfa_challenge", "mfa_failure"]
                .contains(normalizedErrorCode)
        }

        // Derived code for the MFA reasons (reason wins, as in
        // Android's REASONS[reason] ?: REASONS[errorCode]).
        var derivedCode: String {
            for key in [normalizedReason, normalizedErrorCode] {
                if key == "mfa_challenge" { return "mfa_required" }
                if key == "mfa_failure" { return "mfa_failed" }
            }
            return mfaRequired ? "mfa_required" : "login_failed"
        }

        var normalizedMfaHash: String? { trimmedOrNil(mfaHash) }

        // (3) rejectedCode (ViewerHost): code mfa_failed OR
        // reason mfa_failure OR a (sanitized) token submitted.
        func isRejectedCode(submittedToken: String) -> Bool {
            derivedCode == "mfa_failed"
                || normalizedReason == "mfa_failure"
                || !sanitizeMfaToken(submittedToken).isEmpty
        }
    }

    // (4) ViewerHost: remember=false clears the stored hash;
    // remember=true saves a fresh candidate when present and
    // otherwise KEEPS the existing stored hash (s1014 fix).
    static func storedMfaHash(
        remember: Bool, candidate: String?, existing: String?
    ) -> String? {
        guard remember else { return nil }
        return trimmedOrNil(candidate) ?? trimmedOrNil(existing)
    }

    // Wire MFA hash policy (s1014): suppress the stored hash when a fresh
    // sanitized MFA token is being sent; otherwise send the trimmed stored
    // hash capped at 256 characters.
    static func wireMfaHash(sanitizedToken: String, storedHash: String?) -> String {
        guard sanitizeMfaToken(sanitizedToken).isEmpty else { return "" }
        guard let trimmed = trimmedOrNil(storedHash) else { return "" }
        return String(trimmed.prefix(maxMfaHashLength))
    }

    static let mfaHashService = "linkpoint.mfa-hash"

    static func mfaHashAccount(gridKey: String, name: String) -> String {
        "\(gridKey):\(name)"
    }

    static func deleteMfaHash(
        gridKey: String,
        name: String,
        keychain: KeychainStore = .shared
    ) {
        keychain.delete(
            service: mfaHashService,
            account: mfaHashAccount(gridKey: gridKey, name: name)
        )
    }

    /// Returns the stored MFA trust hash to attach to an outbound login or
    /// reconnect request when `remember` is `true`, or deletes any stale
    /// Keychain item and returns `""` when `remember` is `false`.
    static func outboundMfaHash(
        remember: Bool,
        gridKey: String,
        name: String,
        keychain: KeychainStore = .shared
    ) -> String {
        let account = mfaHashAccount(gridKey: gridKey, name: name)
        guard remember else {
            keychain.delete(service: mfaHashService, account: account)
            return ""
        }
        return trimmedOrNil(keychain.read(service: mfaHashService, account: account)) ?? ""
    }

    /// Persists or clears the `linkpoint.mfa-hash` Keychain item after a
    /// successful login according to `storedMfaHash(remember:candidate:existing:)`.
    static func persistMfaHash(
        remember: Bool,
        candidate: String?,
        gridKey: String,
        name: String,
        keychain: KeychainStore = .shared
    ) {
        let account = mfaHashAccount(gridKey: gridKey, name: name)
        guard remember else {
            keychain.delete(service: mfaHashService, account: account)
            return
        }

        let existingResult = keychain.readResult(service: mfaHashService, account: account)
        let existing: String?
        switch existingResult {
        case .found(let value):
            existing = value
        case .notFound:
            existing = nil
        case .failure:
            // Preserve a locked Keychain item when no fresh candidate is present.
            if trimmedOrNil(candidate) == nil {
                return
            }
            existing = nil
        }

        if let target = storedMfaHash(remember: true, candidate: candidate, existing: existing) {
            keychain.write(target, service: mfaHashService, account: account)
        } else {
            keychain.delete(service: mfaHashService, account: account)
        }
    }

    // (5) Show the MFA field for NeedsMfa, the agni/aditi
    // grids, or once the user has typed anything.
    static func showsMfaField(needsMfa: Bool, grid: String, input: String) -> Bool {
        if needsMfa || !input.isEmpty { return true }
        // Exact canonical grid KEY match (Android gridKey ==
        // Grid.AGNI.key); no trim/case folding (s1014 fix).
        return grid == "agni" || grid == "aditi"
    }

    enum StartLocation: Equatable {
        case home
        case lastLocation
        case custom(destination: String)
    }

    // (5) canSubmit gates: Working, blank name, empty
    // password, no ToS, custom start without destination,
    // NeedsMfa with empty sanitized token.
    static func canSubmit(
        isWorking: Bool,
        accountName: String,
        password: String,
        tosAccepted: Bool,
        start: StartLocation,
        needsMfa: Bool,
        mfaInput: String
    ) -> Bool {
        if isWorking { return false }
        if accountName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        if password.isEmpty { return false }
        if !tosAccepted { return false }
        if case .custom(let destination) = start,
           destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return false
        }
        if needsMfa && sanitizeMfaToken(mfaInput).isEmpty { return false }
        return true
    }

    // (6) Account change clears MFA input + prompt; the error
    // shows when rejectedCode and the sanitized token is empty;
    // the submit label is "Verify & Log in" iff NeedsMfa
    // (LoginScreen needsMfa != null — NOT merely field-showing;
    // s1014 fix).
    struct LoginMfaState: Equatable {
        var mfaInput: String = ""
        var needsMfaPrompt: Bool = false
        var rejectedCode: Bool = false

        mutating func accountChanged() {
            mfaInput = ""
            needsMfaPrompt = false
            rejectedCode = false
        }

        var showsMfaError: Bool {
            rejectedCode && sanitizeMfaToken(mfaInput).isEmpty
        }
    }

    static func submitLabel(needsMfa: Bool) -> String {
        needsMfa ? verifyLabel : loginLabel
    }
}
