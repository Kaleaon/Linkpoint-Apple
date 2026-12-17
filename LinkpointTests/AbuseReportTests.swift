// AbuseReportTests.swift — Pure-Swift unit tests for AbuseReportModel,
// SLurl formatting, LinkpointBaseCapabilities.userReport probing,
// and SocialChatStore.submitAbuseReport capability/error state handling.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AbuseReportTests: XCTestCase {
    // MARK: - Form Validation & Clamping

    func testValidatorRejectsMissingCategoryAndEmptySummary() {
        var draft = AbuseReportDraft(
            category: nil,
            abuserName: "Griefer Resident",
            regionName: "Ahern",
            summary: "Harassment in sandbox"
        )
        XCTAssertEqual(AbuseReportValidator.validate(draft), .failure(.missingCategory))
        XCTAssertFalse(AbuseReportValidator.canSubmit(
            draft: draft,
            isConnected: true,
            supportsUserReport: true
        ))

        draft.category = .harassment
        draft.summary = "   \n\t  "
        XCTAssertEqual(AbuseReportValidator.validate(draft), .failure(.emptySummary))
        XCTAssertFalse(AbuseReportValidator.canSubmit(
            draft: draft,
            isConnected: true,
            supportsUserReport: true
        ))
    }

    func testValidatorRequiresLiveSessionAndUserReportCapability() {
        let validDraft = AbuseReportDraft(
            category: .disturbingThePeace,
            objectName: "Particle Spammer",
            regionName: "Morris",
            summary: "Excessive scripted particles lagging region"
        )

        XCTAssertFalse(AbuseReportValidator.canSubmit(
            draft: validDraft,
            isConnected: false,
            supportsUserReport: true
        ))
        XCTAssertEqual(
            AbuseReportValidator.disabledReason(
                draft: validDraft,
                isConnected: false,
                supportsUserReport: true
            ),
            AbuseReportValidator.offlineNotice
        )

        XCTAssertFalse(AbuseReportValidator.canSubmit(
            draft: validDraft,
            isConnected: true,
            supportsUserReport: false
        ))
        XCTAssertEqual(
            AbuseReportValidator.disabledReason(
                draft: validDraft,
                isConnected: true,
                supportsUserReport: false
            ),
            AbuseReportValidator.unsupportedNotice
        )

        XCTAssertTrue(AbuseReportValidator.canSubmit(
            draft: validDraft,
            isConnected: true,
            supportsUserReport: true
        ))
        XCTAssertNil(AbuseReportValidator.disabledReason(
            draft: validDraft,
            isConnected: true,
            supportsUserReport: true
        ))
    }

    func testBuildSubmissionClampsSummaryAndDetailsAndHonorsScreenshotToggle() {
        let abuserId = UUID()
        let objectId = UUID()
        let screenshotId = UUID()
        let longSummary = String(repeating: "A", count: 200)
        let longDetails = String(repeating: "B", count: 1500)

        var draft = AbuseReportDraft(
            category: .harassment,
            abuserName: "Abuser Resident",
            abuserIdText: abuserId.uuidString,
            objectName: "Pusher Prim",
            objectIdText: objectId.uuidString,
            regionName: "Sandbox Cordova",
            coordinates: AbuseReportCoordinates(x: 128.4, y: 64.7, z: 25.2),
            summary: longSummary,
            details: longDetails,
            includeScreenshot: true
        )

        let built = AbuseReportValidator.buildSubmission(from: draft, screenshotAssetId: screenshotId)
        guard case .success(let submission) = built else {
            return XCTFail("Expected valid submission")
        }
        XCTAssertEqual(submission.category, .harassment)
        XCTAssertEqual(submission.abuserId, abuserId)
        XCTAssertEqual(submission.objectId, objectId)
        XCTAssertEqual(submission.screenshotAssetId, screenshotId)
        XCTAssertEqual(submission.summary.count, AbuseReportValidator.maxSummaryLength)
        XCTAssertEqual(submission.details.count, AbuseReportValidator.maxDetailsLength)
        XCTAssertEqual(
            submission.slurl,
            "https://maps.secondlife.com/secondlife/Sandbox%20Cordova/128/65/25"
        )
        XCTAssertTrue(submission.details.contains("Location: https://maps.secondlife.com/secondlife/Sandbox%20Cordova/128/65/25"))

        draft.includeScreenshot = false
        guard case .success(let noShotSubmission) = AbuseReportValidator.buildSubmission(
            from: draft,
            screenshotAssetId: screenshotId
        ) else {
            return XCTFail("Expected valid submission without screenshot")
        }
        XCTAssertNil(noShotSubmission.screenshotAssetId)
    }

    // MARK: - SLurl Formatting & Coordinate Clamping

    func testSlurlFormatterHandlesEncodingClampingAndBlankRegions() {
        XCTAssertNil(AbuseReportSlurlFormatter.formatMapsSlurl(regionName: "   ", coordinates: nil))
        XCTAssertNil(AbuseReportSlurlFormatter.formatViewerSlurl(regionName: "", coordinates: nil))

        let clamped = AbuseReportCoordinates(x: -10, y: 999, z: 9999)
        XCTAssertEqual(clamped.roundedX, 0)
        XCTAssertEqual(clamped.roundedY, 255)
        XCTAssertEqual(clamped.roundedZ, 4095)

        XCTAssertEqual(
            AbuseReportSlurlFormatter.formatMapsSlurl(
                regionName: "Welcome Island Public",
                coordinates: clamped
            ),
            "https://maps.secondlife.com/secondlife/Welcome%20Island%20Public/0/255/4095"
        )
        XCTAssertEqual(
            AbuseReportSlurlFormatter.formatViewerSlurl(
                regionName: "Welcome Island Public",
                coordinates: clamped
            ),
            "secondlife://Welcome%20Island%20Public/0/255/4095"
        )
    }

    // MARK: - Capability Probing

    func testLinkpointBaseCapabilitiesUserReportProbing() {
        XCTAssertFalse(LinkpointBaseCapabilities.none.userReport)
        XCTAssertFalse(LinkpointBaseCapabilities().userReport)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.userReport)

        let probedNone = LinkpointBaseCapabilities.probe(
            sessionRespondsTo: { _ in false },
            groupInfoRespondsTo: { _ in false }
        )
        XCTAssertFalse(probedNone.userReport)

        for selector in LinkpointBaseCapabilities.userReportSelectors {
            let probed = LinkpointBaseCapabilities.probe(
                sessionRespondsTo: { $0 == selector },
                groupInfoRespondsTo: { _ in false }
            )
            XCTAssertTrue(probed.userReport, "Expected selector \(selector) to enable userReport capability")
        }
    }

    // MARK: - SocialChatStore Submission & Error Handling

    @MainActor
    func testSocialChatStoreSubmitAbuseReportHandlesOfflineUnsupportedFailureAndSuccess() async {
        let store = SocialChatStore(chatLogStore: nil, muteDefaults: UserDefaults(suiteName: "AbuseReportTests-\(UUID().uuidString)") ?? .standard)
        let validDraft = AbuseReportDraft(
            category: .harassment,
            abuserName: "Test Resident",
            regionName: "Ahern",
            coordinates: AbuseReportCoordinates(x: 100, y: 120, z: 24),
            summary: "Repeated chat harassment",
            details: "Followed avatar across parcel"
        )

        // 1. Offline session must fail honestly, never reporting submitted.
        let offlineResult = await store.submitAbuseReport(validDraft)
        XCTAssertFalse(offlineResult.isSubmitted)
        XCTAssertEqual(offlineResult, .offline(reason: AbuseReportValidator.offlineNotice))

        // 2. Online session without userReport capability must report unsupported.
        store.bindSession(gridKey: "agni", name: "Tester Resident")
        store.applyMuteCapabilities(.none)
        XCTAssertFalse(store.supportsUserReport)
        XCTAssertFalse(store.canSubmitAbuseReport)
        let unsupportedResult = await store.submitAbuseReport(validDraft)
        XCTAssertFalse(unsupportedResult.isSubmitted)
        XCTAssertEqual(unsupportedResult, .unsupported(reason: AbuseReportValidator.unsupportedNotice))

        // 3. Enabled capability + bridge failure surfaces explicit failure.
        store.applyMuteCapabilities(LinkpointBaseCapabilities(userReport: true))
        XCTAssertTrue(store.supportsUserReport)
        XCTAssertTrue(store.canSubmitAbuseReport)
        store.onSubmitAbuseReport = { _ in
            .failed(reason: "Simulator circuit disconnected")
        }
        let failedResult = await store.submitAbuseReport(validDraft)
        XCTAssertFalse(failedResult.isSubmitted)
        XCTAssertEqual(failedResult, .failed(reason: "Simulator circuit disconnected"))

        // 4. Enabled capability + valid submission invokes handler with all fields & screenshot UUID.
        let screenshotId = UUID()
        var capturedSubmission: AbuseReportSubmission?
        store.onSubmitAbuseReport = { submission in
            capturedSubmission = submission
            return .submitted(message: AbuseReportValidator.submittedConfirmation)
        }
        let successResult = await store.submitAbuseReport(validDraft, screenshotAssetId: screenshotId)
        XCTAssertTrue(successResult.isSubmitted)
        XCTAssertEqual(successResult, .submitted(message: AbuseReportValidator.submittedConfirmation))
        XCTAssertEqual(capturedSubmission?.category, .harassment)
        XCTAssertEqual(capturedSubmission?.summary, "Repeated chat harassment")
        XCTAssertEqual(capturedSubmission?.screenshotAssetId, screenshotId)
        XCTAssertEqual(
            capturedSubmission?.slurl,
            "https://maps.secondlife.com/secondlife/Ahern/100/120/24"
        )
    }
}
