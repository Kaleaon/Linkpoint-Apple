# Session 1607 — @shownames audit: group composer mention leak

CI audit first: head 21f015ba (session 1606) Lint workflows
SUCCESS, Swift Lint and Appetize still queued at audit time.
f673f8d0 finished device + simulator SUCCESS, guardrails
SUCCESS, macOS FAILURE with exactly the two InventoryView
errors session 1606 fixed (loadTexturePreview gate, itemRows
type-check), visionOS infra. No new compile layer was visible
yet, so this session ran the queued @shownames audit.

Audit: the iOS gate itself is sound — `canShowNames()` in
RlvaSharedFolderPolicy covers `@shownames` and
`@shownametags`, `RlvaUiGateDecision.hideNames` feeds chat,
group chat, messages, minimap, friends/people, and the
world-pick action policy, and `MentionCompletion.candidates`
returns empty while names are hidden (Android
NearbyChatNamePolicy.mentionCandidates parity). Local chat
(ChatScreenView) and IM (MessagesView) both pass
`hideResidentNames` into mention completion. The group/
conference composer in GroupSessionView did not: it called
`MentionCompletion.candidatesProvider` without the argument,
whose default is `false`, so typing "@" in a group session
listed the very resident names `@shownames=n` hides, even
though the same view already anonymised its transcript.

Fix: pass the view's existing `hideResidentNames` (derived
from the same RlvaUiGateDecision) into the group composer's
mention provider. One argument, no behaviour change while
names are shown. UNVERIFIED-ON-APPLE (no Xcode here;
CI/Appetize verdicts for 21f015ba and this commit owed).
