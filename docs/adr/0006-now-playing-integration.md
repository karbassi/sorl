# 0006. Now Playing and media keys

- Status: Accepted
- Date: 2026-12-08

## Context

Sorl publishes to `MPNowPlayingInfoCenter` and handles `MPRemoteCommandCenter` commands so media keys, Control Center and widgets work. macOS is particular about when and how this info is updated.

## Decisions

### `Sources/Sorl/Player/NowPlayingBridge.swift`

- NowPlayingBridge maps Sorl's Saved list to MPRemoteCommandCenter's bookmarkCommand rather than like/dislike, because Saved is a keep-for-later list, not a rating.
- NowPlayingBridge.observe re-registers withObservationTracking after every change because tracking fires only once; only the engine properties read inside the tracking closure trigger Now Playing refreshes, so new inputs must be read there.
- NowPlayingBridge.refresh publishes the current chapter title (the song playing in a DJ mix) as the artist/subtitle line, falling back to the channel.
- NowPlayingBridge.refresh sets MPNowPlayingInfoPropertyExternalContentIdentifier to the Up next current item's id so the system keeps applying nowPlayingInfo updates once the queue is shared through NowPlayingQueue.
- Once NowPlayingQueue is installed as data source, the system reads the playing item's details (artwork and album included) from the queue's content item, so NowPlayingBridge.refresh must pass them into the queue snapshot, not only into nowPlayingInfo.
- In NowPlayingBridge.loadArtwork the MPMediaItemArtwork image closure is @Sendable because MediaPlayer calls it on its own queue; inheriting main-actor isolation would crash.

### `Sources/Sorl/Player/NowPlayingQueue.swift`

- NowPlayingQueue.swift declares @objc(MPNowPlayingPlaybackQueueDataSource) locally because MediaPlayer checks conformance by that protocol name; redeclaring it registers the same Objective-C protocol so NowPlayingQueue conforms to the private protocol.
- NowPlayingQueue shares Up next with the system Now Playing queue through MPNowPlayingInfoCenter's private setPlaybackQueueDataSource:, since macOS has no public API. Every private call is checked first; if missing, Sorl falls back to publishing only queue index and count.
- NowPlayingQueue.Snapshot is @unchecked Sendable because MPMediaItemArtwork isn't marked Sendable, but it is never mutated and its image closure is Sendable.
- Once NowPlayingQueue's data source is installed, the system reads elapsed position, rate and the rest of nowPlayingInfo (chapters, queue index) from the current content item rather than from MPNowPlayingInfoCenter, so Snapshot must carry them.
- NowPlayingQueue.Snapshot.info is nowPlayingInfo with the artwork key removed, because MediaRemote cannot encode artwork inside a content item's nowPlayingInfo.
- NowPlayingQueue.State is @unchecked Sendable; its MPContentItem must only be touched under the lock or on the main actor, as MediaPlayer expects.
- NowPlayingQueue keeps the exact MPContentItem it handed the system and updates it in place, because the system observes that object and ignores a new object with the same identifier.
- NowPlayingQueue.installed is not lock-protected; it must only be read or written on the main actor from publish.
- NowPlayingQueue guards its state with OSAllocatedUnfairLock because MediaPlayer calls the data source methods on its own queue, concurrently with main-actor publishes.
- NowPlayingQueue.publish updates the playing item's content item in place and calls invalidatePlaybackQueue only when the Up next list changed, so the system rereads the queue only when needed.
- NowPlayingQueue installs its data source once and never removes it, because removing a data source and setting it again leaves Now Playing empty.
- NowPlayingQueue.apply writes details onto the existing content item; the item reports changes to the system itself, so no queue invalidation is needed for playing-item updates.
- NowPlayingQueue.apply always sets hasArtwork to true because the system reads it only once when it first gets the item and requests artwork only if it was set; the later request still finds the cover even if it loaded afterwards.
- With the queue data source, the system fetches the cover through NowPlayingQueue.artwork(_:for:size:completion:), which reads it from the current snapshot.
- NowPlayingQueue.artwork(_:for:size:completion:) is where the system asks for the playing item's cover once a data source is installed, instead of reading nowPlayingInfo's artwork. The completion block's argument types aren't public; the first argument takes the image, and an NSImage works.
- NowPlayingQueue.makeContentItem creates the private MPNowPlayingContentItem subclass when available because it carries artist and length; otherwise it falls back to a plain MPContentItem.
- NowPlayingQueue.makeContentItem calls alloc/init(identifier:) through raw IMPs because init(identifier:) isn't required, so Swift can't invoke it on a class only known at run time.
- NowPlayingQueue.makeContentItem checks class_respondsToSelector before class_getMethodImplementation because the latter never returns nil (a missing method yields the forwarding IMP), which would crash when called.

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine.seekGeneration is bumped on every seek (and restart) so observers such as the Now Playing bridge know to resync their elapsed time; any new seek path must bump it too.

### `Sources/SorlCore/Track.swift`

- Track.artworkURL uses YouTube's mqdefault.jpg: JPEG because webp maxres thumbnails are flaky, and mqdefault because it is 16:9 with no bars, whereas hqdefault is 4:3 with baked-in black bars that show in a square crop.

### `Sources/SorlCore/UpNext.swift`

- UpNext.item(atOffset:) indexes the queue the way the system Now Playing queue counts: 0 is current, -1 the newest played, 1 the first of Up next; nil off either end or with nothing current.
- UpNext.nowPlayingPosition reports the current item's index as its offset from the oldest played item (played.count) and the count as the whole queue, matching item(atOffset:); it is nil with nothing queued or played.

## Consequences

Changes here need checking in Control Center and with media keys, not only in the panel.
