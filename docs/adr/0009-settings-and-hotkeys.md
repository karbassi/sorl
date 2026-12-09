# 0009. Settings and hotkeys

- Status: Accepted
- Date: 2026-12-08

## Context

`AppSettings` persists preferences in UserDefaults; global hotkeys come from the vendored KeyboardShortcuts package.

## Decisions

### `Sources/Sorl/Settings/AppSettings.swift`

- AppSettings.Keys.legacyAppearance lists defaults left behind by the removed tint, glass style and backdrop settings; AppSettings.init deletes them on launch.

### `Sources/Sorl/Settings/Hotkeys.swift`

- Hotkeys defines no next/previous shortcuts on purpose: those are left to the media keys, which reach Sorl through Now Playing.
- Hotkeys.all is derived from SettingsView.hotkeys so the shortcuts iCloud sync mirrors are exactly those listed in Settings, in Settings order.

### `Sources/Sorl/Settings/LaunchAtLogin.swift`

- LaunchAtLogin uses SMAppService.mainApp, which only works from a signed .app bundle (ideally in /Applications); isAvailable checks for that so a swift run build disables the toggle.

### `Sources/Sorl/Views/SettingsView.swift`

- ShortcutRecorder.start disables KeyboardShortcuts globally while recording so the old shortcut can't fire while the user types the new one; stop() re-enables it.
- ShortcutRecorder.handle rejects shortcuts without a modifier other than Shift, so ordinary typing can't capture a key as a global hotkey.

### `Sources/SorlCore/PlaybackSpeed.swift`

- PlaybackSpeed raw values (PlaybackSpeed.swift) are what sorl://speed?value= and the saved speed setting use, so existing values like 1.5 and 2 must stay valid when cases change.

## Consequences

Settings keys are persisted state; renaming one loses users' values unless migrated.
