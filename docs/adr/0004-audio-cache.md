# 0004. Audio cache and stream cache

- Status: Accepted
- Date: 2026-12-08

## Context

Played audio is cached on disk (`AudioCache`) and resolved stream URLs are cached in memory and settings (`StreamCache`) so replays are instant and work offline.

## Decisions

### `Sources/Sorl/Player/AudioDownloader.swift`

- AudioDownloader downloads the whole stream separately into AudioCache because playback (HLS segments fed straight from YouTube to AVFoundation) keeps nothing on disk. It fetches in bounded ranges like the loaders and commits the file only once every byte is written, so a partial file never enters the cache.
- AudioDownloader.chunkSize is 4 MB: large enough to keep the request count low but well under the ~10 MB range size YouTube serves unthrottled.
- AudioDownloader.download is marked @concurrent so it runs off the main actor, because its chunk writes and final commit/move are blocking file I/O.

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine.audioCacheDelay (20 s) delays caching a streamed track's download until it has stayed loaded that long, so tracks the user skips cost no bandwidth or disk.
- PlayerEngine.init runs AudioCache.sweep at launch because no download is running yet; sweeping deletes partial files, so it must never run while a download is in progress.
- PlayerEngine.clearAudioCache deletes cache files even while one is playing, relying on an open file outliving its directory entry; so cacheState stays .playingFromCache for the current track.
- PlayerEngine.scheduleAudioDownload returns early when the same key is already downloading, so a reload or recovery of the current track does not cancel and restart its cache download.
- PlayerEngine.downloadProgressed ignores progress for other keys and values not above the shown fraction, because progress hops to the main actor per chunk and a late report could otherwise undo .cached or step backwards.
- PlayerEngine.resolveAndPlay clears expiresAt on a track loaded from the audio cache, because the local file never expires and Play must not trigger a re-resolve for it.
- PlayerEngine.replayFromAudioCache restarts a streamed track from its now-downloaded cache file (repeat-one or Play after end) instead of re-streaming, unless it already plays from the cache.
- PlayerEngine.itemFailed removes an audio-cache file that fails to play, recovery or not, otherwise every later play would load the broken file again.
- AudioCacheState.caching reports download progress as a byte fraction and the scrubber shows it as a time band, which is acceptable because YouTube's AAC is close enough to constant bitrate.

### `Sources/Sorl/Views/Player/PlayerScrubber.swift`

- PlayerScrubber draws a faint knob-tall band for the cached share plus AVPlayer's buffered ranges, like YouTube's buffer bar; once the whole file is cached the band is hidden, since a full-width capsule says nothing and the downloaded glyph conveys it.
- CacheGlyph uses a gray down arrow while caching and the blue arrow-to-line (the rows' 'downloaded' symbol) once fully cached; the two states must differ in shape, not only colour, for colour-blind users.
- CacheGlyph.status returns nil until something is saved: during PlayerEngine's 20-second audioCacheDelay, for non-YouTube sites, and for files too large to cache.

### `Sources/SorlCore/AudioCache.swift`

- AudioCache (AudioCache.swift) stores each entry as an audio file plus a JSON sidecar holding the Track and byte count; the sidecar is written last and its byte count checked on every read so half-written or half-purged entries read as misses. There is no separate index because macOS may purge ~/Library/Caches at any time, so the directory listing itself is the source of truth.
- AudioCache.defaultCapacity is 2_000_000_000 (decimal), matching Finder and ByteCountFormatter so Settings shows "2 GB" rather than "2.15 GB".
- AudioCache.maxFileSize is a quarter of capacity (500 MB of the default 2 GB, roughly 8.5 hours of audio); larger files are not cached because one would crowd out the rest of the cache.
- AudioCache.touch sets the sidecar's modification date as the last-played time; usage() and evictionPlan read that mtime to evict least recently played entries, so anything that rewrites sidecars must preserve or reset mtime deliberately.
- AudioCache.remove deletes the sidecar before the audio file: once the sidecar is gone the entry is already a miss, so a crash or failure mid-removal never leaves a readable entry pointing at missing audio.
- AudioCache.sweep deletes .part files and audio without a sidecar, so it must only run when no download is in progress; PlayerEngine calls it at launch for that reason.

### `Sources/SorlSelfTest/AudioCacheTests.swift`

- `AudioCache.commit` writes a JSON sidecar holding the whole Track (chapters included), so a cache hit restores full metadata; AudioCacheTests.commitThenHit pins this.
- `AudioCache.entry(forKey:)` treats a file whose size no longer matches as a miss, because macOS can purge part of the caches folder or a file can be cut short, and a partial file must never play.

## Consequences

Cache keys, eviction and file layout are on-disk state; changing them needs a migration or must tolerate old entries.
