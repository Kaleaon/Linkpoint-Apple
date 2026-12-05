# Mirror cycle 182 (iOS): README / workflow auto-update

**Target:** Android commits `c48e8edd` + `591704cf` (Kaleaon/Linkpoint-Android
main, head `591704cf`): README live shields.io badge + marker-wrapped
`Current release` block, and a publish.yml `update-readme` job that rewrites
the marker block to the just-published version (`[skip ci]`, 3 retries on
fresh main; README-only pushes paths-ignored, so no loop).

**iOS repo state at cycle start (verified, not assumed):**
- `GET /repos/Kaleaon/Linkpoint-Apple/releases` returned `[]` — **zero
  releases published**. The iOS repo ships via Appetize CI only; there is no
  release to name, so no version line was invented (honesty rule).
- README already carried an honest line: `**Current release:** none
  published yet · [Releases](...)` — no stale version existed to fix.
- `.github/workflows/` contains only `appetize.yml` (Appetize packaging +
  simulator tests). There is **no publish/release workflow** to attach an
  `update-readme` job to, and inventing a publish workflow for a repo with
  no releases would be fake parity. The job is documented below as
  pending-until-first-release.

**What landed this cycle (README only — no Swift, no workflow, no pbxproj):**
1. Live shields.io badge added at the top of the README:
   `[![Latest release](https://img.shields.io/github/v/release/Kaleaon/Linkpoint-Apple?label=latest%20release)](https://github.com/Kaleaon/Linkpoint-Apple/releases/latest)`
   — honest with zero releases (shields renders "no releases").
2. Marker block added around the existing honest line, so the future
   `update-readme` job has its anchor:
   `<!-- LATEST-RELEASE:START -->` /
   `**Current release:** No release published yet — see CI · [Releases](...)` /
   `<!-- LATEST-RELEASE:END -->`
   — the placeholder names no version that does not exist. Wording changed
   from "none published yet" to "No release published yet — see CI" to point
   readers at the Appetize CI artifacts, which are the only builds that
   exist today.
   Decision: markers added now (option a) rather than deferred, because the
   anchor costs nothing, keeps the README honest today, and lets the first
   release workflow land the job without a second README edit.

**Pending until the first iOS release — `update-readme` job pattern**
(translate of the Android publish.yml job; do NOT add until a real release
workflow exists):
```yaml
update-readme:
  needs: [build, release]   # names of the future release workflow's jobs
  permissions:
    contents: write
  steps:
    - uses: actions/checkout@v4
    - name: Update README current-release block
      env:
        TAG: ${{ needs.release.outputs.tag }}   # e.g. v0.1.0
      run: |
        python3 - <<'EOF'
        import re, os
        tag = os.environ["TAG"]
        block = (f"**Current release: [{tag}]"
                 f"(https://github.com/Kaleaon/Linkpoint-Apple/releases/tag/{tag})**"
                 f" · [Download the latest release]"
                 f"(https://github.com/Kaleaon/Linkpoint-Apple/releases/latest)"
                 f" · [All releases]"
                 f"(https://github.com/Kaleaon/Linkpoint-Apple/releases)")
        p = "README.md"
        s = open(p).read()
        s2 = re.sub(r"<!-- LATEST-RELEASE:START -->.*?<!-- LATEST-RELEASE:END -->",
                    f"<!-- LATEST-RELEASE:START -->\n{block}\n<!-- LATEST-RELEASE:END -->",
                    s, flags=re.S)
        assert s2 != s, "marker block not found"
        open(p, "w").write(s2)
        EOF
    - name: Commit README update
      run: |
        git config user.name "github-actions[bot]"
        git config user.email "github-actions[bot]@users.noreply.github.com"
        git add README.md
        git commit -m "docs: update current release to $TAG [skip ci]" || exit 0
        for i in 1 2 3; do
          git pull --rebase origin main && git push origin main && break || sleep 5
        done
```
Notes for the first-release author: the future release workflow must
paths-ignore README-only pushes (as Android's publish.yml does) so the
`[skip ci]` commit cannot loop; the job's `needs` must name the real
release job(s) once they exist.

**Verification:** README/badge/marker lines grep-pinned; no `.swift` file
touched (`git status` shows only `README.md` + this doc); no workflow file
edited (YAML parse check N/A — nothing edited); no `.pbxproj` in this repo
(SwiftPM only — `Package.swift`, nothing to touch). No Xcode compile here —
Apple proof pending. No live-socket tests; no localhost server opened.

**Cycle record:** mirror cycle 182 iOS leg. Remote head at push time
`8441a38503cee8f86e36051949b507a7cba93645` (local parent tree `963623d6`
== remote head tree). Session 672 (Apple loop, Appetize run-148/150 verdict
watch) was in flight and read-only w.r.t. the tree; the shared Apple
STATE.md was NOT edited this cycle per the leg brief — this doc is the
cycle record instead.
