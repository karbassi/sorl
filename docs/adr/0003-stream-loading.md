# 0003. Stream loading

- Status: Accepted
- Date: 2026-12-08

## Context

Sorl plays yt-dlp stream URLs through AVPlayer, either as HLS or through custom resource loaders (`ChunkedStreamLoader`, `SegmentedStreamLoader`) that fetch byte ranges and segment indexes themselves, because the hosts throttle or refuse plain progressive downloads.

## Decisions

### `Sources/Sorl/PanelController.swift`

- PanelController.show calls engine.warm on a clipboard link each time the panel opens, so the stream resolves in the background and Cmd-V or Play starts it at once.

### `Sources/Sorl/Player/ChunkedStreamLoader.swift`

- ChunkedStreamLoader exists because AVPlayer requests open-ended ranges (bytes=N-) that YouTube throttles to ~2x real time, so long mixes never become ready and seeks stall. It intercepts AVPlayer's loads and turns each into a sequence of small bounded bytes=a-b fetches, which YouTube serves at full speed.
- ChunkedStreamLoader.assetURL swaps https for the custom scheme sorl-stream, because AVFoundation only routes an asset's loads through an AVAssetResourceLoaderDelegate when the URL scheme is one it cannot load itself.
- ChunkedStreamLoader.chunkSize is 1 MB: well under the ~10 MB YouTube serves unthrottled, and small enough that a seek starts playing quickly.
- ChunkedStreamLoader calls onRefused once when YouTube refuses the stream URL, because AVFoundation answers a failed resource load by waiting forever instead of failing the AVPlayerItem; the player must be told explicitly to re-resolve the stream.
- In ChunkedStreamLoader.serve, a CancellationError (AVFoundation cancelled the request on seek, full buffer or item replacement) must not call finishLoading; AVFoundation expects no reply for cancelled requests.
- ChunkedStreamLoader.contentLength learns the stream's total size by fetching bytes 0-1 and reading Content-Range (recorded by fetch), rather than a separate HEAD request.
- UncheckedRequest wraps AVAssetResourceLoadingRequest as @unchecked Sendable; this is safe only because each loading request is touched solely by the single task serving it in ChunkedStreamLoader.

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine.streamLoader holds the resource loader delegate for the current item because AVAssetResourceLoader keeps its delegate weakly; dropping this reference would stop the stream.
- PlayerEngine.resolveAndPlay sets isResolving even on a stream-cache hit, because it still waits on the network for the segment index; this keeps Cancel visible and stops Play with nothing loaded from restarting the resolve.
- PlayerEngine.resolveAndPlay prepares the new stream source (segment index fetch) before calling load, so the current track keeps playing until the new one is ready.
- When SegmentedStreamLoader throws StreamRefused, PlayerEngine.resolveAndPlay drops the stream-cache entry and re-resolves once, because YouTube can refuse stale cached URLs and occasionally fresh ones.
- PlayerEngine.streamSource plays YouTube audio as HLS built from the file's segment index so only what is about to play is downloaded, and falls back to ChunkedStreamLoader when no usable index exists; non-YouTube URLs go straight to AVURLAsset.
- In PlayerEngine.streamSource only the HLS playlist is served by SegmentedStreamLoader; AVFoundation fetches the media segments from YouTube itself, so the loader has nothing in flight to cancel.
- PlayerEngine.streamSource routes the non-HLS YouTube fallback through ChunkedStreamLoader because YouTube throttles AVPlayer's open-ended range requests, so a long mix would never start.
- PlayerEngine.teardownItem cancels requests only on ChunkedStreamLoader; SegmentedStreamLoader has nothing in flight because AVFoundation fetches segments directly.
- PlayerEngine.streamRefused treats a mid-load refusal from ChunkedStreamLoader as a failed item because AVFoundation would wait on it forever; it ignores reports from a loader that has since been replaced.

### `Sources/Sorl/Player/SegmentedStreamLoader.swift`

