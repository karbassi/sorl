# 0016. iCloud sync: pending-change journal

- Status: Accepted
- Date: 2026-12-08

## Context

Local changes are journaled until CloudKit accepts them, so nothing is lost across relaunches or failures.

## Decisions

### `Sources/Sorl/Sync/CloudSync.swift`

- CloudSync.journal (UserDefaults key cloudSyncDirty) stores key-independent item ids (saved:<url>, shortcut-<name>) with a change not yet confirmed by the server, so pending changes survive restarts and key changes and can be re-derived under any key.
- CloudSync.init drops journal entries from before the sync key (saved-<hash>), since a hash cannot be mapped back to a link.
- CloudSync.setEnabled journals every local item immediately; it is queued once the key is known, and if the account is not yet available the same-user sign-in path picks it up from the journal.
- CloudSync.queue is the only way pending changes are added: it journals synchronously and, only once the key is ready and an engine is active, replaces any pending save/delete for the same record; otherwise becomeReady queues from the journal later.
- In CloudSync.handleFetched, once the key is ready the engine's pending changes define what is pending; before that only the journal (checked against local items) does.
- CloudSync.prune drops a journal entry on a final outcome only if no newer change for that record is still pending, so a later edit isn't lost.

## Consequences

The journal must survive crashes and replays must be idempotent.
