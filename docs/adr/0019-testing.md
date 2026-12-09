# 0019. Testing and demo harness

- Status: Accepted
- Date: 2026-12-08

## Context

Tests run as a self-test executable (`SorlSelfTest`) using Swift Testing, launched by `mise run test`, which points dyld at whichever developer directory is selected. Demo fixtures drive the app into known states for screenshots.

## Decisions

### `.mise.toml`

- The `test` task in `.config/mise/tasks/test` sets DYLD_FRAMEWORK_PATH/DYLD_LIBRARY_PATH to the selected developer dir's platform folder, because full Xcode keeps Swift Testing there; the Command Line Tools case is handled by rpaths in Package.swift.

### `Package.swift`

- Package.swift adds -F/rpath flags for SorlSelfTest when building with the Command Line Tools, because the CLT keep Swift Testing in a framework directory SwiftPM doesn't search by default; Sorl must build without Xcode.
- Package.swift's `cltTestingLib` rpath exists so lib_TestingInterop.dylib from the Command Line Tools is found at runtime by SorlSelfTest.
- SorlCore gets `-enable-testing` (debug only) in Package.swift so the SorlSelfTest executable can `@testable import SorlCore`.
- SorlSelfTest in Package.swift is an executable that calls Swift Testing's entry point, because `swift test` won't run Swift Testing under the Command Line Tools; `mise run test` runs it and honours `--filter`.

### `Sources/Sorl/AppDelegate.swift`

- AppDelegate.showDemo (sorl://demo?screen=&hover=&appearance=&tools=) is ignored unless the hidden demoHarness default is set, and it must never touch the real Saved, Recent or Up next data; it loads DemoFixtures into throwaway defaults instead.
- AppDelegate.showDemo awaits cloudSync.stop() before settings.enterDemoMode(), and enterDemoMode drops onSavedChange, so the fixture Saved list written afterwards never reaches CloudSync or iCloud. Keep that order.

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine.isDemo is set once demo fixtures load and is never cleared, so nothing real plays (and state syncs are suppressed) until the app relaunches.

### `Sources/Sorl/Settings/AppSettings.swift`

- AppSettings.enterDemoMode swaps defaults to the com.karbassi.sorl.demo suite (cancelling pending writes and dropping onSavedChange) so demo fixtures never overwrite the real Saved, Recent or Up next; it lasts until relaunch.

### `Sources/Sorl/Support/DemoFixtures.swift`

- DemoFixtures reproduces the docs/design/panel-v2 screens' data so each state can be screenshotted next to its PNG; it's driven by sorl://demo and only works with the hidden demoHarness default on.
- DemoFixtures.demoID builds an 11-character id ("demo-" plus a 6-char hash of the title) because LinkParser only accepts 11-character YouTube ids, and stays stable per title; the demo- prefix also lets Thumbnail skip fetching art.
- DemoFixtures.saved stores the SOUND ISLAND and Focus rows under the same playlist URLs Up next came from, so the Up next header shows the playlist as Saved.
- DemoFixtures.state(for: .g7) deliberately marks "no vocals deep house mix" as current while the mini player shows Night Ferry, reproducing the G7 design screen's known inconsistency (docs/design/panel-v2/AUDIT.md E3) so screenshots match.

### `Sources/Sorl/Views/Kit/ListRow.swift`

- ListRow.hoverKey (the item's cache key) lets the demo harness force hover on a specific row, because Up next row ids are random UUIDs.

### `Sources/Sorl/Views/Kit/Thumbnail.swift`

- Thumbnail.url(videoID:) returns nil for demo-prefixed ids so demo rows draw the placeholder like the design screens instead of requesting nonexistent YouTube art.

### `Sources/Sorl/Views/PanelRoot.swift`

- PanelRoot dismisses toasts when the drawer toggles, except in the demo harness, which shows its toast together with the drawer.

### `Sources/Sorl/Views/SettingsView.swift`

- SettingsView treats the demo harness's hover=scroll-end as a request to scroll to the bottom so the Downloads card can be screenshotted; otherwise each demo screen starts scrolled to the top.

### `Sources/SorlSelfTest/Fixtures.swift`

- Fixtures.swift keeps yt-dlp output in its real shape but replaces every video, channel, playlist and stream with placeholders, so the repo links to no real media.
- Fixtures.videoJSON is trimmed `yt-dlp -j` output from yt-dlp 2026.08.19, format 140 via the visionos client; regenerate it the same way when updating.
- Fixtures.soundcloudTrackJSON exists to cover a non-YouTube track: progressive MP3, no `channel`, non-ytimg artwork and no expiry.
- Fixtures.mixJSON is a DJ mix's `yt-dlp -j` output (yt-dlp 2026.08.19) trimmed to the first four of its 29 chapters.

### `Sources/SorlSelfTest/LegacyMigrationTests.swift`

- LegacyMigrationTests.Sandbox uses throwaway defaults domains and a temp caches folder so tests never touch real Undertone or Sorl data.

### `Sources/SorlSelfTest/ShortcutSyncTests.swift`

- ShortcutSyncTests.Combo stands in for KeyboardShortcuts.Shortcut because SorlCore (and its tests) can't import the vendor package.

### `Sources/SorlSelfTest/SyncRecordsTests.swift`

- SyncRecordsTests.keyedHexMatchesRFC4231 uses RFC 4231 test case 2 (key "Jefe") as its expected value, so the magic hex is a published vector, not a captured output.

### `Sources/SorlSelfTest/main.swift`

- Sources/SorlSelfTest/main.swift invokes Swift Testing's entry point directly because `swift test` under the Command Line Tools builds the Swift Testing bundle but never runs it; `mise run test` runs every @Test and honours `--filter`.

## Consequences

Tests must stay runnable with `mise run test` on both full Xcode and the Command Line Tools.