- SegmentedStreamLoader serves YouTube's fragmented MP4 as an in-memory HLS media playlist built from its sidx box, because opened as a plain file AVFoundation reads the whole file front to back (even through ChunkedStreamLoader) and reports double the duration. As HLS, AVPlayer fetches only the segments it needs as bounded ranges YouTube serves at full speed, and gets the exact duration.
- SegmentedStreamLoader only handles the playlist URL (scheme sorl-hls); the playlist's segment URLs point at YouTube directly, so AVFoundation fetches segments itself and the delegate never sees them.
- SegmentedStreamLoader.initialFetch is 64 KB because ftyp, moov and sidx together are about 9 KB even for a two-hour mix, so one fetch nearly always covers the index.
- SegmentedStreamLoader.forwardBufferDuration is 5 minutes because, left alone, AVPlayer buffers about 15 minutes (~15 MB) of an HLS audio stream and refills it after every seek; five minutes still rides out network hiccups.
- SegmentedStreamLoader.load returns nil (fall back to ChunkedStreamLoader) when the stream has no usable index, but throws StreamRefused when YouTube refuses the URL, because the chunked loader would hit the same refusal; the caller must re-resolve instead.
- SegmentedStreamLoader.load only accepts a segment index whose segments exactly tile the rest of the file; otherwise, or when the total size is unknown (bytes .../*), it falls back to the chunked loader because the index may not describe this stream.

### `Sources/Sorl/Settings/AppSettings.swift`

- AppSettings.Keys.streamCache is versioned (streamCacheV2) and bumped whenever Track gains data older entries lack (v2 added chapters), so a stale cache hit can't hide the new data; old keys are listed in legacyStreamCaches and deleted on launch.
- AppSettings.streamCache persists resolved streams across relaunches (they stay valid for hours) so recent replays start instantly, and the blob is re-encoded on a 1 s debounce because stores come in bursts.

### `Sources/SorlCore/HLSPlaylist.swift`

- HLSPlaylist (HLSPlaylist.swift) wraps a fragmented MP4 in a synthetic HLS media playlist so AVPlayer streams it segment by segment instead of as one progressive download.
- HLSPlaylist.media builds a VOD playlist whose init section and segments are byte ranges of the stream URL from SegmentIndex, so AVPlayer fetches each segment as a bounded range only as playback nears it (YouTube throttles open-ended ranges) and takes the duration from the playlist rather than the file's headers.
- HLSPlaylist.media writes #EXTINF durations with six decimals because rounding error summed over hundreds of segments (around 700 for a long mix) must stay below a sample's worth of drift.

### `Sources/SorlCore/RangeFetch.swift`

- RangeFetch.fetch (RangeFetch.swift) always requests a bounded bytes=start-end range because YouTube throttles open-ended ranges but serves bounded ones at full speed. It throws StreamRefused for a dead URL (only re-resolving helps) and treats HTTP 200 as an error, since a server ignoring the range would send the whole file on every call.
- RangeFetch.makeSession uses an ephemeral session with no URL cache because stream bytes are large and signed per URL; persistence, if any, is AudioCache's job.

### `Sources/SorlCore/SegmentIndex.swift`

- SegmentIndex (SegmentIndex.swift) parses fragmented MP4 in YouTube's DASH audio layout (ftyp, moov, sidx, then moof/mdat pairs) from the file's leading bytes, yielding the init section and the segments sidx lists; other layouts are rejected.
- SegmentIndex.coversFile(ofLength:) requires the last segment to end exactly at the file length and fails when the length is unknown, so an index that can't be verified is never trusted.
- SegmentIndex.parse treats an MP4 box of size 0 as running to the end of the file, so it throws noIndex because no sidx can follow it.
- SegmentIndex.parseSIDX computes segment offsets from the end of the sidx box plus first_offset, per the ISO BMFF spec; computing them from the file start would misplace every segment.

### `Sources/SorlCore/StreamCache.swift`

- StreamCache (StreamCache.swift) keeps resolved streams keyed by video id (URL for other sites) until the stream URL's deadline (YouTube's expire=, SoundCloud's expires=), because a hit skips yt-dlp and makes a replay instant instead of about 5 s.
- StreamCache.defaultLifetime trusts streams without an explicit expiry (non-YouTube sites) for one hour.
- StreamCache.safetyMargin treats entries within 10 minutes of expiry as expired so playback never starts on a URL about to die.

### `Sources/SorlCore/StreamRefused.swift`

- StreamRefused (StreamRefused.swift) marks a stream URL as turned away (YouTube sometimes 403s a freshly signed URL); retrying the same URL cannot help, so the link must be resolved again.

### `Sources/SorlSelfTest/ByteRangeTests.swift`

- `StreamRefused.isRefusal` counts only 403/410-style statuses as a dead stream URL; a 500 is a server hiccup and must not trigger re-resolving.

### `Sources/SorlSelfTest/CacheAndRepeatTests.swift`

- `StreamCache` treats a stream URL as expired once within `safetyMargin` (10 min) of its expiresAt, so playback never starts on a URL about to expire.
- `StreamCache` applies `defaultLifetime` (1 h from storedAt) to tracks without an explicit expiry, such as SoundCloud streams.

### `Sources/SorlSelfTest/SegmentIndexTests.swift`

- SegmentIndexTests builds ISO-BMFF byte streams laid out like YouTube DASH audio (ftyp, moov, sidx, moof/mdat) to exercise SegmentIndex.parse.
- `MP4.sidx` takes (referenced_size, subsegment_duration) pairs and a `hierarchical` flag marking the first reference as pointing at a nested sidx, which SegmentIndex rejects as unsupported.
- Segment fixtures use 440320/44100 ≈ 9.98 s durations because that is how YouTube cuts DASH audio segments.
- `SegmentIndex.parse` ends the init range at the end of moov, not at the sidx, even when other boxes (e.g. free) sit between them.
- `SegmentIndex.coversFile(ofLength:)` returns false for an unknown length (Content-Range `bytes 0-1/*`), so segmented loading is only used when the file length is known and matches.
- `SegmentIndex.parse` needs only a box's header to skip it and asks for bytes up to the next header, minimising range requests.
- `SegmentIndex.parse` requires the complete sidx box before returning an index.
- Growing the buffer as `SegmentIndex.parse` asks takes six rounds for ftyp+moov+large free+sidx: four box headers, the free box's largesize, then the rest of sidx.
- `SegmentIndex.parse` throws noIndex when media (moof/mdat) appears before any sidx, i.e. an ordinary fragmented or progressive MP4.
- `SegmentIndex.parse` treats a size-0 box (runs to end of file) before any sidx as noIndex.
- `SegmentIndex.parse` reports unsupported for a sidx with no init section (moov) before it.
- `SegmentIndex.parse` rejects as malformed a box whose end equals the largest representable offset, guarding Int64 overflow.
- The malformed-sidx test overwrites bytes 30..<32 (reference_count) with 4 while the box holds 3 references, so `SegmentIndex.parse` must reject counts larger than the box.

## Consequences

Loader changes must keep range math, refusal handling and the `sidx` parsing rules intact; the tests in `SegmentIndexTests` and `ByteRangeTests` pin several of them.
