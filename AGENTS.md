# AGENTS.md — Linkpoint-Apple

Guidance for coding agents and contributors working in `Kaleaon/Linkpoint-Apple`.

## Local CI Parity

Mirror the checks executed by `.github/workflows/appetize.yml` locally before opening a pull request:

### 1. Pure-Swift Unit Tests (macOS & Linux)

```sh
swift test
```

### 2. Package for Appetize (macOS + Xcode 16+ + sibling `../linkpoint-base`)

```sh
sh scripts/package-appetize.sh ../linkpoint-base
```

This builds `Linkpoint.app` for the arm64 iOS Simulator (unsigned), writes:
- `build-appetize/Linkpoint.appetize.zip`
- `build-appetize/Linkpoint.appetize.zip.sha256` (using relative filename format `<sha256>  Linkpoint.appetize.zip`)

and automatically runs `scripts/verify-appetize-zip.sh`.

### 3. Verify an Appetize Zip and Companion Checksum (macOS & Linux)

```sh
sh scripts/verify-appetize-zip.sh build-appetize/Linkpoint.appetize.zip app.linkpoint.viewer
```

`scripts/verify-appetize-zip.sh`:
- Computes and prints the SHA-256 digest (`shasum -a 256` on macOS, `sha256sum` on Linux).
- Verifies the companion `<zip>.sha256` file when present beside the zip and exits with status `1` on mismatch or corruption.
- Validates the single top-level `.app` bundle, `Info.plist` keys, executable presence, and (on macOS via `otool`) Mach-O `LC_BUILD_VERSION` platform `7` (iOS Simulator).

### 4. Standalone Checksum & Provenance Verification

Verify a downloaded `linkpoint-appetize` artifact from the directory containing both `Linkpoint.appetize.zip` and `Linkpoint.appetize.zip.sha256`:

```sh
# macOS
shasum -a 256 -c Linkpoint.appetize.zip.sha256

# Linux
sha256sum -c Linkpoint.appetize.zip.sha256

# GitHub build provenance attestation (for main / workflow_dispatch artifacts)
gh attestation verify Linkpoint.appetize.zip --repo Kaleaon/Linkpoint-Apple
```

## Workflow Guardrails (`.github/workflows/appetize.yml`)

- Keep top-level workflow `permissions` at `contents: read` so the `package` job holds no write tokens on any trigger (including pull requests).
- Keep write/attestation permissions (`contents: read`, `id-token: write`, `attestations: write`) scoped exclusively to the `attest-and-publish` job.
- Preserve the `linkpoint-appetize` artifact name containing both `Linkpoint.appetize.zip` and `Linkpoint.appetize.zip.sha256`.
- Never reference `secrets.*` inside any job-level or step-level `if:` expression — GitHub Actions rejects the workflow at startup. Guard optional secrets inside the shell step instead.
- Do not commit generated artifacts (`build-appetize/`, `build-test/`, `*.appetize.zip`, `*.appetize.zip.sha256`, `Linkpoint/Frameworks/*.xcframework/`).
