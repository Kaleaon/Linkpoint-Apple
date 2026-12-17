// AbuseReportModel.swift — Pure-Swift Second Life Abuse Report domain model,
// validation, SLurl formatting, and submission state machine (LinkpointCore).
//
// Zero UIKit/SwiftUI/`linkpoint_base` imports so every rule is unit-tested
// directly on macOS and Linux via `swift test`.

import Foundation

/// Standard Second Life `Viewerhelp:Report_Abuse` / `UserReport` protocol categories.
/// Raw values correspond to Second Life's `UserReport` `Category` U8 codes.
public enum AbuseReportCategory: Int, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case assault = 31
    case disclosure = 32
    case disturbingThePeace = 33
    case fraud = 34
    case harassment = 35
    case indecency = 36
    case intellectualProperty = 37
    case intolerance = 38
    case landEncroachment = 39
    case ageViolation = 40
    case wagering = 41
    case other = 42

    public var id: Int { rawValue }

    /// Protocol `Category` U8 code transmitted in `UserReport`.
    public var protocolCode: Int { rawValue }

    /// Resident-facing category label matching Second Life `Viewerhelp:Report_Abuse`.
    public var displayName: String {
        switch self {
        case .assault:
            return "Assault (combat, pushing, shoving)"
        case .disclosure:
            return "Disclosure (real-world info, remote monitoring)"
        case .disturbingThePeace:
            return "Disturbing the Peace (griefing, spam, scripts)"
        case .fraud:
            return "Fraud (L$, US$, land)"
        case .harassment:
            return "Harassment (verbal abuse, impeding movement)"
        case .indecency:
            return "Indecency (broadly offensive or mature content)"
        case .intellectualProperty:
            return "Intellectual Property Infringement"
        case .intolerance:
            return "Intolerance (hate speech or bigotry)"
        case .landEncroachment:
            return "Land (encroachment, terraforming)"
        case .ageViolation:
            return "Age (age play or underage content)"
        case .wagering:
            return "Wagering / Skill Gaming Violation"
        case .other:
            return "Other"
        }
    }
}

/// Entry-point surface that launched the Report Abuse composer.
public enum AbuseReportSource: String, Equatable, Hashable, Sendable {
    case radar
    case profile
    case objectInspector
    case help
}

/// Region-local coordinates for an Abuse Report, clamped to valid Second Life region bounds.
public struct AbuseReportCoordinates: Equatable, Hashable, Sendable {
    public let x: Double
    public let y: Double
    public let z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = Self.clamp(x, min: Double(SlurlParser.minXY), max: Double(SlurlParser.maxXY))
        self.y = Self.clamp(y, min: Double(SlurlParser.minXY), max: Double(SlurlParser.maxXY))
        self.z = Self.clamp(z, min: Double(SlurlParser.minZ), max: Double(SlurlParser.maxZ))
    }

    public var roundedX: Int {
        Int(x.rounded())
    }

    public var roundedY: Int {
        Int(y.rounded())
    }

    public var roundedZ: Int {
        Int(z.rounded())
    }

    public var displayLabel: String {
        "\(roundedX), \(roundedY), \(roundedZ)"
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        guard value.isFinite else { return lower }
        return Swift.min(Swift.max(value, lower), upper)
    }
}

/// Prefill payload passed from Radar, Resident Profile, Object Inspector, or Help.
public struct AbuseReportPrefill: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let source: AbuseReportSource
    public let abuserName: String
    public let abuserId: UUID?
    public let objectName: String
    public let objectId: UUID?
    public let regionName: String
    public let coordinates: AbuseReportCoordinates?

    public init(
        id: UUID = UUID(),
        source: AbuseReportSource,
        abuserName: String = "",
        abuserId: UUID? = nil,
        objectName: String = "",
        objectId: UUID? = nil,
        regionName: String = "",
        coordinates: AbuseReportCoordinates? = nil
    ) {
        self.id = id
        self.source = source
        self.abuserName = abuserName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.abuserId = abuserId
        self.objectName = objectName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.objectId = objectId
        self.regionName = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.coordinates = coordinates
    }
}

