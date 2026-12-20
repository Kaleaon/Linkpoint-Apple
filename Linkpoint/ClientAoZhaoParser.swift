import Foundation

// MARK: - ZHAO II Notecard Parser & Folder Resolver

/// Parsed result of a ZHAO II AO configuration notecard before inventory
/// lookup. Maps recognized tokens into Linkpoint's 24 `ClientAoSlot` cases
/// and records unsupported tokens so imports never block on
/// tokens outside the byte-compatible `ClientAoCodec` format.
struct ClientAoZhaoParseResult: Equatable {
    /// Deduplicated animation names per supported `ClientAoSlot`, preserving
    /// first-seen order.
    let slotAnimations: [ClientAoSlot: [String]]
    /// Unsupported ZHAO token names encountered in the notecard, deduplicated
    /// case-insensitively in first-seen order.
    let unsupportedTokens: [String]
}

/// Resolution result after matching parsed ZHAO II animation names against
/// animation items (including `AT_LINK` links) in the notecard's parent folder.
struct ClientAoZhaoImportResult: Equatable {
    /// Resolved `ClientAoAnimEntry` arrays ready for `ClientAoStore.importSet`.
    let slots: [ClientAoSlot: [ClientAoAnimEntry]]
    /// Total number of unique animation entries resolved across all slots.
    let importedAnimationCount: Int
    /// Number of distinct `ClientAoSlot` buckets populated.
    let populatedSlotCount: Int
    /// Animation names referenced by supported tokens that could not be
    /// resolved in the notecard's folder, deduplicated in first-seen order.
    let missingAnimations: [String]
    /// Unsupported ZHAO tokens skipped during parsing.
    let unsupportedTokens: [String]

    /// Concise resident-facing summary of the import outcome.
    func summaryMessage(setName: String) -> String {
        var parts: [String] = []
        let animWord = importedAnimationCount == 1 ? "animation" : "animations"
        let slotWord = populatedSlotCount == 1 ? "slot" : "slots"
        parts.append("Imported \"\(setName)\": \(importedAnimationCount) \(animWord) across \(populatedSlotCount) \(slotWord)")
        if !missingAnimations.isEmpty {
            let missingWord = missingAnimations.count == 1 ? "missing animation" : "missing animations"
            parts.append("\(missingAnimations.count) \(missingWord)")
        }
        if !unsupportedTokens.isEmpty {
            let tokenWord = unsupportedTokens.count == 1 ? "unsupported token skipped" : "unsupported tokens skipped"
            parts.append("\(unsupportedTokens.count) \(tokenWord)")
        }
        return parts.joined(separator: " · ")
    }
}

/// Pure-Swift ZHAO II notecard parser and sibling-folder animation resolver.
///
/// Parses lines of the form:
///     [ Token ] anim1|anim2|anim3
///
/// Blank lines and `#` comment lines are ignored. Whitespace around tokens
/// and pipe-delimited animation names is trimmed. All 24
/// `ClientAoSlot` cases are populated; unsupported ZHAO tokens are
/// recorded in `unsupportedTokens` without blocking valid imports.
enum ClientAoZhaoParser {
    /// Canonical lowercase ZHAO II token-name mapping into Linkpoint's 24
    /// `ClientAoSlot` buckets.
    private static let tokenToSlot: [String: ClientAoSlot] = [
        "standing": .stand,
        "walking": .walk,
        "running": .run,
        "flying": .fly,
        "flying slow": .flySlow,
        "fly slow": .flySlow,
        "flyingslow": .flySlow,
        "hovering": .hover,
        "hovering up": .flyUp,
        "flying up": .flyUp,
        "hovering down": .flyDown,
        "flying down": .flyDown,
        "sitting": .sit,
        "sitting on ground": .groundSit,
        "ground sitting": .groundSit,
        "ground sit": .groundSit,
        "pre jumping": .preJump,
        "pre-jumping": .preJump,
        "prejumping": .preJump,
        "pre jump": .preJump,
        "pre-jump": .preJump,
        "jumping": .jump,
        "falling": .fall,
        "falling down": .fall,
        "fall": .fall,
        "landing": .land,
        "land": .land,
        "soft landing": .softLand,
        "soft land": .softLand,
        "softlanding": .softLand,
        "crouching": .crouch,
        "crouch walking": .crouchWalk,
        "crouch walk": .crouchWalk,
        "crouchwalking": .crouchWalk,
        "turning left": .turnLeft,
        "turning right": .turnRight,
        "floating": .swimIdle,
        "swimming idle": .swimIdle,
        "swim idle": .swimIdle,
        "swimming": .swimForward,
        "swimming forward": .swimForward,
        "swim forward": .swimForward,
        "swim": .swimForward,
        "swimming up": .swimUp,
        "swim up": .swimUp,
        "swimming down": .swimDown,
        "swim down": .swimDown,
        "typing": .typing,
    ]

    /// Normalizes a ZHAO token name (trimming and collapsing internal
    /// whitespace) and maps it to a supported `ClientAoSlot`, or `nil` when
    /// unsupported.
    static func slot(forToken rawToken: String) -> ClientAoSlot? {
        let normalized = normalizeToken(rawToken)
        guard !normalized.isEmpty else { return nil }
        return tokenToSlot[normalized]
    }

