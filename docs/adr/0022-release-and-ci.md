# 0022. Release automation and CI

- Status: Accepted
- Date: 2026-12-08

## Context

Every merged PR is released automatically (`auto-release.yml` → `release.yml`), the changelog page is rendered after each release, and CI builds, tests and launches the app on macOS 15 with a cached `.build`.

## Decisions

### `.github/scripts/auto-release.sh`

- `.github/scripts/auto-release.sh` pushes the changelog commit and the tag in one `git push --atomic`, restarts from the new main on any failed push, and drops CHANGELOG sections whose version has no tag. This exists because the v1.4.0 incident (2026-11-26): separate pushes left a section without a tag and the next run duplicated it.
- `release_notes()` in `.github/scripts/auto-release.sh` takes only the PR body's `## Release notes` section, stopping at the next heading or the Claude Code footer and dropping HTML comments and the template's empty placeholder bullet, so template boilerplate never reaches CHANGELOG.md or the in-app notes.
- `release_once` in `.github/scripts/auto-release.sh` collects PRs from main's `Merge pull request` commits and also adds the triggering EVENT_PR unless it is already behind the last tag, because a squash merge has no merge-commit subject to parse.
- The release commit in `.github/scripts/auto-release.sh` carries `[skip ci]` as a second guard: GITHUB_TOKEN pushes already start no workflow, but if the token is ever swapped for a PAT the commit still must not retrigger a release.
- After a failed `git push --atomic`, `.github/scripts/auto-release.sh` compares the remote tag object with its own; a match means the push actually landed despite the client error, so it reports success instead of retrying and double-releasing.

### `.github/scripts/changelog-page.py`

- `_bold()` in `.github/scripts/changelog-page.py` first bolds the whole fragment, and if that produces unbalanced tags (bold spanning a link boundary) it only bolds inside each plain-text run, so the generated HTML is always well-formed.

### `.github/workflows/auto-release.yml`

