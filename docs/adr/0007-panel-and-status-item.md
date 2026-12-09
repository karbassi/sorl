# 0007. Panel, status item and URL scheme

- Status: Accepted
- Date: 2026-12-08

## Context

Sorl is a menu bar app: an `NSStatusItem` opens a custom floating panel (`PanelController`) that uses Liquid Glass on macOS 26 and a material on 15. `AppDelegate.handle(_:)` exposes a `sorl://` URL scheme used by people and by CI.

## Decisions

### `Sources/Sorl/AppDelegate.swift`

- AppDelegate builds every service in applicationWillFinishLaunching, not didFinishLaunching, because Launch Services can deliver application(_:open:) before didFinishLaunching; URLs arriving before isReady are queued in pendingURLs and replayed.

### `Sources/Sorl/PanelController.swift`

- GlassPanel is a borderless, non-activating NSPanel that overrides canBecomeKey to true (and canBecomeMain false) so its text fields can take keyboard focus without activating the app.
- PanelState.showSettings/setDrawer animate page switches through transition(), which uses completionCriteria .removed so PanelController.pageTransitionEnded fires only once the exiting page is really gone; the window's shrink animation depends on that window.
- PanelController.shadowInsets is a transparent margin around the glass that holds the custom soft shadow; the window is that much larger than the content, so all geometry converts via windowSize/windowFrame/glassRect.
- PanelController.container holds the shadow, surface and SwiftUI views laid out with constraints internally, but its own frame is set by hand in setPanelFrame and never by Auto Layout, keeping constraints from resizing the window.
- PanelController.pageSpring is the page slide's curve and animateFrame uses the same spring for the window shrink, so the panel's bottom edge moves with the sliding sheet.
- In PanelController.init, panel.isFloatingPanel must be set before panel.level because setting isFloatingPanel resets the level to .floating, which would undo .popUpMenu.
- PanelController sets panel.hasShadow = false because the window-server shadow hugs the window rectangle and showed a thin box around the rounded corners; PanelShadowView draws a shadow following the rounded glass instead.
- PanelController.show switches pages with animations disabled when the panel wasn't visible, since it fades in anyway; this makes the window size correct from the first frame instead of sliding.
- PanelController.hide's fade-out completion checks isVisible before orderOut, so a show() during the fade wins instead of the stale completion hiding the freshly shown panel.
- PanelController.contentSizeChanged is called by PanelRoot whenever a page's size changes and repositions the window so its top edge stays anchored under the status item.
- PanelController.contentSizeChanged grows the window immediately so an entering page has room to slide in, but animates shrinking on the page spring during a transition so the bottom edge follows the exiting sheet, which stays fixed-height, top-anchored and clipped by the glass.
- PanelController.animateFrame clamps the spring value at 1 rather than following the overshoot, because an overshooting window frame would clip the page below.
- PanelController.targetFrame treats a status item with no visible window or off every screen (crowded menu bar or a menu bar manager) as absent and opens the panel at the top right of the main screen instead of off-screen.
- PanelController.targetFrame caps the top at the menu bar height below screen top because with auto-hide menu bar the status item sits above the screen and visibleFrame spans the full screen; the glass must stay below where the bar lives either way.
- PanelController.rebuildBackdrop makes the window's content view a plain, constraint-free view and puts the constrained hierarchy in a hand-framed container, because NSGlassEffectView and SwiftUI bring Auto Layout that double-applies autoresizing masks and whose priority-750 glass content demands outrank the window's 500 size-keeping priority, letting AppKit resize the window on its own.
- PanelController.rebuildBackdrop places the NSHostingView beside the glass surface rather than inside NSGlassEffectView.contentView, which takes over its content's layout; the glass uses the stock style with no tint so it follows light/dark, Increase Contrast and Reduce Transparency.
- PanelController.makeSurface uses NSGlassEffectView on macOS 26 and falls back to an NSVisualEffectView with .popover material on macOS 15, which has no glass view; both follow light/dark, Increase Contrast and Reduce Transparency.
- PanelController's local mouse monitor hides the panel on clicks in the transparent shadow margin, since that margin belongs to the window but not to the visible panel; hit-testing uses glassRect.
- PanelController.handleKey forwards Cmd-V/C/X/A/Z to the first responder itself because the app is never active, so the main menu's key equivalents don't reach the panel's text fields; it also owns the panel's playback keys.
- PanelController.handleKey ignores the plain Space/arrow playback keys when a text field is first responder or Full Keyboard Access is on, where Space presses the focused control and arrows move within it.
- PanelShadowView cuts its shadow out under the glass with an even-odd mask so the glass backdrop doesn't sample the shadow, and returns nil from hitTest so it never takes clicks.

### `Sources/Sorl/StatusItemController.swift`

- StatusItemController.installLinkDrop registers the status item's window for drags and sets itself as window delegate, since NSWindow forwards NSDraggingDestination to its delegate; a drop plays the link and Option adds it to the end of Up next.
- StatusItemController.droppedLink collects candidates in priority order (web URLs, then .webloc files read from disk, then plain text) and lets DroppedLink pick the first playable one.
- StatusItemController reads the drag pasteboard (and any .webloc off disk) once in draggingEntered and caches it in dragLink, since draggingUpdated fires on every mouse move.
- StatusItemController.installScrollVolume adjusts volume on scroll over the icon and undoes isDirectionInvertedFromDevice so up is always louder regardless of the natural-scrolling setting, flashing the level beside the icon.
- StatusItemController's scroll-volume monitor drops events with a momentum phase so trackpad momentum doesn't keep changing the volume after the fingers lift.
- StatusItemController.showMenu sets menu.autoenablesItems = false because otherwise AppKit ignores the explicit isEnabled values on its items.
- StatusItemController.showMenu enables Previous with the same rule as the panel's previous button: there is something to go back to or the current track is 3 s or more in (restart).
- StatusItemController.updateIcon shows the current chapter title instead of the track title when one exists, since in a DJ mix the chapter is the song playing.
- StatusItemController.updateIcon sets the status item's length, title and image only when they actually change, because setting them unconditionally relayouts the whole menu bar.
- StatusItemController.icon caches glyphs because the scroll-volume readout would reload one per tick; they ship as 18 pt template SVGs in Contents/Resources/MenuBar, with a system symbol fallback for a bare swift run without a bundle.

### `Sources/Sorl/Support/MainMenu.swift`

- MainMenu.install sets a minimal main menu with Quit and Edit items so Cmd-Q/V/C/X/A/Z have targets inside the panel even though the app never activates.

### `Sources/Sorl/Support/Updater.swift`

- Updater.checkNow calls NSApp.activate() first because an accessory app's windows otherwise open behind the frontmost app.

### `Sources/Sorl/Views/PanelRoot.swift`

- PanelRoot gives the Settings and drawer pages zIndex 1 so they stay above the player as it fades back in, keeping the sheet's drop-down exit visible.
- PanelRoot gives the Settings and drawer pages zIndex 1 so they stay above the player as it fades back in, keeping the sheet's drop-down exit visible.
- PanelRoot pins its ZStack to the top because the window is sized to the page; any transient size mismatch then shows at the bottom, not the top under the icon.
- PanelRoot puts the background behind the ZStack (as a sibling it drew over the outgoing page and blanked the panel as a sheet opened) and disables animation on it and the mask so they follow the window immediately, leaving no bare glass at the bottom while a sheet rises.

## Consequences

Panel changes need visual verification on both macOS 15 and 26 (see CLAUDE.md). The URL scheme is used by CI's Sequoia launch check, so commands must stay stable.