/// Mutable form state edited inside the Report Abuse composer.
public struct AbuseReportDraft: Equatable, Sendable {
    public var category: AbuseReportCategory?
    public var abuserName: String
    public var abuserIdText: String
    public var objectName: String
    public var objectIdText: String
    public var regionName: String
    public var coordinates: AbuseReportCoordinates?
    public var summary: String
    public var details: String
    public var includeScreenshot: Bool

    public init(
        category: AbuseReportCategory? = nil,
        abuserName: String = "",
        abuserIdText: String = "",
        objectName: String = "",
        objectIdText: String = "",
        regionName: String = "",
        coordinates: AbuseReportCoordinates? = nil,
        summary: String = "",
        details: String = "",
        includeScreenshot: Bool = true
    ) {
        self.category = category
        self.abuserName = abuserName
        self.abuserIdText = abuserIdText
        self.objectName = objectName
        self.objectIdText = objectIdText
        self.regionName = regionName
        self.coordinates = coordinates
        self.summary = summary
        self.details = details
        self.includeScreenshot = includeScreenshot
    }

    public init(prefill: AbuseReportPrefill) {
        self.init(
            category: nil,
            abuserName: prefill.abuserName,
            abuserIdText: prefill.abuserId?.uuidString.lowercased() ?? "",
            objectName: prefill.objectName,
            objectIdText: prefill.objectId?.uuidString.lowercased() ?? "",
            regionName: prefill.regionName,
            coordinates: prefill.coordinates,
            summary: "",
            details: "",
            includeScreenshot: true
        )
    }

