# 0015. iCloud sync: records

- Status: Accepted
- Date: 2026-12-08

## Context

`SyncRecords` and `SyncHash` map local state to CloudKit records and decide when a record changed.

## Decisions

### `Sources/Sorl/Sync/CloudSync.swift`

- CloudSync.handleSent treats a failed delete with unknownItem as success (already gone on server) and prunes it from the journal.
- CloudSync.handleSent on unknownItem for a save drops cached system fields so the item is re-uploaded as a new record.
- CloudSync.handleSent only logs and notes network, rate-limit, auth and similar transient save errors because CKSyncEngine retries them itself.
- CloudSync.resolveConflict re-queues the save (now carrying the server change tag) only when local is strictly newer; otherwise, ties included, the server copy is applied locally.
- CloudSync.recordToSave builds records from the current local item over cached system fields; if the item no longer exists it removes the pending save and journal entry so the engine stops asking.

### `Sources/SorlCore/SyncHash.swift`

- SyncHash.hex (plain SHA-256) is for tests and length checks only; nothing reaching CloudKit uses it because a plain URL hash can be matched against guessed URLs. Use SyncHash.keyedHex instead.
- SyncDate.trunc cuts synced dates to whole seconds because local stores persist ISO 8601 seconds while CloudKit keeps milliseconds; otherwise fetched records always look older than local.

### `Sources/SorlCore/SyncRecords.swift`

- CKRecord.setEncrypted clears a plain field of the same name so reused base records keep no plain copy, but only when present, because CloudKit throws if an already-encrypted key is also set plain, even to nil.
- SyncRecords keeps every synced field in encryptedValues; only record names, types and zone are plain.
- SyncRecords.savedRecordName uses an HMAC of the URL under the account sync key so names reveal nothing without it, and hashes because URLs can exceed CloudKit's 255-character record name limit.
- SyncRecords.savedLink drops an unknown kind rather than rejecting the record, so newer clients' kinds don't break older ones; url, title and savedAt are required.

## Consequences

Record names and field names are shared with every installed version.
