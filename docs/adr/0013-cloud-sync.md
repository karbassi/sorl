# 0013. iCloud sync: overview and account

- Status: Accepted
- Date: 2026-12-08

## Context

`CloudSync` syncs saved links, positions, settings and shortcuts across Macs through CloudKit, and must handle iCloud accounts appearing, changing and disappearing.

## Decisions

### `Sources/Sorl/AppDelegate.swift`

- AppDelegate.applicationDidFinishLaunching registers for remote notifications when CloudKit is entitled and sync is on (not in demo mode); CKSyncEngine works without them, but silent pushes make other Macs' changes arrive sooner.

### `Sources/Sorl/PanelController.swift`

- PanelController.show calls cloudSync.fetchNow on every open; that's safe because CloudSync throttles fetches to once a minute and does nothing with sync off.

### `Sources/Sorl/Settings/AppSettings.swift`

- AppSettings.syncEnabled is always read and written in UserDefaults.standard, never the swappable defaults, so demo mode can't flip it; CloudSync.setEnabled is also a no-op in demo mode.
- AppSettings.onSavedChange fires with (old, new) only for local edits to saved; changes applied via applyRemoteSaved persist but are not echoed back, preventing CloudSync from re-uploading what it just received.

### `Sources/Sorl/Sync/CloudSync.swift`

- In Sync/CloudSync.swift, CloudSync never creates a CloudKit object other than CKRecord without the CloudKit entitlement (ad-hoc builds would crash), and creates no CKContainer while sync is off. All local sync state lives in UserDefaults.standard plus one Application Support file, never in AppSettings' swappable demo defaults.
- In CloudSync, when signed out (isListening) the CKSyncEngine is kept alive solely to report account changes so sync can resume on same-user sign-in; every other event is ignored in handle(_:from:).
- CloudSync.setEnabled: turning sync on merges this Mac's Saved and shortcuts with iCloud; turning it off keeps both local and cloud data and only forgets local sync state.
- CloudSync.setEnabled calls NSApp.registerForRemoteNotifications because launch only registers when sync was already on; without it pushes wait for the next relaunch.
- CloudSync.cloudContainer is the only place a CKContainer is created, and callers must have checked ICloudEntitlement.hasCloudKit, since creating one in an unentitled build crashes.
- CloudSync.resolveUser looks up the iCloud user (the Keychain account for the key), falling back to the last known user on failure; a different user than last time means the account was switched while Sorl wasn't running, which turns sync off like a live account change.
- CloudSync.handleAccountChange on .signOut keeps everything on disk and only listens (CKSyncEngine resets itself), so the same user signing back in resumes sync.
- CloudSync.handleDatabaseChanges treats a .purged zone deletion as the user deleting Sorl's iCloud data in System Settings and turns sync off rather than re-uploading.

### `Sources/Sorl/Sync/ICloudEntitlement.swift`

- ICloudEntitlement.hasCloudKit exists because ad-hoc builds lack entitlements and creating any CloudKit object other than CKRecord would crash them; CloudSync checks it first.

### `Sources/SorlCore/SavedLinks.swift`

- SavedLinksStore.save truncates the date to whole seconds and inserts in savedAt order (newer first on ties), so a plain save lands on top while an Undo with the original date lands where other Macs put it.
- SavedLinksStore.changes(from:to:) computes upserts (new or changed title/kind/duration/count/whole-second savedAt) and deletes, but when the new store is full a missing link no newer than its oldest item is treated as a cap eviction, not a delete, because other Macs may still keep it.
- SavedLinksStore.recordNameMap(key:) builds the record-name-to-URL map once per sync event, because record names are keyed hashes and remote deletes would otherwise hash every local link per lookup.
- SavedLinksStore.applyRemote returns false when the local copy is strictly newer (whole seconds) so the caller re-queues a save; otherwise the link replaces or joins in savedAt order and the cap applies. With a pending local delete it leaves the store alone and returns true, since the removal wins on the server.
- SavedLinksStore.applyRemoteDelete ignores unknown record names and ignores the delete when a local save of that link is still pending, so the re-save wins.

### `Sources/SorlSelfTest/SavedLinksTests.swift`

- SavedLinksTests uses a whole-second base date so offsets like t+0.7 and t+0.2 fall in the same second, exercising SavedLinksStore's second-granularity comparisons.
- `SavedLinksStore.changes(from:to:)` compares savedAt at whole-second granularity, so sub-second differences don't produce upserts.
- `SavedLinksStore.applyRemote` compares savedAt truncated to the second, because raw dates would call local t+0.7 newer than remote t+0.2 and re-queue an upload forever.
- Applying the same remote saved-link record twice via `SavedLinksStore.applyRemote` must produce no upserts, so sync doesn't loop.

## Consequences

Sync changes must be tested with two Macs or two accounts; the decisions in ADRs 0014–0018 cover the parts.
