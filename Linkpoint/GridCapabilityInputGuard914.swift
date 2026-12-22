// Mirror cycle 914 (iOS):
// generation/grid guard for GridCapability producer
// inputs.
//
// c913/s1759 landed the feed: SessionLifecycleStore
// holds gridSeedCapabilityUrl / gridOpenSimExtras /
// typed SimulatorFeatures and applyGridCapabilityInputs
// partial-applies them; resetForLogout clears via
// clearGridCapabilityInputs. What is missing is any
// staleness guard on the apply side. The producers
// (seed fetch, OpenSimExtras, SimulatorFeatures parse)
// are asynchronous session stages: a stage that started
// on grid A can complete after logout, or after a grid
// switch to B, and its late apply would repopulate the
// just-cleared inputs -- grid A's seed URL and feature
// flags leaking into grid B's GridCapabilityProfile
// (SLua target, server limits, PBR gate all read it).
//
// This policy is the single accept/drop decision. The
// producer captures a token when its stage starts; the
// store compares it at apply time against its current
// generation + grid key. Generation is store-owned and
// monotonic: it advances wherever
// clearGridCapabilityInputs runs (logout / grid switch)
// and is never reset, so a token from any earlier
// session can never match again. Grid key is compared
// as well, so a same-generation grid switch that forgot
// to clear still drops. iOS parameters: single window,
// one session store, no per-window tokens (macOS
// translation is its own chunk at the gate).
//
// Wiring (this cycle): the store owns
// gridInputGeneration, advanced in
// clearGridCapabilityInputs; producers capture
// gridCapabilityInputToken() at stage start and pass
// it to applyGridCapabilityInputs(token:...), which
// drops stale completions. Producer call sites stay
// owed on base seed/features exposure (s1759: base
// exposes only session.capabilities to iOS today);
// no base API is invented here.

struct GridCapabilityInputToken914: Equatable {
    let generation: Int
    let gridKey: String
}

enum GridCapabilityInputDecision914: Equatable {
    case accept
    case dropStaleGeneration
    case dropGridMismatch
}

enum GridCapabilityInputGuard914 {
    static func decide(
        captured: GridCapabilityInputToken914,
        currentGeneration: Int,
        currentGridKey: String
    ) -> GridCapabilityInputDecision914 {
        // Generation first: a token from before a clear
        // is stale even if the user logged back into
        // the same grid (same key, new session).
        guard captured.generation == currentGeneration
        else { return .dropStaleGeneration }
        guard captured.gridKey == currentGridKey
        else { return .dropGridMismatch }
        return .accept
    }

    /// Generation after a clear. Monotonic, never
    /// resets to zero, wraps only via &+ so a clear
    /// can never trap.
    static func generationAfterClear(
        _ generation: Int
    ) -> Int {
        generation &+ 1
    }
}
