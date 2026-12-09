# 0018. iCloud sync: shortcuts

- Status: Accepted
- Date: 2026-12-08

## Context

`ShortcutSync` syncs global hotkeys between Macs without fighting local edits.

## Decisions

### `Sources/Sorl/Sync/CloudSync.swift`

- CloudSync.applyingShortcut is set while a fetched shortcut is written via KeyboardShortcuts.setShortcut, so shortcutDidChange ignores the resulting change notification instead of treating it as a local edit and re-uploading it.
- CloudSync.shortcutDidChange stamps every local shortcut change even while sync is off, so a later first enable knows the shortcut was customized.
- CloudSync.stampShortcutsForFirstEnable stamps shortcuts on first enable so one still at its initial value loses to a customization already in iCloud (see ShortcutSync.firstEnableStamp).
- CloudSync.isInitial treats an absent or undecodable shortcut as initial (nothing customized to protect) but never a disabled one, since disabling is a user choice that must sync.
- CloudSync.handleFetched skips a fetched shortcut with a pending local save; sending it settles the outcome via serverRecordChanged in resolveConflict.

### `Sources/SorlCore/ShortcutSync.swift`

- ShortcutSync.swift ShortcutState is deliberately not Equatable because the vendor KeyboardShortcuts package encodes JSON without sorted keys; compare with ShortcutState.same, which decodes.
- ShortcutState.defaultsKey hardcodes the KeyboardShortcuts package's private UserDefaults prefix because SorlCore can't import the package; a vendor change would break it.
- ShortcutState.init(storedValue:) maps String to .set and Bool false to .disabled; anything else returns nil, meaning leave the local value alone.
- ShortcutState.init(storedValue:) checks the CFBoolean type ID because `as? Bool` would also accept an NSNumber 0.
- ShortcutSync.localWins returns true only when local is strictly newer (ties go to server), and is shared by fetch-apply and serverRecordChanged so both paths agree.
- ShortcutSync.nextStamp returns a stamp strictly after the previous one so two edits in the same (truncated) second never tie.
- ShortcutSync.firstEnableStamp gives an initial-value shortcut distantPast (even over an existing stamp), a customized unstamped one now, and keeps a customized stamped one's stamp, so iCloud customizations beat defaults.

## Consequences

`ShortcutSyncTests` pins the merge rules.
