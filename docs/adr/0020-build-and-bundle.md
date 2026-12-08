# 0020. Build, bundle and DMG

- Status: Accepted
- Date: 2026-12-08

## Context

`scripts/bundle.sh` builds the `.app` from SwiftPM output; `scripts/make-dmg.sh` and `dmg-settings.py` package it the way releases do.

## Decisions

### `.github/workflows/release.yml`

- The release checkout uses `fetch-depth: 0` because `scripts/bundle.sh` derives CFBundleVersion from the commit count.
- `Build and sign` in `.github/workflows/release.yml` passes VERSION without the prerelease suffix, since CFBundleShortVersionString must be X.Y.Z; the suffix lives only on the tag.
- `.github/workflows/release.yml` installs uv because `scripts/make-dmg.sh` runs dmgbuild via uvx.
- `Create disk image` in `.github/workflows/release.yml` builds from the stapled app and signs, notarizes and staples the image so it opens without warnings; it is `continue-on-error` so a DMG failure never blocks the zip and appcast, and tags predating make-dmg.sh release without one.
- `Create disk image` in `.github/workflows/release.yml` mounts the DMG to check no .p12/.p8 shipped and that the app inside still passes codesign and stapler validation.

### `Package.swift`

- KeyboardShortcuts is vendored under Vendor/ and minimally patched so the package builds with the Command Line Tools alone (see Vendor/README.md).
- Sparkle is used as a prebuilt binary framework so no Xcode is needed; `scripts/bundle.sh` embeds and re-signs it.
- The SorlCore target in Package.swift stays pure Swift with no AppKit so it can be unit-tested; it imports CloudKit only for record mapping (SyncRecords.swift, ShortcutSync.swift) and makes no network calls.

### `Sources/Sorl/Views/SettingsView.swift`

- SettingsView.versionLabel shows CFBundleVersion, which scripts/bundle.sh sets to the git commit count, so two builds of the same version can be told apart.

### `scripts/bundle.sh`

- `scripts/bundle.sh` builds and assembles the .app with SwiftPM and the Command Line Tools only (no Xcode), signing ad-hoc by default or with a dev/Developer ID identity when SORL_SIGN_IDENTITY and SORL_PROFILE are set.
- `scripts/bundle.sh` builds a universal binary when ARCHS="arm64 x86_64" (as releases do) and only the host arch otherwise.
- `scripts/bundle.sh` builds only the Sorl product because the SorlSelfTest target relies on -enable-testing, which is debug-only and breaks a release build.
- `scripts/bundle.sh` drops `.metadata_never_index` in build/ so Spotlight doesn't index the throwaway build copy as a second Sorl app alongside /Applications.
- `scripts/bundle.sh` adds `@executable_path/../Frameworks` as an rpath because SwiftPM only adds @loader_path, and Sparkle lives in Contents/Frameworks.
- `scripts/bundle.sh` rewrites the binary's build version with vtool to the real SDK because some SwiftPM builds record 15.0 as the linked SDK, and AppKit keys Liquid Glass control styles on it, giving the old look on macOS 26.
- `scripts/bundle.sh` copies SwiftPM resource bundles (KeyboardShortcuts' strings) into Contents/Resources because Bundle.module looks there.
- `scripts/bundle.sh` deletes Sparkle's XPCServices since they only serve sandboxed apps and Sorl is not sandboxed (it runs yt-dlp).
- `scripts/bundle.sh` runs lsregister on the built app so Launch Services picks up a changed Info.plist and the sorl:// URL scheme.

### `scripts/dmg-settings.py`

- `scripts/dmg-settings.py` receives `app` and `background` via dmgbuild -D defines from make-dmg.sh; icon positions are icon centres in the 640x400 window, aligned with the background's arrow.
- `scripts/dmg-settings.py` uses ULFO (LZFSE) because it is smaller than UDZO and its macOS 10.11 requirement is far below Sorl's macOS 15.

### `scripts/doctor.sh`

- `scripts/doctor.sh` is a read-only environment check and must never install or change anything.

### `scripts/make-dmg.sh`

- `scripts/make-dmg.sh` uses dmgbuild because it writes the Finder layout itself instead of scripting Finder, so it works on headless CI runners; it signs only when SORL_SIGN_IDENTITY is set.
- `scripts/make-dmg.sh` pins dmgbuild and its dependencies exactly because it runs in the release job next to the unlocked signing keychain; bump only on purpose.
- `scripts/make-dmg.sh` combines background.png and @2x into one TIFF so Finder draws the sharp one on Retina displays.

## Consequences

Bundle layout changes must keep signing, the icon and the Info.plist keys working; check with `mise run install`.
