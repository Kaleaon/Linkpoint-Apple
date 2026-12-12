// Linkpoint for iOS — version / release-metadata integrity
// (mirror cycle 452, STAGED behind s896; do not push).
//
// Audit 2026-12-11, local ~/workspace/linkpoint-apple (remote
// Kaleaon/Linkpoint-Apple head 22510a82 per coordinator):
//  * README.md:3 dynamic latest-release badge; README.md:13
//    "Current release: No release published yet" — no hard
//    version claim, consistent with no published release.
//  * Linkpoint/Info.plist:19-22 LITERALS: CFBundleVersion
//    "2.0.0", CFBundleShortVersionString "2.0.0".
//  * Linkpoint/Linkpoint.xcodeproj/project.pbxproj: six
//    XCBuildConfigurations (app Debug/Release, project
//    Debug/Release, tests Debug/Release), every one
// MARK: TING_VERSION = 2.0.0 and

//    CURRENT_PROJECT_VERSION = 1 (lines 909/917, 946/954,
//    982/1003, 1033/1047, 1064/1080, 1099/1115).
//  * No project.yml / project.yaml anywhere in the tree.
//  * App target GENERATE_INFOPLIST_FILE = NO (pbxproj 913,
//    950), INFOPLIST_FILE = Info.plist — so the plist literals
//    are what ships; MARKETING_VERSION never reaches the
//    bundle. Test target GENERATE_INFOPLIST_FILE = YES
//    (1073, 1108), so tests bundle 2.0.0 / 1 while the app
//    bundles 2.0.0 / 2.0.0: build numbers disagree.
//  * AppUpdateInfo.swift:14-16 claims the plist value comes
//    "from the project MARKETING_VERSION" — false today;
//    its build fallback is "1" (line 165), matching
//    CURRENT_PROJECT_VERSION, not the shipped plist.
//    Diagnostics.swift:434 / AppUpdateInfo.swift:158 fall
//    back to "2.0.0", matching MARKETING_VERSION.
//    DiagnosticsAndShellTests.swift:755 pins shipped short
//    version "2.0.0" (still true after the patch below).
//
// Canonical source (this policy): pbxproj MARKETING_VERSION
// is the marketing version, CURRENT_PROJECT_VERSION is the
// build number; Info.plist must reference them as
// $(MARKETING_VERSION) / $(CURRENT_PROJECT_VERSION), never
// literals, so one edit moves every surface. Bounded patch
// in LANDING-NOTE.md. iOS parameters only (Swift+SwiftUI,
// Filament Metal, iosArm64/iosSimulatorArm64, touch,
// single-window, safe areas); no macOS settings copied.
// No Xcode here — Apple proof pending, UNVERIFIED-ON-APPLE,
// honestly unwired until landing.

public enum VersionMetadataIntegrityPolicy {
    public static let canonicalMarketingVersion = "2.0.0"
    public static let canonicalBuildNumber = "1"
    public static let shortVersionPlistValue =
        "$(MARKETING_VERSION)"
    public static let buildPlistValue =
        "$(CURRENT_PROJECT_VERSION)"
    /// Fallbacks only (Diagnostics/AppUpdateInfo); never a
    /// substitute for the bundle values.
    public static let fallbackShortVersion = "2.0.0"
    public static let fallbackBuildNumber = "1"

    public enum Issue: String, Equatable {
        case plistShortVersionNotReference
        case plistBuildNotReference
        case marketingVersionDisagreement
        case buildNumberDisagreement
        case marketingVersionMalformed
        case buildNumberNotPositiveInteger
        case resolvedShortVersionMismatch
        case resolvedBuildMismatch
    }

    /// Dotted numeric, 2-4 components ("2.0.0"); no suffixes.
    public static func isWellFormedMarketingVersion(
        _ value: String
    ) -> Bool {
        let parts = value.split(separator: ".",
                                omittingEmptySubsequences: false)
        guard (2 ... 4).contains(parts.count) else { return false }
        return parts.allSatisfy {
            !$0.isEmpty && $0.allSatisfy { $0.isNumber }
        }
    }

    /// Build number: positive integer string ("1"), the
    /// CURRENT_PROJECT_VERSION form — never dotted.
    public static func isWellFormedBuildNumber(
        _ value: String
    ) -> Bool {
        guard !value.isEmpty,
              value.allSatisfy({ $0.isNumber }),
              let n = Int(value) else { return false }
        return n > 0
    }

    /// Validate the four surfaces. `plistShort`/`plistBuild`
    /// are the raw Info.plist strings; `marketingVersions` /
    /// `buildNumbers` are every pbxproj value across configs.
    public static func validate(
        plistShort: String,
        plistBuild: String,
        marketingVersions: [String],
        buildNumbers: [String]
    ) -> [Issue] {
        var issues: [Issue] = []
        if plistShort != shortVersionPlistValue {
            issues.append(.plistShortVersionNotReference)
        }
        if plistBuild != buildPlistValue {
            issues.append(.plistBuildNotReference)
        }
        let marketing = Set(marketingVersions)
        let builds = Set(buildNumbers)
        if marketing.count != 1 {
            issues.append(.marketingVersionDisagreement)
        }
        if builds.count != 1 {
            issues.append(.buildNumberDisagreement)
        }
        if let only = marketing.first, marketing.count == 1 {
            if !isWellFormedMarketingVersion(only) {
                issues.append(.marketingVersionMalformed)
            } else if plistShort == only
                || plistShort == shortVersionPlistValue {
                // Resolved short version equals canonical.
            } else if !plistShort.hasPrefix("$(") {
                issues.append(.resolvedShortVersionMismatch)
            }
        }
        if let only = builds.first, builds.count == 1 {
            if !isWellFormedBuildNumber(only) {
                issues.append(.buildNumberNotPositiveInteger)
            } else if plistBuild != only
                && plistBuild != buildPlistValue
                && !plistBuild.hasPrefix("$(") {
                issues.append(.resolvedBuildMismatch)
            }
        }
        return issues
    }

    /// Today's audited state must report exactly the two
    /// literal-plist defects plus the resolved build
    /// mismatch (2.0.0 shipped vs build 1 declared).
    public static var auditedIssues: [Issue] {
        validate(plistShort: "2.0.0", plistBuild: "2.0.0",
                 marketingVersions: Array(
                     repeating: canonicalMarketingVersion,
                     count: 6
                 ),
                 buildNumbers: Array(
                     repeating: canonicalBuildNumber, count: 6
                 ))
    }

    public static var patchedIssues: [Issue] {
        validate(plistShort: shortVersionPlistValue,
                 plistBuild: buildPlistValue,
                 marketingVersions: Array(
                     repeating: canonicalMarketingVersion,
                     count: 6
                 ),
                 buildNumbers: Array(
                     repeating: canonicalBuildNumber, count: 6
                 ))
    }
}