    /// Derives a clean set name from a picked notecard's inventory name.
    static func defaultSetName(forNotecardName rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Imported ZHAO AO" : trimmed
    }

    /// Parses raw ZHAO II notecard body text into supported slot animation
    /// lists and skipped unsupported tokens.
    static func parse(_ text: String) -> ClientAoZhaoParseResult {
        var slotAnimations: [ClientAoSlot: [String]] = [:]
        var seenBySlot: [ClientAoSlot: Set<String>] = [:]
        var unsupportedTokens: [String] = []
        var seenUnsupported = Set<String>()

        let normalizedText = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        for rawLine in normalizedText.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard line.hasPrefix("["), let closingIdx = line.firstIndex(of: "]") else {
                continue
            }

            let tokenStart = line.index(after: line.startIndex)
            let rawToken = String(line[tokenStart ..< closingIdx])
                .trimmingCharacters(in: .whitespaces)
            guard !rawToken.isEmpty else { continue }

            guard let slot = slot(forToken: rawToken) else {
                let normalizedKey = normalizeToken(rawToken)
                if seenUnsupported.insert(normalizedKey).inserted {
                    unsupportedTokens.append(rawToken)
                }
                continue
            }

            let payloadStart = line.index(after: closingIdx)
            let payload = String(line[payloadStart...])
                .trimmingCharacters(in: .whitespaces)
            guard !payload.isEmpty else { continue }

            var names = slotAnimations[slot] ?? []
            var seen = seenBySlot[slot] ?? []
            for segment in payload.split(separator: "|", omittingEmptySubsequences: false) {
                let animName = segment.trimmingCharacters(in: .whitespaces)
                guard !animName.isEmpty else { continue }
                if seen.insert(animName).inserted {
                    names.append(animName)
                }
            }
            if !names.isEmpty {
                slotAnimations[slot] = names
                seenBySlot[slot] = seen
            }
        }

        return ClientAoZhaoParseResult(
            slotAnimations: slotAnimations,
            unsupportedTokens: unsupportedTokens
        )
    }

    /// Resolves parsed animation names against animation items (including
    /// `AT_LINK` links) located directly inside `folderId`.
    static func resolve(
        _ parsed: ClientAoZhaoParseResult,
        in snapshot: InventorySnapshot,
        folderId: UUID
    ) -> ClientAoZhaoImportResult {
        let folderItems = snapshot.items[folderId] ?? []
        var exactLookup: [String: (itemId: UUID, assetId: UUID)] = [:]
        var caseInsensitiveLookup: [String: (itemId: UUID, assetId: UUID)] = [:]

        for item in folderItems {
            let resolved = snapshot.resolveLinkedItem(item)
            guard resolved.assetType == InventoryAssetPickerLogic.assetAnimation,
                  let assetId = InventoryAssetPickerLogic.resolveAssetId(in: snapshot, item: item) else {
                continue
            }
            let target = (itemId: resolved.id, assetId: assetId)
            let itemKey = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !itemKey.isEmpty {
                if exactLookup[itemKey] == nil {
                    exactLookup[itemKey] = target
                }
                let lower = itemKey.lowercased()
                if caseInsensitiveLookup[lower] == nil {
                    caseInsensitiveLookup[lower] = target
                }
            }
            let resolvedKey = resolved.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !resolvedKey.isEmpty {
                if exactLookup[resolvedKey] == nil {
                    exactLookup[resolvedKey] = target
                }
                let lower = resolvedKey.lowercased()
                if caseInsensitiveLookup[lower] == nil {
                    caseInsensitiveLookup[lower] = target
                }
            }
        }

        var resolvedSlots: [ClientAoSlot: [ClientAoAnimEntry]] = [:]
        var importedCount = 0
        var missingAnimations: [String] = []
        var seenMissing = Set<String>()

        for slot in ClientAoSlot.allCases {
            guard let animNames = parsed.slotAnimations[slot], !animNames.isEmpty else {
                continue
            }
            var entries: [ClientAoAnimEntry] = []
            var seenAssetIds = Set<UUID>()

            for animName in animNames {
                let match = exactLookup[animName] ?? caseInsensitiveLookup[animName.lowercased()]
                if let match {
                    if seenAssetIds.insert(match.assetId).inserted {
                        entries.append(
                            ClientAoAnimEntry(
                                itemId: match.itemId,
                                assetId: match.assetId,
                                name: animName
                            )
                        )
                        importedCount += 1
                    }
                } else if seenMissing.insert(animName).inserted {
                    missingAnimations.append(animName)
                }
            }

            if !entries.isEmpty {
                resolvedSlots[slot] = entries
            }
        }

        return ClientAoZhaoImportResult(
            slots: resolvedSlots,
            importedAnimationCount: importedCount,
            populatedSlotCount: resolvedSlots.count,
            missingAnimations: missingAnimations,
            unsupportedTokens: parsed.unsupportedTokens
        )
    }

    private static func normalizeToken(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace })
            .map { $0.lowercased() }
            .joined(separator: " ")
    }
}
