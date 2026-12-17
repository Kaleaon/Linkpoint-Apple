# Session 1425 (iOS)

G-695-1 first host slice: the c695 conversation announcer
lifecycle is now bound to the visible local transcript.

- ChatAnnouncementCoalescer.reset(): stop semantics — the
  pending burst dies with the visible conversation and the
  next ingest re-baselines scrollback silently.
- LocalChatTranscriptView owns a
  ConversationAnnouncerLifecycle. onAppear selects the
  local identity: start/replace resets the coalescer
  before the baseline ingest, keep preserves a pending
  burst across re-renders. onDisappear ends the announcer
  (sessionEnded) and resets, so a burst queued in Local
  chat is never announced after switching to Messages or
  Groups. Previously onDisappear cancelled only the timer
  task, leaving pending entries to flush with the next
  new line after returning.
- Two XCTest vectors appended to the c695 test file
  (reset drops pending + re-baselines; local host
  start/keep/stop/start sequence).

CI at session start: fa3a7a56 Swift Lint & Format and
Lint queued, Appetize pending; 78a08dac both lints
success, Appetize queued — which ddf59f1c Appetize
layers persist is still owed on those finals.

Catch-up G-695-1 remainder: IM/group transcript hosts
(MessagesView/GroupChatView identities), announceInitial:
false on placeholder status surfaces. UNVERIFIED-ON-APPLE.
