# 0004. Audio cache and stream cache

- Status: Accepted
- Date: 2026-12-08

## Context

Played audio is cached on disk (`AudioCache`) and resolved stream URLs are cached in memory and settings (`StreamCache`) so replays are instant and work offline.

## Decisions

### `Sources/Sorl/Player/AudioDownloader.swift`

- AudioDownloader downloads the whole stream separately into AudioCache because playback streams only what it is about to play and keeps nothing on disk. It works for every site yt-dlp resolves to a plain file or an HLS media playlist, and commits the file only once every byte is written, so a partial file never enters the cache.
- AudioDownloader reads a plain file one bounded range at a time like the loaders. For an HLS track it reads the playlist, then fetches the init section (if any) and every segment in order, appending each to one part file. That only plays for fMP4 or raw MP3/AAC segments, so MPEG-TS segments are refused and not cached.
- AudioDownloader only range-reads a plain file (yt-dlp protocol `https`/`http`, or none for a track resolved before the protocol was recorded); any other protocol (DASH, RTMP, …) is refused, since its manifest would be saved as if it were audio. A `.m3u8` URL counts as HLS even without a recorded protocol.
- AudioDownloader refuses a playlist response larger than any real media playlist (a few hundred lines), and a playlist served where a plain file was expected.
- AudioDownloader resolves relative segment URIs against the URL the playlist was finally served from after redirects, as a player would.
- AudioDownloader gives each HLS part several tries, retrying network errors, 5xx and other statuses such as 429 but not a refused URL (401/403/404/410) or a cancellation, so one bad GET out of hundreds doesn't lose the whole download.
- AudioDownloader's progress is bytes for a plain file and segments for HLS, since segment sizes aren't known up front; PlayerEngine uses only the ratio.
- AudioDownloader.probe asks for bytes 0–1 of a plain file through URLSession.bytes(for:), reads only the headers, then cancels. RangeFetch.fetch waits for the whole body, which for internet radio never ends: a 200 reply would grow in memory for as long as it played, and a 206 one trickles in at listening speed. ByteRange.isLiveStream rejects any Shoutcast/Icecast `icy-*` header, or a 206 whose total is ByteRange.icecastEndless (2³⁰ − 1, which Icecast reports for a live stream and which passes AudioCache.maxFileSize at the 5 and 10 GB limits). A 200 fails as rangeIgnored, since the range fetches would fail on it anyway.
- AudioDownloader.chunkSize is 4 MB: large enough to keep the request count low but well under the ~10 MB range size YouTube serves unthrottled.
- AudioDownloader.download is marked @concurrent so it runs off the main actor, because its chunk writes and final commit/move are blocking file I/O.

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine.scheduleAudioDownload tries every site's track, with or without a yt-dlp duration, since a finite file can lack one. Live streams are turned away inside AudioDownloader instead (AudioDownloader.probe, HLSMediaPlaylist.parse); that failure is only logged, and cacheState goes back to .none. Where the UI needs a length, PlayerEngine.duration falls back to the AVPlayerItem's.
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
- CacheGlyph.status returns nil until something is saved: during PlayerEngine's 20-second audioCacheDelay, for a live stream or a format that can't be saved, and for files too large to cache.

### `Sources/SorlCore/AudioCache.swift`

- AudioCache (AudioCache.swift) stores each entry as an audio file plus a JSON sidecar holding the Track and byte count; the sidecar is written last and its byte count checked on every read so half-written or half-purged entries read as misses. There is no separate index because macOS may purge ~/Library/Caches at any time, so the directory listing itself is the source of truth.
- AudioCache.defaultCapacity is 2_000_000_000 (decimal), matching Finder and ByteCountFormatter so Settings shows "2 GB" rather than "2.15 GB".
- AudioCache.maxFileSize is a quarter of capacity (500 MB of the default 2 GB, roughly 8.5 hours of audio); larger files are not cached because one would crowd out the rest of the cache.
- AudioCache.baseName uses the key as a filesystem-safe name (a YouTube id already is one; a URL key is percent-encoded). A key that encodes longer than the 255-byte file-name limit (less room for the extension), such as a link with a long query, becomes `sha256-` plus its SHA-256, which is stable across launches unlike `hashValue`.
- The AudioCache sidecar keeps the cache key, because a hashed file name can't be decoded back to it; sidecars written before that have none.
- AudioCache.touch sets the sidecar's modification date as the last-played time; usage() and evictionPlan read that mtime to evict least recently played entries, so anything that rewrites sidecars must preserve or reset mtime deliberately.
- AudioCache.remove deletes the sidecar before the audio file: once the sidecar is gone the entry is already a miss, so a crash or failure mid-removal never leaves a readable entry pointing at missing audio.
- AudioCache.sweep deletes .part files and audio without a sidecar, so it must only run when no download is in progress; PlayerEngine calls it at launch for that reason.

### `Sources/SorlSelfTest/AudioCacheTests.swift`

- `AudioCache.commit` writes a JSON sidecar holding the whole Track (chapters included), so a cache hit restores full metadata; AudioCacheTests.commitThenHit pins this.
- `AudioCache.entry(forKey:)` treats a file whose size no longer matches as a miss, because macOS can purge part of the caches folder or a file can be cut short, and a partial file must never play.

### `Sources/SorlCore/HLSMediaPlaylist.swift`

- HLSMediaPlaylist parses only a finished, unencrypted VOD media playlist into its init section and segments in play order, each the whole of a URL or a byte range of it. It refuses a master playlist, encryption, a live window (no `EXT-X-ENDLIST`, or an `EVENT` playlist), a discontinuity, and a second `EXT-X-MAP` or one after segments, since those segments don't join into one stream.
- HLSMediaPlaylist resolves relative URIs against the base URL without carrying its query over, and keeps signed URIs exactly as written.
- HLSMediaPlaylist strips a leading byte-order mark, because it isn't whitespace and would hide `#EXTM3U`; CRLF playlists split cleanly because `\r\n` is one Character.
- HLSMediaPlaylist continues an `EXT-X-BYTERANGE` without `@offset` from the previous segment only when that was a byte range of the same URI; otherwise the playlist is refused.
- HLSMediaPlaylist splits attribute lists on commas outside quotes, since quoted URIs carry `,`, `=` and `&`.

### `Sources/SorlCore/Track.swift`

- Track keeps yt-dlp's `protocol` (e.g. `https`, `m3u8_native`) so AudioDownloader knows how to fetch it. `isHLS` also checks the URL, for a stream cached before the protocol was kept.

## Consequences

Cache keys, eviction and file layout are on-disk state; changing them needs a migration or must tolerate old entries.
