import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ThemedTextFieldErrorPolicyTests: XCTestCase {
    typealias P = ThemedTextFieldErrorPolicy

    func testConstantsAndCacheKeys() {
        XCTAssertEqual(P.fieldMinHeightPt, 44.0)
        XCTAssertFalse(P.errorIsColourOnly)
        XCTAssertEqual(P.cacheLimitErrorKey(inputInGb: true),
                       "settings_cache_limit_error_gb")
        XCTAssertEqual(P.cacheLimitErrorKey(inputInGb: false),
                       "settings_cache_limit_error_mb")
        XCTAssertEqual(P.cacheLimitRangeHintKey,
                       "settings_cache_limit_range_hint")
        XCTAssertEqual(P.cacheLimitMinGb, 0.25)
        XCTAssertEqual(P.cacheLimitMaxMb, 102_400)
    }

    func testElevenWiredSites() {
        XCTAssertEqual(P.FieldSite.allCases.count, 11)
    }

    func testMessageAloneSetsEffectiveError() {
        let d = P.decide(isError: false,
                         errorMessage: "Enter a valid UUID.",
                         hasCallerSupportingText: false)
        XCTAssertTrue(d.effectiveIsError)
        XCTAssertEqual(d.accessibilityErrorValue,
                       "Enter a valid UUID.")
        XCTAssertEqual(d.supportingSource, .defaultError)
        XCTAssertEqual(d.defaultSupportingText,
                       "Enter a valid UUID.")
        XCTAssertTrue(d.showsErrorIcon)
        XCTAssertFalse(d.missingErrorMessage)
    }

    func testBlankMessageIsNoError() {
        for msg in [nil, "", "   "] as [String?] {
            let d = P.decide(isError: false, errorMessage: msg,
                             hasCallerSupportingText: false)
            XCTAssertFalse(d.effectiveIsError)
            XCTAssertNil(d.errorMessage)
            XCTAssertNil(d.accessibilityErrorValue)
            XCTAssertEqual(d.supportingSource, .none)
            XCTAssertEqual(d.announcement, .none)
            XCTAssertFalse(d.showsErrorIcon)
        }
    }

    func testIsErrorWithoutMessageIsFlaggedNotColourOnly() {
        let d = P.decide(isError: true, errorMessage: nil,
                         hasCallerSupportingText: false)
        XCTAssertTrue(d.effectiveIsError)
        XCTAssertTrue(d.missingErrorMessage)
        XCTAssertTrue(d.showsErrorIcon)
        XCTAssertNil(d.defaultSupportingText)
    }

    func testCallerSupportingWinsOverDefault() {
        let d = P.decide(isError: true, errorMessage: "Bad.",
                         hasCallerSupportingText: true)
        XCTAssertEqual(d.supportingSource, .caller)
        XCTAssertNil(d.defaultSupportingText)
        XCTAssertEqual(d.accessibilityErrorValue, "Bad.")
    }

    func testAnnouncementOncePerDistinctMessage() {
        let first = P.decide(isError: true,
                             errorMessage: "Bad URL.",
                             hasCallerSupportingText: false)
        XCTAssertEqual(first.announcement, .politeOnce)
        let rerender = P.decide(
            isError: true, errorMessage: "Bad URL.",
            hasCallerSupportingText: true,
            previouslyAnnouncedMessage: "Bad URL."
        )
        XCTAssertEqual(rerender.announcement, .none)
        let changed = P.decide(
            isError: true, errorMessage: "Still bad.",
            hasCallerSupportingText: false,
            previouslyAnnouncedMessage: "Bad URL."
        )
        XCTAssertEqual(changed.announcement, .politeOnce)
    }

    func testMessageTrimmedOnce() {
        XCTAssertEqual(P.normalizedMessage("  Bad. \n"), "Bad.")
        XCTAssertNil(P.normalizedMessage(" \t "))
        XCTAssertNil(P.normalizedMessage(nil))
    }

    func testServerErrorPreferredOverValidation() {
        XCTAssertEqual(
            P.preferredMessage(serverError: "Taken.",
                               validationError: "Too long."),
            "Taken."
        )
        XCTAssertEqual(
            P.preferredMessage(serverError: " ",
                               validationError: "Too long."),
            "Too long."
        )
        XCTAssertNil(P.preferredMessage(serverError: nil,
                                        validationError: nil))
    }

    func testMcpReasonGatedByIsError() {
        XCTAssertEqual(P.gatedMessage(reason: "Not https.",
                                      isError: true),
                       "Not https.")
        XCTAssertNil(P.gatedMessage(reason: "Not https.",
                                    isError: false))
    }

    func testGuardrailFlagsValidatedWithoutSemantics() {
        let sites = [
            P.CallSite(site: .cacheLimit, isError: .validated,
                       hasErrorMessage: false,
                       hasFieldErrorModifier: false),
            P.CallSite(site: .contactEditor,
                       isError: .validated,
                       hasErrorMessage: true,
                       hasFieldErrorModifier: false),
            P.CallSite(site: .displayName, isError: .validated,
                       hasErrorMessage: false,
                       hasFieldErrorModifier: true),
        ]
        XCTAssertEqual(P.guardrailViolations(sites),
                       [.cacheLimit])
    }

    func testGuardrailExemptsAbsentAndLiteralFalse() {
        let sites = [
            P.CallSite(site: .mcpUrlPrimary, isError: .absent,
                       hasErrorMessage: false,
                       hasFieldErrorModifier: false),
            P.CallSite(site: .mcpUrlSecondary,
                       isError: .literalFalse,
                       hasErrorMessage: false,
                       hasFieldErrorModifier: false),
        ]
        XCTAssertTrue(P.guardrailViolations(sites).isEmpty)
    }
}
