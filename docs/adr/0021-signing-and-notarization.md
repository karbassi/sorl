# 0021. Signing and notarization

- Status: Accepted
- Date: 2026-12-08

## Context

Releases are Developer ID signed, notarized and stapled; dev builds are ad-hoc or dev-signed.

## Decisions

### `.github/workflows/release.yml`

- The signing secrets declared under `workflow_call` in `.github/workflows/release.yml` exist only so actionlint knows the names; the real values come from the `release` environment on the build job, which takes precedence.
- The build job in `.github/workflows/release.yml` uses the `release` environment, the only place signing and notary secrets live, with deployments limited to main and v* tags.
- The `Set up signing` step in `.github/workflows/release.yml` keeps secrets in its own env, decodes them only into $RUNNER_TEMP, and never echoes them.
- `Set up signing` in `.github/workflows/release.yml` imports Apple's public DeveloperIDG2CA intermediate so the Developer ID chain builds on the runner.
- `Set up signing` in `.github/workflows/release.yml` extracts only the SHA-1 from `security find-identity` and never prints the full output.
- `Build and sign` in `.github/workflows/release.yml` only accepts tags matching vX.Y.Z[-suffix] because `.config/mise/tasks/build` substitutes the version into Info.plist with sed.
- In `.github/workflows/release.yml` Notarize runs before `Create release`, so a failed notarization never publishes a release.
- The Notarize step in `.github/workflows/release.yml` re-zips after stapling so the released Sorl.zip carries the stapled app, using the same ditto invocation as `Create zip`.
- The `spctl` assessment of the app in `.github/workflows/release.yml` is informational only (`|| true`) because CI runners may have Gatekeeper off.
- The `spctl` assessment of the DMG in `.github/workflows/release.yml` is informational only because CI runners may have Gatekeeper off.
- `Write appcast` in `.github/workflows/release.yml` signs both the stapled zip and appcast.xml with the Sparkle EdDSA key matching Info.plist's SUPublicEDKey, so the in-app updater refuses a tampered download or feed.
- `sign()` in `.github/workflows/release.yml` feeds the Sparkle private key on stdin so it never appears in process arguments.
- `Write appcast` signs appcast.xml itself (embedding the signature) because the app sets SURequireSignedFeed.
- `Clean up signing` in `.github/workflows/release.yml` uses literal $RUNNER_TEMP paths because shell variables like $KC from the setup step don't survive between steps.

### `.config/mise/tasks/build`

- `sign_sparkle` in `.config/mise/tasks/build` re-signs Sparkle's helpers then the framework with the app's identity, because Sparkle ships signed by its own team and hardened-runtime library validation would refuse to load it.
- `.config/mise/tasks/build` signs only after Info.plist and all resources are in place, because the signature seals Info.plist.
- `.config/mise/tasks/build` signs the app without `--deep` because Sparkle is signed separately and KeyboardShortcuts' resource bundle has no code.

### `.config/mise/tasks/notarize`

- `.config/mise/tasks/notarize` submits one file to Apple's notary service, exits non-zero unless Accepted and prints the notary log on failure; its NOTARY_* credentials are never printed.
- `.config/mise/tasks/notarize` appends `|| true` to `notarytool submit` because under `set -e` a non-zero exit would skip fetching and printing the notary log.

## Consequences

Signing changes can only be fully verified by a real release run.
