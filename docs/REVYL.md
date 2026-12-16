# Revyl (cloud iOS Simulator)

Revyl runs iOS apps on cloud simulators, so it cannot install a device
archive (`.ipa`, `iphoneos` SDK). Its dashboard prompt about adding
`"ios": { "simulator": true }` to `eas.json` is the Expo/EAS spelling of
that requirement. **Linkpoint-Apple is native Swift/Xcode, not Expo** —
there is no `eas.json`, no EAS project, and adding one would not produce
a build. For Xcode/Swift, Revyl asks for a simulator-slice `.app`:
built against the `iphonesimulator` SDK, containing `arm64` simulator
code, Debug configuration preferred.

That artifact already exists in this repo's pipeline:
`scripts/package-appetize.sh` builds Linkpoint Debug / `iphonesimulator`
/ `ARCHS=arm64` and zips the single `Linkpoint.app` at the top level of
`build-appetize/Linkpoint.appetize.zip`. The Appetize GitHub Actions
workflow (`.github/workflows/appetize.yml`) runs the same script on a
macOS runner and uploads the zip as the `linkpoint-appetize` artifact.
The same zip is what Revyl accepts.

## Two ways to get a build into Revyl

### 1. Upload the CI simulator zip (no Revyl CLI needed)

1. Open the latest successful **Appetize package** workflow run on
   `main` and download the `linkpoint-appetize` artifact.
2. Unzip the artifact download to get `Linkpoint.appetize.zip`
   (do not unzip that inner zip — Revyl wants the zipped `.app`).
3. In Revyl, upload `Linkpoint.appetize.zip` as a new iOS build for
   the app, then refresh. The "No compatible iOS build yet" state
   clears once a simulator build is registered.

Note: rapid merges to `main` supersede queued Appetize runs (one
pending run per branch), so check the run's head SHA against current
`main` before treating its zip as current.

### 2. Build on Revyl's runners from source

`.revyl/config.yaml` defines `preview` and `development` iOS recipes
that run the same packaging script on Revyl's cloud macOS runners,
bound to the Revyl app **Linkpoint-Apple ios**
(`23c91468-9949-4ed4-8d73-130cb4fde8b8`). Proof of Changes is enabled
on the `preview` profile, so pull requests get a simulator build and
a verdict comment once the config is published (`revyl config push`)
with the Revyl GitHub App connected to this repository.

```sh
revyl auth login
revyl config validate
revyl build --build-profile preview --platform ios --remote --json
```

Sign-in: Linkpoint opens on the Second Life / OpenSim grid login and
has no test-account or auth-bypass handler, so proof runs start
signed out until one is added.

Never commit a Revyl API key; use `revyl auth login` or an
`REVYL_API_KEY` environment variable / encrypted build secret.

## Caveats

- The packaging script builds unsigned (`CODE_SIGNING_ALLOWED=NO`),
  matching Appetize. Revyl installs unsigned simulator apps, but an
  unsigned `.app` has no entitlements, so Keychain calls can fail with
  `-34018`. If a Revyl session hits that, switch the recipe to an
  ad-hoc signature (`CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES`)
  instead of reusing the Appetize script as-is.
- The first remote build (Dec 16, 2026) proved the recipe and runner
  JDK, and surfaced pre-existing Swift compile errors on `main` that
  queued/cancelled Appetize CI runs had not caught.
