# 0020. Build, bundle and DMG

- Status: Accepted
- Date: 2026-12-08

## Context

`.config/mise/tasks/build` builds the `.app` from SwiftPM output; `.config/mise/tasks/dmg` and `Resources/DMG/dmgbuild-settings.py` package it the way releases do.

## Decisions

### `.github/workflows/release.yml`

- The release checkout uses `fetch-depth: 0` because `.config/mise/tasks/build` derives CFBundleVersion from the commit count.
- `Build and sign` in `.github/workflows/release.yml` passes VERSION without the prerelease suffix, since CFBundleShortVersionString must be X.Y.Z; the suffix lives only on the tag.
- `.github/workflows/release.yml` installs uv because `.config/mise/tasks/dmg` runs dmgbuild via uvx.
- `Create disk image` in `.github/workflows/release.yml` builds from the stapled app and signs, notarizes and staples the image so it opens without warnings; it is `continue-on-error` so a DMG failure never blocks the zip and appcast, and tags predating the disk image release without one.
- `.github/workflows/release.yml` runs the task files by path, not `mise run`: the release job has no mise, and the dmg task's `build` dependency would rebuild the notarized app. It falls back to `scripts/bundle.sh`, `make-dmg.sh` and `notarize.sh` when rebuilding a tag from before the tasks moved into `.config/mise/tasks/`.
- `Create disk image` in `.github/workflows/release.yml` mounts the DMG to check no .p12/.p8 shipped and that the app inside still passes codesign and stapler validation.

### `Package.swift`

- KeyboardShortcuts is vendored under Vendor/ and minimally patched so the package builds with the Command Line Tools alone (see Vendor/README.md).
- Sparkle is used as a prebuilt binary framework so no Xcode is needed; `.config/mise/tasks/build` embeds and re-signs it.
- The SorlCore target in Package.swift stays pure Swift with no AppKit so it can be unit-tested; it imports CloudKit only for record mapping (SyncRecords.swift, ShortcutSync.swift) and makes no network calls.

### `Sources/Sorl/Views/SettingsView.swift`

- SettingsView.versionLabel shows CFBundleVersion, which .config/mise/tasks/build sets to the git commit count, so two builds of the same version can be told apart.

### `.config/mise/tasks/`

- The task files never `cd`: mise runs every task from the repo root, and CI and release call them from there too.

### `.config/mise/tasks/build`

- `.config/mise/tasks/build` builds and assembles the .app with SwiftPM and the Command Line Tools only (no Xcode), signing ad-hoc by default or with a dev/Developer ID identity when SORL_SIGN_IDENTITY and SORL_PROFILE are set.
- `.config/mise/tasks/build` builds a universal binary when ARCHS="arm64 x86_64" (as releases do) and only the host arch otherwise.
- `.config/mise/tasks/build` builds only the Sorl product because the SorlSelfTest target relies on -enable-testing, which is debug-only and breaks a release build.
- `.config/mise/tasks/build` drops `.metadata_never_index` in build/ so Spotlight doesn't index the throwaway build copy as a second Sorl app alongside /Applications.
- `.config/mise/tasks/build` adds `@executable_path/../Frameworks` as an rpath because SwiftPM only adds @loader_path, and Sparkle lives in Contents/Frameworks.
- `.config/mise/tasks/build` rewrites the binary's build version with vtool to the real SDK because some SwiftPM builds record 15.0 as the linked SDK, and AppKit keys Liquid Glass control styles on it, giving the old look on macOS 26.
- `.config/mise/tasks/build` copies SwiftPM resource bundles (KeyboardShortcuts' strings) into Contents/Resources because Bundle.module looks there.
- `.config/mise/tasks/build` deletes Sparkle's XPCServices since they only serve sandboxed apps and Sorl is not sandboxed (it runs yt-dlp).
- `.config/mise/tasks/build` runs lsregister on the built app so Launch Services picks up a changed Info.plist and the sorl:// URL scheme.

### `Resources/DMG/dmgbuild-settings.py`

- `Resources/DMG/dmgbuild-settings.py` receives `app` and `background` via dmgbuild -D defines from the dmg task; icon positions are icon centres in the 640x400 window, aligned with the background's arrow.
- `Resources/DMG/dmgbuild-settings.py` uses ULFO (LZFSE) because it is smaller than UDZO and its macOS 10.11 requirement is far below Sorl's macOS 15.

### `.config/mise/tasks/doctor`

- `.config/mise/tasks/doctor` is a read-only environment check and must never install or change anything.

### `.config/mise/tasks/dmg`

- `.config/mise/tasks/dmg` uses dmgbuild because it writes the Finder layout itself instead of scripting Finder, so it works on headless CI runners; it signs only when SORL_SIGN_IDENTITY is set. Its `#MISE env={SORL_SIGN_IDENTITY=""}` header clears that under `mise run dmg`, so a local image is unsigned; release runs the file directly and keeps its identity.
- `.config/mise/tasks/dmg` pins dmgbuild and its dependencies exactly because it runs in the release job next to the unlocked signing keychain; bump only on purpose.
- `.config/mise/tasks/dmg` combines background.png and @2x into one TIFF so Finder draws the sharp one on Retina displays.

## Consequences

Bundle layout changes must keep signing, the icon and the Info.plist keys working; check with `mise run install`.
