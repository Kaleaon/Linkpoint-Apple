import Foundation

// Mirror cycle 759 (iOS), landed cycle 760.
// Android 55f6db85 "Expire inbound IM typing indicators whose stop
// never arrives" (TypingPeerTracker, 20 s) parity, translated to iOS
// parameters: peer ids are the String ids NotificationCenterPolicy
// already tracks, state is a value type owned by the main-actor store
// (no lock needed; Android needed @Synchronized for its timer thread),
// and the existing iOS guards are preserved — null UUID never tracked,
// a group MESSAGE_FROM_AGENT does not clear a 1-to-1 typing peer.
// No macOS shell/settings copied.
//
// Wiring (SocialChatStore): TYPING_START calls noteStart and
// (re)arms one sleep-until-nextDeadline task, TYPING_STOP /
// non-group message call noteStop, login/disconnect/clear call
// clear(), and the task subtracts expireDue's result from
// typingPeers. iOS background suspension may delay the wake;
// expiry is by absolute deadline, so it lands on foreground.
public struct TypingPeerExpiryPolicy: Equatable, Sendable {
    public static let timeoutMs: Int64 = 20_000
    public static let nullUUIDString =
        "00000000-0000-0000-0000-000000000000"

    private var deadlines: [String: Int64] = [:]
    private let timeout: Int64

    public init(timeoutMs: Int64 = TypingPeerExpiryPolicy.timeoutMs) {
        self.timeout = timeoutMs
    }

    public var trackedPeers: Set<String> { Set(deadlines.keys) }
    public var nextDeadlineMs: Int64? { deadlines.values.min() }

    /// Records a typing start; returns the expiry deadline, or nil
    /// for the null UUID (never tracked). Repeat starts refresh.
    @discardableResult
    public mutating func noteStart(peer: String, nowMs: Int64) -> Int64? {
        guard peer != Self.nullUUIDString else { return nil }
        let deadline = nowMs + timeout
        deadlines[peer] = deadline
        return deadline
    }

    /// Forgets a peer (typing stop or delivered 1-to-1 message).
    public mutating func noteStop(peer: String) {
        deadlines.removeValue(forKey: peer)
    }

    /// Removes and returns every peer whose deadline is at or
    /// before nowMs (Android expireDue boundary, verbatim).
    @discardableResult
    public mutating func expireDue(nowMs: Int64) -> Set<String> {
        let due = Set(deadlines.filter { $0.value <= nowMs }.keys)
        for peer in due { deadlines.removeValue(forKey: peer) }
        return due
    }

    public mutating func clear() {
        deadlines.removeAll()
    }
}
