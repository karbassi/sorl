# 0012. Persistence formats

- Status: Accepted
- Date: 2026-12-08

## Context

Saved links, recent links, playback positions and similar stores are JSON in UserDefaults or files, read by every past version's data.

## Decisions

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine.savableTrack saves the playing track as a plain video URL (webpage URL or watch?v=id), not the playlist link, so a song heard in a Mix or playlist can be kept on its own.
- PlayerEngine.load records every newly played video in Recent, not only pasted links, so Recent can show progress and a finished mark per video.

### `Sources/Sorl/Views/Player/PlayerView.swift`

- NowPlayingHeader's star (toggleSaved, via engine.savableTrack) always saves the video currently playing, even when it is playing inside a playlist, rather than the playlist.

### `Sources/SorlCore/LegacyMigration.swift`

- LegacyMigration (LegacyMigration.swift) moves an Undertone install's whole preferences domain and audio cache to Sorl once, and must run before anything reads settings or the audio cache (AppDelegate calls it first).
- LegacyMigration.copyDefaults copies Undertone's keys only when Sorl's own domain is empty apart from the done flag; if Sorl already has settings, nothing is copied so the user's Sorl settings always win.
- LegacyMigration.moveAudio moves (not copies) the Undertone audio directory, and only when Sorl's is missing or empty, because a same-volume move is a rename and costs nothing for gigabytes of audio.

### `Sources/SorlCore/LibraryItem.swift`

- LinkKind (LibraryItem.swift) is stored on Saved and Recent rows so a row can show a duration or "N videos" without resolving the link again.
- LinkKind.infer(from:) exists for Saved/Recent entries stored before kinds were recorded; their kind is derived from the URL, so the optional kind field must stay decodable as missing.

### `Sources/SorlCore/PlaybackPositions.swift`

- PlaybackPositions.init(entries:) keeps only the newest limit entries so an oversized stored or synced payload starts within the cap, since record() only evicts one entry at a time.

### `Sources/SorlCore/RecentLinks.swift`

- RecentLink.kind is optional because entries recorded before kinds were stored lack it; resolvedKind infers it from the URL, so the field must keep decoding as missing.
- RecentLinksStore.limit is 100 so a daily listener's Recent list reaches back past the "Last week" group.

### `Sources/SorlCore/SavedLinks.swift`

- SavedLink.kind is optional because entries saved before kinds were stored lack it; resolvedKind infers it from the URL, so the field must keep decoding as missing.

### `Sources/SorlCore/Track.swift`

- Track.init(from:) is written out by hand so a stream cached before chapters were decoded (no chapters key) still loads, with chapters defaulting to empty.

### `Sources/SorlSelfTest/RecentLinksTests.swift`

- `RecentLinksStore.record(url:title:)` without metadata keeps previously stored duration/kind while clearing `finished`.

## Consequences

Decoding must stay tolerant of older shapes; add fields as optional.