    public var parsedAbuserId: UUID? {
        UUID(uuidString: abuserIdText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public var parsedObjectId: UUID? {
        UUID(uuidString: objectIdText.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Validated `UserReport` wire payload ready to hand to `SessionBridge` / `linkpoint_base`.
public struct AbuseReportSubmission: Equatable, Sendable {
    public let category: AbuseReportCategory
    public let abuserName: String
    public let abuserId: UUID?
    public let objectName: String
    public let objectId: UUID?
    public let regionName: String
    public let coordinates: AbuseReportCoordinates
    public let slurl: String?
    public let summary: String
    public let details: String
    public let screenshotAssetId: UUID?

    public init(
        category: AbuseReportCategory,
        abuserName: String,
        abuserId: UUID?,
        objectName: String,
        objectId: UUID?,
        regionName: String,
        coordinates: AbuseReportCoordinates,
        slurl: String?,
        summary: String,
        details: String,
        screenshotAssetId: UUID?
    ) {
        self.category = category
        self.abuserName = abuserName
        self.abuserId = abuserId
        self.objectName = objectName
        self.objectId = objectId
        self.regionName = regionName
        self.coordinates = coordinates
        self.slurl = slurl
        self.summary = summary
        self.details = details
        self.screenshotAssetId = screenshotAssetId
    }
}

/// Validation errors returned before a `UserReport` packet is constructed.
public enum AbuseReportValidationError: Error, Equatable, Sendable {
    case missingCategory
    case emptySummary

    public var localizedDescription: String {
        switch self {
        case .missingCategory:
            return "Select an abuse category before sending."
        case .emptySummary:
            return "Enter a brief summary of the incident before sending."
        }
    }
}

/// Explicit outcome of submitting a `UserReport` via `SocialChatStore` and `SessionBridge`.
/// Never reports `.submitted` unless the `linkpoint_base` `UserReport` call succeeded.
public enum AbuseReportSubmissionResult: Equatable, Sendable {
    case submitted(message: String)
    case offline(reason: String)
    case unsupported(reason: String)
    case validationFailed(reason: String)
    case failed(reason: String)

    public var isSubmitted: Bool {
        if case .submitted = self { return true }
        return false
    }

    public var statusMessage: String {
        switch self {
        case .submitted(let message):
            return message
        case .offline(let reason),
             .unsupported(let reason),
             .validationFailed(let reason),
             .failed(let reason):
            return reason
        }
    }
}

/// Local screenshot capture and zero-fee upload status for the Report Abuse composer.
public enum AbuseReportScreenshotState: Equatable, Sendable {
    case idle
    case capturing
    case ready
    case unavailable(String)
    case uploading
    case uploaded(UUID)
    case failed(String)
}

/// Pure-Swift SLurl and report-details formatting helpers for Second Life Governance reports.
public enum AbuseReportSlurlFormatter {
    private static let regionAllowedCharacters: CharacterSet = {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return allowed
    }()

    /// Formats a Second Life Maps SLurl (`https://maps.secondlife.com/secondlife/<Region>/<x>/<y>/<z>`).
    /// Returns `nil` if `regionName` is blank after trimming.
    public static func formatMapsSlurl(
        regionName: String,
        coordinates: AbuseReportCoordinates?
    ) -> String? {
        let trimmedRegion = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegion.isEmpty else { return nil }
        let encodedRegion = trimmedRegion.addingPercentEncoding(withAllowedCharacters: regionAllowedCharacters)
            ?? trimmedRegion
        let coords = coordinates ?? AbuseReportCoordinates(
            x: Double(SlurlParser.defaultX),
            y: Double(SlurlParser.defaultY),
            z: Double(SlurlParser.defaultZ)
        )
        return "https://maps.secondlife.com/secondlife/\(encodedRegion)/\(coords.roundedX)/\(coords.roundedY)/\(coords.roundedZ)"
    }

    /// Formats an in-viewer `secondlife://` SLurl (`secondlife://<Region>/<x>/<y>/<z>`).
    /// Returns `nil` if `regionName` is blank after trimming.
    public static func formatViewerSlurl(
        regionName: String,
        coordinates: AbuseReportCoordinates?
    ) -> String? {
        let trimmedRegion = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRegion.isEmpty else { return nil }
        let encodedRegion = trimmedRegion.addingPercentEncoding(withAllowedCharacters: regionAllowedCharacters)
            ?? trimmedRegion
        let coords = coordinates ?? AbuseReportCoordinates(
            x: Double(SlurlParser.defaultX),
            y: Double(SlurlParser.defaultY),
            z: Double(SlurlParser.defaultZ)
        )
        return "secondlife://\(encodedRegion)/\(coords.roundedX)/\(coords.roundedY)/\(coords.roundedZ)"
    }

    /// Composes the final `Details` field sent in `UserReport`, prepending structured
    /// location SLurl and target identifiers when present and clamping to `maxDetailsLength`.
    public static func composeDetails(
        userDetails: String,
        slurl: String?,
        abuserName: String,
        objectName: String,
        maxLength: Int = AbuseReportValidator.maxDetailsLength
    ) -> String {
        var headerLines: [String] = []
        if let slurl, !slurl.isEmpty {
            headerLines.append("Location: \(slurl)")
        }
        let trimmedAbuser = abuserName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAbuser.isEmpty {
            headerLines.append("Abuser: \(trimmedAbuser)")
        }
        let trimmedObject = objectName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedObject.isEmpty {
            headerLines.append("Object: \(trimmedObject)")
        }
        let trimmedDetails = userDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        let combined: String
        if headerLines.isEmpty {
            combined = trimmedDetails
        } else if trimmedDetails.isEmpty {
            combined = headerLines.joined(separator: "\n")
        } else {
            combined = "\(headerLines.joined(separator: "\n"))\n\n\(trimmedDetails)"
        }
        return AbuseReportValidator.clamp(combined, maxLength: maxLength)
    }
}

/// Pure-Swift validation and payload builder for Second Life `UserReport` submissions.
public enum AbuseReportValidator {
    public static let maxSummaryLength = 128
    public static let maxDetailsLength = 1023
    public static let offlineNotice = "Connect to a live Second Life session to submit an abuse report."
    public static let unsupportedNotice = "This build of linkpoint_base does not support UserReport submission yet. No report will be sent or queued."
    public static let submittedConfirmation = "Abuse report sent to Second Life Governance."

    /// Clamps `text` to at most `maxLength` characters.
    public static func clamp(_ text: String, maxLength: Int) -> String {
        guard maxLength > 0 else { return "" }
        if text.count <= maxLength { return text }
        return String(text.prefix(maxLength))
    }

    /// Returns a user-facing reason why Send is disabled, or `nil` when all preconditions are met.
    public static func disabledReason(
        draft: AbuseReportDraft,
        isConnected: Bool,
        supportsUserReport: Bool
    ) -> String? {
        guard isConnected else {
            return offlineNotice
        }
        guard supportsUserReport else {
            return unsupportedNotice
        }
        if case .failure(let error) = validate(draft) {
            return error.localizedDescription
        }
        return nil
    }

    /// True only when the session is connected, `linkpoint_base` supports `UserReport`,
    /// a category is selected, and the summary is non-empty.
    public static func canSubmit(
        draft: AbuseReportDraft,
        isConnected: Bool,
        supportsUserReport: Bool
    ) -> Bool {
        disabledReason(
            draft: draft,
            isConnected: isConnected,
            supportsUserReport: supportsUserReport
        ) == nil
    }

    /// Validates required form fields (category and non-empty summary).
    public static func validate(_ draft: AbuseReportDraft) -> Result<AbuseReportCategory, AbuseReportValidationError> {
        guard let category = draft.category else {
            return .failure(.missingCategory)
        }
        let trimmedSummary = draft.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSummary.isEmpty else {
            return .failure(.emptySummary)
        }
        return .success(category)
    }

    /// Builds a validated `AbuseReportSubmission` ready for `UserReport` dispatch.
    public static func buildSubmission(
        from draft: AbuseReportDraft,
        screenshotAssetId: UUID? = nil
    ) -> Result<AbuseReportSubmission, AbuseReportValidationError> {
        switch validate(draft) {
        case .failure(let error):
            return .failure(error)
        case .success(let category):
            let trimmedRegion = draft.regionName.trimmingCharacters(in: .whitespacesAndNewlines)
            let coordinates = draft.coordinates ?? AbuseReportCoordinates(
                x: Double(SlurlParser.defaultX),
                y: Double(SlurlParser.defaultY),
                z: Double(SlurlParser.defaultZ)
            )
            let slurl = AbuseReportSlurlFormatter.formatMapsSlurl(
                regionName: trimmedRegion,
                coordinates: coordinates
            )
            let trimmedSummary = clamp(
                draft.summary.trimmingCharacters(in: .whitespacesAndNewlines),
                maxLength: maxSummaryLength
            )
            let trimmedAbuser = draft.abuserName.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedObject = draft.objectName.trimmingCharacters(in: .whitespacesAndNewlines)
            let composedDetails = AbuseReportSlurlFormatter.composeDetails(
                userDetails: draft.details,
                slurl: slurl,
                abuserName: trimmedAbuser,
                objectName: trimmedObject,
                maxLength: maxDetailsLength
            )
            return .success(AbuseReportSubmission(
                category: category,
                abuserName: trimmedAbuser,
                abuserId: draft.parsedAbuserId,
                objectName: trimmedObject,
                objectId: draft.parsedObjectId,
                regionName: trimmedRegion,
                coordinates: coordinates,
                slurl: slurl,
                summary: trimmedSummary,
                details: composedDetails,
                screenshotAssetId: draft.includeScreenshot ? screenshotAssetId : nil
            ))
        }
    }
}
