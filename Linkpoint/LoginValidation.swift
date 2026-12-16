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
        let gridKey: String
        let gridOrigin: LocalSimulatorAutoStartPolicy.GridOrigin
        let customGrids: [CustomGridRecord]
        let customStartGridMismatch: SlurlGridMismatch?

        init(
            isWorking: Bool,
            avatarName: String,
            password: String,
            tosAccepted: Bool,
            customStartMode: Bool,
            customStartInput: String,
            selectedDestination: SlurlDestination?,
            needsMfa: Bool = false,
            mfaInput: String = "",
            gridKey: String = "agni",
            gridOrigin: LocalSimulatorAutoStartPolicy.GridOrigin = .builtIn,
            customGrids: [CustomGridRecord] = [],
            customStartGridMismatch: SlurlGridMismatch? = nil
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
            self.gridKey = gridKey
            self.gridOrigin = gridOrigin
            self.customGrids = customGrids
            self.customStartGridMismatch = customStartGridMismatch
        }
    }

    enum BlockingReason: Equatable {
        case working
        case emptyAvatarName
        case emptyPassword
        case tosNotAccepted
        case invalidCustomStart
        case unrecognizedCustomStartGrid(host: String)
        case mismatchedCustomStartGrid(host: String)
        case emptyMfaToken
    }

    /// Returns the first reason login submission must be blocked, or `nil`
    /// when all form requirements are satisfied.
    static func blockingReason(for input: Input) -> BlockingReason? {
        if let blocker = LocalSimulatorAutoStartPolicy.submitBlocker(
            isWorking: input.isWorking,
            avatarName: input.avatarName,
            password: input.password,
            tosAccepted: input.tosAccepted,
            gridKey: input.gridKey,
            origin: input.gridOrigin
        ) {
            switch blocker {
            case .working:
                return .working
            case .emptyAvatarName:
                return .emptyAvatarName
            case .emptyPassword:
                return .emptyPassword
            case .tosNotAccepted:
                return .tosNotAccepted
            }
        }
        if input.customStartMode {
            if !input.customStartInput.isEmpty && input.selectedDestination == nil {
                return .invalidCustomStart
            }
            let mismatch = input.customStartGridMismatch ?? SlurlGridResolver.mismatch(
                for: input.selectedDestination,
                activeGridKey: input.gridKey,
                customGrids: input.customGrids
            )
            if let mismatch {
                switch mismatch {
                case .unrecognizedHost(let host):
                    return .unrecognizedCustomStartGrid(host: host)
                case .mismatchedGrid(let host, _):
                    return .mismatchedCustomStartGrid(host: host)
                }
            }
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
