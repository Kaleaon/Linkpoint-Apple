// Linkpoint for iOS — build-manifest integrity (mirror cycle 450, STAGED).
// iOS translation of the macOS pbxproj duplicate-ID defect (fileRef ...12E
// shared by two Swift files): same invariant, iOS parameters —
// Linkpoint/Linkpoint.xcodeproj, iphoneos SDK, device family 1,2,
// iOS 17.0, touch/single-window. No macOS shell code/settings copied.
// Pure policy: no Xcode, no file IO; the audit feeds it parsed sets.

public struct BuildManifestAudit: Equatable {
    public var duplicateObjectIDs: [String] // defined more than once
    public var danglingReferences: [String] // referenced, never defined
    public var sourcesMissingFromProject: [String] // on disk, no fileRef
    public var referencedSourcesMissingOnDisk: [String]
    public var isClean: Bool {
        duplicateObjectIDs.isEmpty && danglingReferences.isEmpty
            && sourcesMissingFromProject.isEmpty
            && referencedSourcesMissingOnDisk.isEmpty
    }
}

public enum BuildManifestIntegrityPolicy {
    /// IDs in this project are 16 hex chars, prefix A1B2C3D4E5F6.
    public static func isWellFormedID(_ id: String) -> Bool {
        id.count == 16 && id.allSatisfy { $0.isHexDigit && !$0.isLowercase }
    }

    public static func audit(definedIDs: [String],
                             referencedIDs: Set<String>,
                             diskSwiftBasenames: Set<String>,
                             projectSwiftBasenames: Set<String>,
                             excludedBasenames: Set<String> = ["Package.swift"])
        -> BuildManifestAudit {
        var seen = Set<String>(), dups = Set<String>()
        for id in definedIDs where !seen.insert(id).inserted { dups.insert(id) }
        return BuildManifestAudit(
            duplicateObjectIDs: dups.sorted(),
            danglingReferences: referencedIDs.subtracting(seen).sorted(),
            sourcesMissingFromProject: diskSwiftBasenames
                .subtracting(projectSwiftBasenames)
                .subtracting(excludedBasenames).sorted(),
            referencedSourcesMissingOnDisk: projectSwiftBasenames
                .subtracting(diskSwiftBasenames).sorted()
        )
    }

    /// Next free suffix above the current maximum (cycle-450 audit:
    /// max 0x2B3, so the staged fix allocates 0x2B4...0x2BB).
    public static func nextFreeSuffix(definedIDs: [String]) -> Int {
        (definedIDs.compactMap { Int($0.suffix(4), radix: 16) }.max() ?? 0) + 1
    }
}