- `.github/workflows/auto-release.yml` triggers on push to main rather than `pull_request_target` (blocked on public repos by default) or `pull_request` (ref is refs/pull/N/merge, which the `release` environment won't deploy from); a push run has ref main, a writable token and only runs main's code. Its own GITHUB_TOKEN pushes never retrigger it.
- `.github/workflows/auto-release.yml` uses a non-cancelling `auto-release` concurrency group; since GitHub drops older pending runs, each run releases every PR since the last tag. The lock alone is insufficient because a checkout can predate a mid-run merge, so `auto-release.sh` restarts from the new main when its push is rejected.
- The `Find the merged PR` step in `.github/workflows/auto-release.yml` asks the API for the PR behind the pushed commit so squash merges (no merge-commit subject) are covered; with no PR it stays empty and the script releases whatever merges it finds.
- The `Changelog, commit and tag` step in `.github/workflows/auto-release.yml` runs `.github/scripts/auto-release.sh` from main's checkout, so no code from the PR ever executes with the write token.
- The `changelog-page` job in `.github/workflows/auto-release.yml` runs only after `release` succeeds and in its own job, so a page failure can never block a release; it needs only GITHUB_TOKEN, no secrets.

### `.github/workflows/changelog-page.yml`

- `.github/workflows/changelog-page.yml` is called from auto-release.yml instead of `on: push` because the changelog commit is pushed with GITHUB_TOKEN, which starts no workflow. It only reads main and writes gh-pages; failures turn the release run red since `continue-on-error` isn't allowed on a `uses:` job. gh-pages must allow pushes from github-actions[bot].
- `.github/workflows/changelog-page.yml` uses a non-cancelling `changelog-page` concurrency group so two renders never race to push the same page.
- The `render` job permissions in `.github/workflows/changelog-page.yml` must also be granted by the calling job in auto-release.yml, because a called workflow cannot raise permissions above its caller's.
- In `.github/workflows/changelog-page.yml` the main checkout uses `persist-credentials: false` because it is only read (converter and CHANGELOG.md); only the gh-pages checkout keeps credentials.
- In `.github/workflows/changelog-page.yml` the gh-pages checkout keeps its credentials because the `Render and push` step pushes from it.
- `.github/workflows/changelog-page.yml` explicitly POSTs a Pages build after pushing, because a push made with GITHUB_TOKEN may not start one.

### `.github/workflows/ci.yml`

- CI checkout in `.github/workflows/ci.yml` uses `fetch-depth: 0` because `.config/mise/tasks/restore-mtime` needs each file's last commit time, not just the tip's.
- `.github/workflows/ci.yml` runs `.config/mise/tasks/restore-mtime` because checkout stamps every file with the current time, which makes a restored `.build` recompile everything; commit times are stable across checkouts, so unchanged files match the cache.
- The build cache key in `.github/workflows/ci.yml` includes a toolchain hash (build products only fit their compiler) and a hash of sources plus ci.yml and the restore-mtime task, so a change to how the cache is built never exact-hits an old entry; restore-keys falls back to the newest entry and SwiftPM rebuilds the difference.
- The Build step in `.github/workflows/ci.yml` fails on any compiler warning outside `Vendor/`, since vendored code is not ours to fix.
- `.github/workflows/ci.yml` zips the app with `ditto` before upload so the Sequoia launch job gets the exact app with its executable bit and signature, which upload-artifact's own zip would lose.
- `.github/workflows/ci.yml` saves the build cache only on pushes to main, because PR runs can read main's caches but not each other's, so PR-saved caches (~90 MB each) only eat the repo's 10 GB limit.
- The `launch-on-sequoia` job in `.github/workflows/ci.yml` launches the built app on macOS 15 and drives it via its URL scheme, because the compiler catches 26-only APIs but not launch crashes or panel failures on the oldest supported macOS.

### `.github/workflows/release.yml`

- `.github/workflows/release.yml` runs on a hand-pushed vX.Y.Z tag, via workflow_call from auto-release.yml (a GITHUB_TOKEN-pushed tag starts no workflow), and by hand from the Actions tab to rebuild an existing tag.
- `.github/workflows/release.yml` sets `TAG` from `inputs.tag || github.ref_name` and every step reads it, because in a called workflow `github.ref_name` is the caller's ref (main).
- Third-party actions in `.github/workflows/release.yml` (setup-uv) are pinned by commit SHA with the human version noted alongside, for supply-chain safety in the job that holds signing secrets.
- The sparkle_version used for sign_update in `.github/workflows/release.yml` must match the Sparkle version pinned in Package.swift.
- `Write appcast` in `.github/workflows/release.yml` uses the tag's CHANGELOG.md section (written by auto-release.sh) for both the feed and the release page; a hand-pushed tag has no section and falls back to GitHub's generated notes.
- In `Write appcast`, `sign Sorl.zip` prints the `sparkle:edSignature="…" length="…"` attributes, which are spliced verbatim into the appcast enclosure element.
- `Create release` in `.github/workflows/release.yml` uploads with `--clobber` when the release exists, so a rerun (e.g. after a failed tap dispatch) replaces assets instead of failing.
- The homebrew-tap dispatch in `.github/workflows/release.yml` runs only for stable tags because the tap reads releases/latest (which skips prereleases); without the token the tap's daily auto-update still picks the release up.
- Third-party actions in `.github/workflows/release.yml` (repository-dispatch) are pinned by commit SHA with the version noted alongside.

### `Sources/Sorl/Support/Updater.swift`

- Updater uses Sparkle with appcast.xml attached to the latest GitHub release by release.yml; both updates and the feed are EdDSA-signed so a swapped download or feed is refused.
- Updater opts into Sparkle's gentle scheduled update reminders because Sorl lives in the menu bar and a scheduled check shouldn't steal focus; Settings shows the available update instead.

## Consequences

Workflow changes affect every release; test them on a branch with `workflow_dispatch` where possible.
