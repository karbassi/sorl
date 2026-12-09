# 0011. Link parsing

- Status: Accepted
- Date: 2026-12-08

## Context

`MediaLink` and `DroppedLink` turn pasted text, dropped URLs and `.webloc` files into playable links and stable cache keys.

## Decisions

### `Sources/SorlCore/DroppedLink.swift`

- DroppedLink.link(from:) only accepts a pasteboard candidate that is exactly one whitespace-free link (at most 2048 characters); a dragged paragraph mentioning a link is refused rather than guessed at, even though LinkParser.parse could extract a URL from free text.

### `Sources/SorlCore/MediaLink.swift`

- MediaLink.Kind.mix covers YouTube Mix/radio links (list=RD…); yt-dlp can list one only when YouTube has generated it, so the player tries it as a queue and falls back to playing the seed video alone.
- LinkParser.listablePlaylistID treats RD… and UL… lists as per-session Mixes YouTube won't list as playlists, but YouTube Music curated lists (RDCLAK…) are ordinary playlists and a radio started from a playlist (RDAMPL + playlist ID) plays that inner playlist.

### `Sources/SorlSelfTest/DroppedLinkTests.swift`

- `DroppedLink.link(from:)` only accepts a candidate that is a link in its entirety; a paragraph that merely mentions a URL is refused rather than having the URL extracted.

### `Sources/SorlSelfTest/LinkParserTests.swift`

- `LinkParser` must classify only SoundCloud `/sets/` URLs as lists; a plain SoundCloud track stays `.other` so it isn't treated as a playlist.

## Consequences

Cache keys derived here are persisted everywhere; changing them orphans saved positions and caches.
