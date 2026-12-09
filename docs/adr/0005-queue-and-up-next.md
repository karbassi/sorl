# 0005. Queue, Up next and playlists

- Status: Accepted
- Date: 2026-12-08

## Context

`UpNext` holds what's playing, what's queued and what was played, and `NowPlayingQueue` mirrors it to the system. Playlists expand lazily.

## Decisions

### `Sources/Sorl/PanelController.swift`

- PanelState.pasteRequest carries a PasteRequest whose mode is nil for a plain Cmd-V, meaning PasteRouter picks the action from the page showing; a non-nil mode is an explicit choice from the F6 paste prompt.

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine.pendingCommit holds the Up next mutation for a navigation and is applied only in load(), so a failed or cancelled resolve leaves the queue and the playing track untouched.
- PlayerEngine.pendingTargetID records the Up next entry a Next is resolving toward, so pressing Next again steps one further instead of re-targeting the same entry.
- PlayerEngine.maxConsecutiveSkips caps how many unavailable Up next entries handle() skips in a row before showing an error, so a dead playlist does not get walked end to end.
- Opening a single video with Play now in PlayerEngine.open keeps Up next intact and moves the old track to Played; an earlier version dropped the whole queue here, which was a bug.
- PlayerEngine.mixLimit caps an endless YouTube Mix at 50 entries, about three hours of audio, which yt-dlp can list in a few seconds.
- PlayerEngine.openPlaylist starts a Mix from the video it was built on (the link's videoID) unless the link is a playlist with its own start video and index.
- PlayerEngine.resolveAndPlay takes the queue change as a commit closure applied only once the link loads, so failed or cancelled navigation leaves Up next and the playing track untouched; nil means a reload of the current item.
- PlayerEngine.load always refreshes the current queue item's title and duration from the resolved track, even after a commit, because SoundCloud sets list entries without titles and the row would keep a placeholder otherwise.
- PlayerEngine.next steps from the entry already being resolved (pendingTargetID) rather than the head of Up next, so Next after a failed or still-resolving entry moves on.
- PlayerEngine.stop clears the track and current link but keeps Up next, which is persisted and restored on relaunch.
- When the last item ends with repeat off, PlayerEngine.trackEnded calls UpNext.finish so the item moves to Played before stopping, keeping Previous able to go back to it.
- PlayerEngine.handle removes an unavailable (removed or private) Up next entry and plays the next one, bounded by maxConsecutiveSkips, so one dead video does not stop a playlist.

### `Sources/Sorl/Settings/AppSettings.swift`

- AppSettings.upNext (current, Up next, Played) is persisted on a 500 ms debounce because drags and pastes arrive in bursts, and flushUpNext runs on quit so nothing is lost.

### `Sources/Sorl/Views/Drawer/Tabs.swift`

- LibraryActions.play: a video plays now and the interrupted one moves to Played while Up next is kept; a playlist or Mix replaces Up next (with Undo). From Recent it resumes at the saved position, and a finished video starts over.

### `Sources/Sorl/Views/Drawer/UpNextTab.swift`

- InlineAddField sets focus explicitly on appear from pendingPasteFocus because, as the drawer's only text field, it would otherwise grab focus every time the drawer opens; only the + on the Up next bar requests focus.

### `Sources/Sorl/Views/Player/PastePrompt.swift`

- PasteRouter.handle routes Cmd-V by context: over the player it shows the paste prompt card; in Up next it adds to the end with a 'Play next instead' toast; in Saved or Recent it switches to Up next and adds to the end; with nothing playing it plays immediately.

### `Sources/SorlCore/UpNext.swift`

- QueueItem (UpNext.swift) has its own UUID id rather than using the video id, so the same video can appear in the queue more than once.
- QueueItem.copy() gives the copy a new id, used by Play next and Add to end, so the queued copy is independent of the original row.
- UpNext.headerSource shows the playlist name while any queued entry still comes from it, per design state G3 ("From SOUND ISLAND sets" stays after a link is added to the end).
- UpNext.advance(through:) exists because Next can be pressed several times while a track resolves: it plays the target row and moves the rows before it to Played.
- UpNext.restoreQueue(from:) is the Undo for Clear, Remove, Move and Replace: it restores Up next and its source from the snapshot but leaves what's playing and Played as they are now.
- UpNext.startPosition starts a pasted playlist at its v= when present, else at its 1-based index=, which YouTube counts in the full playlist including private and deleted entries, so the index is mapped onto playable entries.

### `Sources/SorlSelfTest/PlaylistTests.swift`

- `UpNext.replace(with:startVideoID:)` starts at the requested video and leaves earlier playlist entries out of the upcoming list.
- `UpNext.replace(startIndex:)` interprets the playlist `index=` against the full playlist including private/unavailable entries; an index pointing at an unplayable entry starts at the next playable one.

### `Sources/SorlSelfTest/UpNextTests.swift`

- `UpNext.clear()` empties upcoming items but leaves the current item playing.
- `UpNext.nowPlayingPosition` still reports a position when there are upcoming items but no current one, preserving earlier behaviour.

## Consequences

Queue operations must keep the current item, history and persisted form consistent; `UpNextTests` covers the ordering rules.
