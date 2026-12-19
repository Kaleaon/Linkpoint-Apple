import Foundation

/// Mirror cycle 776 (iOS), staged c766: Android c719f72a localizes
/// People-screen resident fallbacks (PeopleScreens.kt) —
/// social_people_resident_fallback "Resident",
/// social_people_a_resident_fallback "A resident" (RLVa hide-names).
/// iOS already had shell.chat.resident_fallback with the same
/// translations and a localized remove-friend/add-friend toggle;
/// the gaps were FriendsScreenView hardcoding "Resident" and no
/// a-resident key. iOS parameters: pure policy, host row supplies
/// localized strings (touch list, VoiceOver reads the same label);
/// no macOS window/menu state. UNVERIFIED-ON-APPLE.
enum PeopleResidentFallbackPolicy {
    /// Display name for a People row: the resident's own name when
    /// present, the localized resident fallback when empty/blank,
    /// and the localized indefinite fallback when names are hidden
    /// (RLVa @shownames off — Android hideNames branch). A hidden
    /// name never leaks through the fallback path. Whitespace trim
    /// is an iOS-side hardening; Android checks null only.
    static func displayName(
        _ name: String?,
        hideNames: Bool,
        residentFallback: String,
        aResidentFallback: String
    ) -> String {
        if hideNames { return aResidentFallback }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? residentFallback : trimmed
    }
}
