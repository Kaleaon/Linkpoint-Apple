# Session 1735 (iOS) - Shared Media external guard

Android c7a4bbf1 ("Enforce Shared Media external
guard, HTTPS downgrade block, and cleartext policy
notice"), staged s1733 under the c893 lock and
landed here after c893 itself landed 444e73e4.
Android 02c81807..ae88ff91 was audited by the c894
macOS leg (fd64e022 per-entity Texture Refresh is
the genuine bounded contract, left to the c894 iOS
leg); head 3d86f924 at session start removes
file/line-count guardrails, no iOS contract.

Landed: SharedMediaExternalGuardPolicy appended to
EndpointSecurityPolicy.swift (canOpenExternalUrl =
not probe-blocked AND the landed parcel-media
scope, s1731 TrustedGridDomains denial included;
isHttpsToHttpDowngrade = case-insensitive
https->http, top-level only), both Android vector
sets as XCTest (13 refused external URLs, 9
downgrade cases). Wired, not just seamed:
validatedExternalUrl now also requires
canOpenExternalUrl with the sheet's blockedReason
as the probe-blocked signal, so a guard-blocked
target cannot be handed to Safari/the external
browser; the WKNavigationDelegate coordinator
tracks its last allowed top-level URL and cancels
an https->http top-level navigation (including
new-window) with a blocked reason in the sheet.
The validator was already https-only outside
local-grid mode, so the downgrade check mainly
closes the allowsLocal path and names the refusal.
The c7a4bbf1 cleartext policy-notice strings x11
are NOT landed here; they belong with the
recovery-status surface. No new catalog keys, no
packet, no protocol invented.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
