# 0014. iCloud sync: encryption key

- Status: Accepted
- Date: 2026-12-08

## Context

Synced records are encrypted with a key that is itself synced; `SyncKeyStore` and `CloudSync` must agree on one key across Macs even when they race to create it.

## Decisions

### `Sources/Sorl/Sync/CloudSync.swift`

- In CloudSync, the account's sync key names Saved records, so until KeyState is .ready local changes are only journaled and the engine is given nothing but the zone and the sync-key record.
- CloudSync.deferredDeletes holds Saved deletions fetched before the sync key was known, because their record names are keyed hashes; they are mapped once the key is adopted and dropped if this Mac creates a new key.
- In CloudSync.start(), if there is no saved engine state (e.g. enabled while signed out), it is treated as a first sync: the zone is queued and establishKey asks iCloud for the key even if the Keychain holds one from an earlier enable.
- CloudSync.disable keeps the Keychain sync key because it belongs to the account and is reused if the same account turns sync back on.
- CloudSync.establishKey fetches first and adopts any SyncKey seen, then looks the record up directly because an engine with a saved change token won't refetch it; only if iCloud has none is a key made, sending only zone and sync-key until confirmed. Failure resets to .unknown so the next fetchNow or sorl://sync retries.
- CloudSync.createKey sends only the zone and sync-key; everything else stays journaled until sentRecordZoneChanges confirms the key, so nothing is ever named with a key that loses a creation race.
- CloudSync.createKey drops deferredDeletes and cached saved-* system fields, because they were named under a key this Mac will not use.
- CloudSync.adoptKey adopts a SyncKey from iCloud (fetched, looked up or a conflict's server copy) and the server's key always wins; it is a no-op when it matches the current key.
- CloudSync.restartFromScratch: after losing the key race, the engine's change tokens predate a zone it saved itself, and such an engine was observed to stop fetching other Macs' changes. So the loser discards saved engine state, does a full fetch and re-queues the journal; it runs after the event because replacing the engine awaits its operations.
- CloudSync.becomeReady stores the key, re-derives all pending record changes from the journal (plus every local item, since nothing was named with this key by this Mac), and applies deferred deletions first so a still-journaled link wins as with any pending save.
- CloudSync.zoneLost: when the zone and its SyncKey are gone but sync stays on, the key is dropped, every local item is re-journaled for upload under whichever key wins, and the first-sync ordering reruns; local data is untouched.
- CloudSync.zoneLost does not restart establishKey when one is already .fetching, since its lookup will find the new zone's key or none.
- On zone purge, CloudSync.handleDatabaseChanges deletes the Keychain sync key (unlike disable) because the SyncKey record it mirrors is gone.
- CloudSync.handleFetched applies fetched Saved and Shortcut modifications even while the key is unknown (they carry their data; pending state comes from the journal), but Saved deletions name keyed hashes so they wait in deferredDeletes until the key is adopted.
- CloudSync.handleFetched processes SyncKey records first because the rest of the same batch may need the key.
- CloudSync.pendingChanges offers only the sync-key save until the key is ready; the zone save is a database change and is sent first anyway.
- CloudSync.describe logs only the CKError code for sync-key failures because the error description can embed the client/server record and thus the key.

### `Sources/Sorl/Sync/SyncKeyStore.swift`

- SyncKeyStore caches the per-account sync key as a non-synchronizable login Keychain generic password (service com.karbassi.sorl.sync-key, account = iCloud user record name); key bytes are never logged, only OSStatus on failure.

## Consequences

Key handling mistakes make data unreadable on other Macs; never change the key lifecycle without a migration plan.
