// Linkpoint for iOS — pure login form validation rules.
//
// Shared by LoginView's Log in button `.disabled` modifier, password
// field `.onSubmit`, and `attemptLogin()` so keyboard Return and button
// taps enforce identical credential, Terms of Service, and custom SLurl
// rules.

import Foundation

/// Pure validation helper for the iOS login form.
enum LoginFormValidator {
    struct Input: Equatable {
        let isWorking: Bool
        let avatarName: String
        let password: String
        let tosAccepted: Bool
        let customStartMode: Bool
        let customStartInput: String
        let selectedDestination: SlurlDestination?
        let needsMfa: Bool
        let mfaInput: String

        init(
            isWorking: Bool,
            avatarName: String,
            password: String,
            tosAccepted: Bool,
            customStartMode: Bool,
            customStartInput: String,
            selectedDestination: SlurlDestination?,
            needsMfa: Bool = false,
            mfaInput: String = ""
        ) {
            self.isWorking = isWorking
            self.avatarName = avatarName
            self.password = password
            self.tosAccepted = tosAccepted
            self.customStartMode = customStartMode
            self.customStartInput = customStartInput
            self.selectedDestination = selectedDestination
            self.needsMfa = needsMfa
            self.mfaInput = mfaInput
        }
    }

    enum BlockingReason: Equatable {
        case working
        case emptyAvatarName
        case emptyPassword
        case tosNotAccepted
        case invalidCustomStart
        case emptyMfaToken
    }

    /// Returns the first reason login submission must be blocked, or `nil`
    /// when all form requirements are satisfied.
    static func blockingReason(for input: Input) -> BlockingReason? {
        if input.isWorking {
            return .working
        }
        if input.avatarName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .emptyAvatarName
        }
        if input.password.isEmpty {
            return .emptyPassword
        }
        if !input.tosAccepted {
            return .tosNotAccepted
        }
        if input.customStartMode
            && !input.customStartInput.isEmpty
            && input.selectedDestination == nil {
            return .invalidCustomStart
        }
        if input.needsMfa && MfaHardeningPolicy.sanitizeMfaToken(input.mfaInput).isEmpty {
            return .emptyMfaToken
        }
        return nil
    }

    /// Returns `true` only when the login form is valid and ready to submit.
    static func canSubmit(_ input: Input) -> Bool {
        blockingReason(for: input) == nil
    }
}
