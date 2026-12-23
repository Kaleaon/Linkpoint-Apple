# Session 1849 (iOS): HTTPS-only registry, GitHub update domains

Android delta since 08fec5bb: ahead 125 to f96e41e5,
mostly the Stitch merge train. Taken: ff40c49b
"Remove OSgrid and Kitely from hardcoded HTTPS-only
overrides" -- CoilImageHttpGuard.HTTPS_ONLY_DOMAINS
and the network-security config now deny cleartext
only to Linden Lab domains (lindenlab.com,
secondlife.com, secondlife.io, secondlifegrid.net)
plus github.com, api.github.com and
githubusercontent.com; OSgrid/Kitely OpenSim regions
may serve cleartext caps/tiles, so they follow the
scoped/public rules instead of a hardcoded denial.
Parcel/shared-media cleartext to http://osgrid.org
and http://kitely.com moved from blocked to allowed
in Android's vectors; Second Life and GitHub stayed
blocked.

iOS audit: TrustedGridDomains was already
Linden-Lab-only and the ATS exception set is empty,
so OSgrid/Kitely were never hardcoded here. The gap
was the other half: isParcelMediaUrlAllowed denied
cleartext only to trusted grid hosts, so parcel
media over http://github.com (and subdomains /
githubusercontent.com) was allowed.

Landed: HttpsOnlyDomains registry in
EndpointSecurityPolicy.swift (updateDomains =
github.com, api.github.com, githubusercontent.com;
isHttpsOnlyHost = TrustedGridDomains check or the
GitHub suffixes under the same host hardening --
trim, case fold, trailing-dot strip, bracket /
control / underscore / non-ASCII fail-closed, exact
or dot-suffix match so github.com.evil.example and
notgithub.com do not match), parcel-media cleartext
denial widened to it, and XCTest vectors: GitHub
hosts denied over http and allowed over https,
OSgrid/Kitely and lookalike hosts allowed over
http. No ATS widening, no new surface.

CI e6528160 and 7ab212cb: all three workflows
completed/failure (standing). UNVERIFIED-ON-APPLE
(no Xcode here); CI pending. Mirror out: macOS
HTTPS-only registry + parcel-media denial owed at
the mac gate, in macOS parameters. Still owed:
inventory undo intake, Menu close hosts, deselect
verb+signal (base first), scene adapter hooks,
hop-tour, on-device.
