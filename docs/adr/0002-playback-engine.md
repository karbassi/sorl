# 0002. Playback engine

- Status: Accepted
- Date: 2026-12-08

## Context

`PlayerEngine` owns one AVPlayer for audio only and drives everything the user hears: loading, seeking, speed, mute, repeat, recovery when a stream URL expires, and saving the position. AVPlayer's behaviour with yt-dlp streams forces several of these choices.

## Decisions

### `Sources/Sorl/Player/OutputDeviceWatcher.swift`

- OutputDeviceWatcher pauses playback, like Music.app, when the output in use goes away, since AVPlayer would otherwise continue on the next device. It watches two cases: the default output device disappearing, and the built-in device's data source flipping from headphones to speakers (wired headphones are a data source, so the default device ID doesn't change). Plugging in or choosing another output keeps playing (OutputRoute).
- OutputDeviceWatcher.stop must be called on shutdown because CoreAudio property listeners otherwise outlive the app's teardown.

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine in Sources/Sorl/Player/PlayerEngine.swift owns the AVPlayer and is audio only: no AVPlayerLayer is ever attached, so video rendering must never be added to it.
- PlayerEngine.chapter is kept current even while the panel is hidden, using boundary time observers at chapter starts rather than a periodic timer, so a background player never ticks.
- PlayerEngine.bufferedRanges is refreshed only while the panel is visible, on the scrubber's 2 Hz clock, so it is stale when hidden and must not be relied on by background code.
- PlayerEngine.currentTime is only kept fresh while the panel is visible; code that needs the real position while hidden (saving, skipping, chapter updates) must use livePosition, which reads the player clock.
- PlayerEngine.duration prefers yt-dlp's reported duration because AVFoundation reports double the real length for a YouTube m4a opened as a file (the chunked fallback or an audio-cache file); only HLS playback reports it correctly.
- PlayerEngine.pendingSeekTarget stands in for the position during an in-flight seek because AVPlayer's clock keeps reporting the old time (or 0) until the seek completes; position saving and Next/Previous use it.
- PlayerEngine releases the AVPlayerItem after settings.idleUnloadSeconds paused (default 10 minutes, minimum 30 s) so a forgotten paused Sorl holds no media pipeline or memory; track, queue and position are kept and Play rebuilds the item.
- PlayerEngine.savePosition does not record the player clock while the current item is not readyToPlay, because a freshly replaced AVPlayerItem reports time 0 and would overwrite the real resume position.
- PlayerEngine.load uses an explicit startAt (recovery, idle reload, or a link's t= with no saved position) when given, otherwise the saved position for the link's cache key.
- PlayerEngine.load sets audioTimePitchAlgorithm to .spectral because measurement on an M1 showed no CPU difference at 2x versus .timeDomain (4.5% vs 4.4% of a core), so the higher-quality algorithm is kept.
- PlayerEngine.setProgressTracking installs the 2 Hz periodic time observer only while the panel is visible; when hidden (the usual state) nothing ticks and nothing re-renders, so background playback stays cheap.
- PlayerEngine.unloadForIdle releases the AVPlayerItem after a long pause to drop buffering and the media pipeline, keeping track, queue and position; play() rebuilds it via resolveAndPlay, instant on a cache hit.
- PlayerEngine.targetPosition uses an in-flight seek's target before the player clock, so a second chapter Next pressed before the first seek lands goes one chapter further.
- PlayerEngine.observeChapters sets a boundary time observer at each chapter start to keep chapter current during playback without any periodic tick; seeks call updateChapter themselves.
- PlayerEngine.play with nothing loaded resumes the saved current item or the last link, but does nothing while a resolve is in flight, so a media-key Play during the first resolve does not spawn another yt-dlp.
- PlayerEngine.itemFailed ignores failures while a resolve is in flight, because the same failure is reported twice (refused fetch, then item status) and must not spend the recovery budget twice.
- PlayerEngine.handle returns immediately for cancellation errors, because a resolve cancelled by a newer one must not reset state the newer one set; cancelResolving resets the flags itself for explicit cancels.
- PlayerEngine.handle clears settings.lastLink when the pasted link fails as unsupported, so Play with nothing loaded never reopens a link that can never play.

### `Sources/Sorl/Settings/AppSettings.swift`

- AppSettings.positions stores where each long track (a mix) was left; PlayerEngine writes it on pause, seek, track change, quit and every positionSaveInterval while playing.

### `Sources/SorlCore/Chapter.swift`

- Track.chapterTolerance (Chapter.swift) treats a chapter starting up to 0.5 s ahead as reached, because AVPlayer's boundary time observer can fire slightly early; without it the chapter title would lag at boundaries.

### `Sources/SorlCore/OutputRoute.swift`

- OutputRoute (OutputRoute.swift) pauses playback only when the audio output being left went away (headphones unplugged, Bluetooth disconnected), matching Music.app; plugging something in or picking another output in Sound settings keeps playing.
- OutputRoute.shouldPause(fromDataSource:toDataSource:) exists because on a MacBook unplugging wired headphones flips the built-in device's data source from headphones to internal speakers while the default device stays the same, so the device-change check alone would miss it.

### `Sources/SorlCore/PlaybackPositions.swift`

- PlaybackPositions.minimumDuration (10 minutes) limits resume positions to mixes and podcasts so songs in a playlist always start from the top.
- PlaybackPositions.start(forKey:linkStart:) prefers the saved resume position over the link's own t= because copied links often carry a timestamp by accident.
- PlaybackPositions.record forgets a track within edgeMargin of the start or end, so a finished mix starts over and one barely begun isn't resumed, and also forgets tracks now shorter than minimumDuration (a video trimmed since).

### `Sources/SorlCore/Track.swift`

- Track.duration comes from yt-dlp metadata and is trusted over AVFoundation's, because YouTube's m4a headers report double the real length.
- Track.chapters is kept in start order (Track.chapters(from:) sorts it); Track.chapterIndex uses lastIndex over starts and depends on that ordering.

### `Sources/SorlSelfTest/OutputRouteTests.swift`

- `OutputRoute.headphones` and `internalSpeakers` are CoreAudio data-source FourCCs 'hdpn' (0x6864706E) and 'ispk' (0x6973706B); OutputRouteTests pins the values.

## Consequences

Changes to `PlayerEngine` must keep these invariants; most of them were added after a real playback bug. Re-test resolving, seeking, expiry recovery and relaunch restore after touching it.
