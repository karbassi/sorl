# 0008. UI kit and views

- Status: Accepted
- Date: 2026-12-08

## Context

The SwiftUI views under `Sources/Sorl/Views` share small components (rows, badges, toasts, hover reveals, scrolling lists) whose layout works around SwiftUI-in-a-panel quirks.

## Decisions

### `Sources/Sorl/Player/ArtworkLoader.swift`

- ArtworkLoader (Sources/Sorl/Player/ArtworkLoader.swift) keeps thumbnails in a small in-memory NSCache only (count limit 20) by design; it is not meant to be a persistent or large artwork cache.

### `Sources/Sorl/Views/Drawer/DrawerPage.swift`

- DrawerPage sets the toast bottomInset to 62 on Up next so toasts sit above its pinned paste field, and 16 on other tabs (just above the drawer edge).

### `Sources/Sorl/Views/Kit/HoverReveal.swift`

- HoverTracker uses an NSTrackingArea with .activeAlways because SwiftUI's .onHover can miss events in the non-activating NSPanel while Sorl is inactive; views use onPanelHover instead of onHover.
- HoverTracker.TrackingView.updateTrackingAreas checks the current pointer position because a view that appears under a resting pointer gets no mouseEntered.
- View.revealed hides hover controls by opacity (and hit testing) only, never by removing them, so row layout never shifts; the fade is dropped under Reduce Motion.

### `Sources/Sorl/Views/Kit/ListRow.swift`

- ListRow is focusable only when Full Keyboard Access is on, like other macOS lists; otherwise the panel would focus and highlight the first row every time it opens.
- ListRow's accessibilityLabel includes the source name because the row uses accessibilityElement(children: .ignore), so VoiceOver can't reach the SourceBadge decoration.
- ListRow's RowActions exposes accessibility actions mirroring the hover controls (add, remove, move up/down) so nothing depends on a mouse.

### `Sources/Sorl/Views/Kit/PanelStyle.swift`

- PanelStyle holds the Panel v2 tokens from docs/design/panel-v2/README.md: light mode is as designed and dark mode is derived from system colors.
- PanelStyle.playerHeight is the player at rest; PanelRoot grows it by bannerHeight + 8 while the ProblemBanner shows.
- PanelStyle.dynamic builds colors on NSColor(name:dynamicProvider:) so they resolve per view appearance, not per process, which the demo harness's forced appearance and mixed-appearance windows rely on.

### `Sources/Sorl/Views/Kit/SourceBadge.swift`

- MediaSource(url:) maps a missing or unparseable URL to .unknown, not .other, so it shows no badge (e.g. a now-playing header mid-resolve before the track exists), matching ListRow.sourceURL's nil = no badge contract.
- MediaSource(url:) matches a registered domain or a real subdomain, never an arbitrary suffix, so evil-soundcloud.com isn't SoundCloud; it classifies YouTube by host so channel/@handle pages (parsed as .other) still get no badge.

### `Sources/Sorl/Views/Kit/Thumbnail.swift`

- Thumbnail stores its fetched image together with the URL it was fetched for and only shows it when the URL still matches, so a reused view never shows a stale image for a new item.
- Thumbnail reads ArtworkLoader's cache synchronously in body, not only in .task, because .task runs after the first frame and a page sliding in would show the placeholder then pop the art mid-slide.

### `Sources/Sorl/Views/Kit/Toast.swift`

- ToastCenter.showUndo: running Undo dismisses the toast without a follow-up confirmation, because the reverted change itself is the feedback.

### `Sources/Sorl/Views/Player/PlayerScrubber.swift`

- PlayerScrubber.inset (13pt, half the knob width) insets the track inside the 300pt row so the knob never overflows the row at either end.
- In PlayerScrubber, fractions 0 and 1 map to the row's own edges rather than the inset track ends, so a full cache/buffer band renders as a full-width capsule.
- RestMarks shows non-default repeat/speed as small accent marks only at rest and fades them out on hover, because the revealed footer then shows the real controls.

### `Sources/Sorl/Views/Player/PlayerView.swift`

- PlayerView reveals secondary controls (star, +/-15, knob, footer, Up next +) on hover or keyboard focus by opacity only, so nothing in the layout shifts.

### `Sources/SorlCore/TimeFormat.swift`

- TimeFormat.remaining prefixes remaining time with U+2212 MINUS SIGN, as Music and QuickTime do, not a hyphen.

## Consequences

Visual changes need screenshots in light and dark mode.
