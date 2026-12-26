# Mirror cycle 1075 (iOS leg)

Android 9472e7e8..31231b3d is a 633-commit
merge train; no single bounded iOS contract
was taken from it. Instead this cycle advances
the queued c1074 follow-up: compressed-rail
host wiring. Apple head at leg start was
66cb7079 (s1969, one past the brief's
183f155f c1074 land).

Android derives compression in
computeFitRailMetrics: compressionPass 0
while total rail content height fits the
available height (and for unspecified /
non-finite available height), pass >= 1 once
total exceeds available. Landed that trigger
as CompressedRailItemLayoutPolicy.isCompressed
(garbage resolves uncompressed) and wired
both iOS railItem hosts -- M3ExpressiveShellView
and DefaultTabShellView (the fallback for 13
non-design-pack NavChrome values) -- through
it: each rail column measures its height with
GeometryReader (single window, safe-area
bounded, touch), and its items now take icon
size (20 / 18 compressed), vertical spacing
(4 / 0), centered full-width label with the
2-line cap, and compressed horizontal padding
2 from the c1074 policy. Uncompressed
horizontal padding keeps each shell's own
value (8 M3, 6 default).

Flagged, not faked: this is the trigger only,
not Android's four-pass height solver -- item
heights are not solved, shrunk, or scrolled
on iOS yet, so a rail shorter than the
compressed items still overflows; the M3
64pt item budget is an estimate from its
chrome (icon + label + padding), not a
measured height; two-line labels can grow an
item past that budget; and the other
design-pack shells' inline rail/tab columns
do not consult the policy yet.
UNVERIFIED-ON-APPLE (no Xcode here).
