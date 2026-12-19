# Session 1596 — ParcelInfo body split, classified id, media matcher

CI on d7c973d4 (s1595): guardrails and ShellCheck SUCCESS,
Swift Lint FAILURE pre-existing, visionOS unknown-platform
infra, device and simulator still running at audit. macOS
compiled past hostLifecycle and the chat drop host, then
narrowed to three errors: LinkpointBaseGateways:330
ClassifiedDetail has no member id, ParcelInfoView:176
compiler unable to type-check body in reasonable time, and
ParcelInfoView:964 SharedMediaDomainMatcher.matches called
with host: String where url: URL is expected. 05e026e9
simulator finished 4648 tests / 0 failures, then failed the
app build on the hostLifecycle error s1595 addressed.

Fixes:

- LinkpointBaseGateways: the classified detail carries no
  id of its own; the result id is the classifiedId that was
  requested.
- ParcelInfoView: body is AnyView(parcelBodyStage2);
  stage1 is the List with form surface, toolbar, onAppear,
  onChange and interactive-dismiss modifiers; stage2 wraps
  stage1 in AnyView and carries the sheets, confirmation
  dialogs and sheet chrome. List content split into
  parcelListContent (banner, edit-draft notices, main
  content, administration, status) and parcelMainContent,
  whose five parcel sections are now typed builder
  functions (identity, access, covenant, media, flags)
  taking the parcel snapshot. Section order, modifiers and
  closures unchanged.
- ParcelInfoView media open: blocked-domain check now
  calls SharedMediaDomainMatcher.matches(url:pattern:)
  with the validated URL (host still used for the blocked
  message and verifiedHost).

Verify: swift_balance ([], 0) x2 via vectors.py import, no
trailing whitespace. UNVERIFIED-ON-APPLE (no Xcode here;
device/macOS/simulator CI is the proof).

Next: CI verdicts on this commit (device/macOS/simulator
compile past ParcelInfo + classified + matcher? next layer
or green; visionOS infra; Swift Lint debt); land the c785
MCP clipboard l10n stage if the mirror leg has not; L10n
intercardinal; @shownames audit; PiP sample-buffer;
on-device.
