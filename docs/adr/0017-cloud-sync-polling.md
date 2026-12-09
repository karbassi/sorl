# 0017. iCloud sync: polling and fetch

- Status: Accepted
- Date: 2026-12-08

## Context

`SyncPoll` and `CloudSync` decide when to fetch changes, since push notifications are not always available.

## Decisions

### `Sources/Sorl/Sync/CloudSync.swift`

- CloudSync.pollZone exists because CKSyncEngine.fetchChanges only fetches zones already marked changed by a push or app activation, and pushes (notably in Development) arrive late or never. An explicit fetch therefore also reads recordZoneChanges directly with its own change token and feeds handleFetched; applying a change twice is harmless.
- In CloudSync.pollZone, zoneNotFound only clears the poll token; the engine's database fetch reports and handles the zone's deletion.
- CloudSync runs a timer fetching every SyncPoll.interval because CloudKit pushes can be minutes late or never arrive; it is created/dropped with the engine, key, sleep and screen lock, never exists with sync off, and any successful fetch restarts the wait.
- CloudSync.pollTimerFired schedules the next full-interval poll before fetching, so a failed fetch leaves that retry in place while fetchSucceeded restarts it from now.

### `Sources/SorlCore/SyncPoll.swift`

- SyncPoll holds the background-poll decisions while CloudSync owns the timer, so the logic can be tested without CloudKit.
- SyncPoll.delay waits a full interval after the last successful fetch, fires immediately if overdue (e.g. after wake), and with no fetch yet waits a full interval since starting sync fetches on its own.
- SyncPoll.delay clamps to at most one interval because a clock set backwards makes elapsed negative.

## Consequences

Polling intervals trade battery for freshness; change them deliberately.
