# Changelog

Every PR merged into `main` is released automatically; `.github/workflows/auto-release.yml` adds its section here.

## [v1.11.1](https://github.com/karbassi/sorl/releases/tag/v1.11.1) - 2026-12-14

- Find yt-dlp without starting your login shell ([#62](https://github.com/karbassi/sorl/pull/62))
  - Sorl now finds yt-dlp without starting your login shell, so checking for it is quicker and your shell setup can't slow it down.
  - If yt-dlp lives somewhere unusual, set its location in Settings.

## [v1.11.0](https://github.com/karbassi/sorl/releases/tag/v1.11.0) - 2026-12-09

- Save tracks that have no listed length for offline play ([#60](https://github.com/karbassi/sorl/pull/60))
  - Tracks whose length a site doesn't list can now be saved for offline play, like any other track.
  - Internet radio stations are never saved, so they don't use your data or disk space in the background.

## [v1.10.1](https://github.com/karbassi/sorl/releases/tag/v1.10.1) - 2026-12-09

- Refresh expired SoundCloud links before replaying them ([#59](https://github.com/karbassi/sorl/pull/59))
  - SoundCloud tracks now know when their links expire, so Sorl fetches a fresh one instead of trying a stale link.

## [v1.10.0](https://github.com/karbassi/sorl/releases/tag/v1.10.0) - 2026-12-09

- Save SoundCloud and other non-YouTube tracks for offline replay ([#57](https://github.com/karbassi/sorl/pull/57))
  - SoundCloud tracks, and those from Bandcamp and other sites, now save for next time like YouTube ones. Once a track has played for a little while, replaying it starts at once and works without the network.

## [v1.9.0](https://github.com/karbassi/sorl/releases/tag/v1.9.0) - 2026-12-04

- Download Sorl as a disk image ([#39](https://github.com/karbassi/sorl/pull/39))
  - Prefer not to use Homebrew? Download Sorl.dmg from the latest release on GitHub, open it, and drag Sorl to Applications.
  - Sorl doesn't include yt-dlp or deno. The README's "Without Homebrew" section has the two Terminal commands to install them yourself.

## [v1.8.0](https://github.com/karbassi/sorl/releases/tag/v1.8.0) - 2026-12-03

- Show yt-dlp and deno fix commands that work without Homebrew ([#36](https://github.com/karbassi/sorl/pull/36))
  - When yt-dlp is missing or out of date, Settings shows the command that fits how it's installed on your Mac: Homebrew's if you use it, or yt-dlp's own updater if you don't.
  - Without Homebrew, Settings shows the Terminal commands to install yt-dlp and deno yourself, and Sorl finds them on its own.

## [v1.7.0](https://github.com/karbassi/sorl/releases/tag/v1.7.0) - 2026-12-01

- Play SoundCloud links and sets ([#31](https://github.com/karbassi/sorl/pull/31))
  - Paste a SoundCloud track and Sorl plays its audio, with the title, uploader and cover art — the same as a YouTube link.
  - Paste a SoundCloud set and it fills Up next and plays through, one track after another.
  - A small cloud marks SoundCloud tracks (and a globe marks other sites) in your lists and the player, so you can tell them from YouTube at a glance.

## [v1.6.0](https://github.com/karbassi/sorl/releases/tag/v1.6.0) - 2026-11-27

- Update Sorl from inside the app ([#29](https://github.com/karbassi/sorl/pull/29))
  - Sorl checks for a new version once a day and asks before installing it. Updates come from Sorl's GitHub releases and are signed, so a tampered download is refused.
  - Check any time from Settings → Updates (Check now), or from Check for Updates… in the menu bar icon's menu.
  - Installed 1.5.1 or earlier? Update once with `brew upgrade sorl` or a download from this page. From 1.6.0 on, Sorl updates itself.

## [v1.5.1](https://github.com/karbassi/sorl/releases/tag/v1.5.1) - 2026-11-27

- Get other Macs' changes sooner right after turning on iCloud sync ([#28](https://github.com/karbassi/sorl/pull/28))
  - Changes from your other Macs now arrive right away after you turn on iCloud sync, instead of after the next relaunch or a few minutes' wait.

## [v1.5.0](https://github.com/karbassi/sorl/releases/tag/v1.5.0) - 2026-11-26

- Sync Saved and keyboard shortcuts with iCloud ([#26](https://github.com/karbassi/sorl/pull/26))
  - Keep Saved and your keyboard shortcuts the same on every Mac signed in to your iCloud account. Turn it on in Settings → iCloud; it's off until you do.
  - Turning it on merges this Mac's Saved with what's already in iCloud, so nothing is lost.
  - Everything synced is encrypted and stays in your private iCloud database.

## [v1.4.0](https://github.com/karbassi/sorl/releases/tag/v1.4.0) - 2026-11-26

- Reset a changed shortcut to its default from Settings ([#24](https://github.com/karbassi/sorl/pull/24))
  - A changed keyboard shortcut now shows a ↺ button in Settings. Click it to go back to the default.
- Drop the Next and Previous shortcuts; the media keys cover them ([#25](https://github.com/karbassi/sorl/pull/25))
  - Settings now has three shortcuts: Show Sorl (⌃⌥Y), Play or pause (⌃⌥P) and Change speed (⌃⌥S).
  - Use the media keys to skip forward and back.

## [v1.3.1](https://github.com/karbassi/sorl/releases/tag/v1.3.1) - 2026-11-26

- Sign and notarize releases with Developer ID ([#23](https://github.com/karbassi/sorl/pull/23))
  - Sorl is now signed and notarized by Apple, so it opens without a Gatekeeper warning.
  - macOS may ask you to approve Open at login again, because the app's signature changed.

## [v1.3.0](https://github.com/karbassi/sorl/releases/tag/v1.3.0) - 2026-11-24

- Show cached artwork on a page's first frame ([#8](https://github.com/karbassi/sorl/pull/8))
  - Artwork shows straight away when you open the drawer or Settings, instead of popping in.
- Hide the cache band once the track is fully downloaded ([#9](https://github.com/karbassi/sorl/pull/9))
  - Once a video is fully downloaded, the gray band behind the scrubber goes away. The blue ⤓ shows it's saved.
- Slide Settings and the drawer from the bottom ([#10](https://github.com/karbassi/sorl/pull/10))
  - Settings and the drawer both rise from the bottom and drop back down, so the panel moves one way.
- Shrink the panel with the sheet's drop ([#11](https://github.com/karbassi/sorl/pull/11))
  - Closing Settings or the drawer shrinks the panel along with the sheet, with no empty gap or snap.
- Keep the panel solid while a sheet rises ([#12](https://github.com/karbassi/sorl/pull/12))
  - Opening Settings or the drawer no longer flashes a pale, empty panel first.
- Share Up next with the system Now Playing queue ([#13](https://github.com/karbassi/sorl/pull/13))
  - Now Playing widgets that show what's coming up can now list Sorl's Up next.
- Expose repeat, save and chapters to Now Playing ([#17](https://github.com/karbassi/sorl/pull/17))
  - Control Center and other Now Playing controllers can change repeat, save the current video, and show which chapter you're in.
- Pause playback when the default output device changes ([#18](https://github.com/karbassi/sorl/pull/18))
  - Sorl pauses when your headphones or AirPods disconnect, instead of carrying on through the speakers.
  - Plugging headphones in, or picking another output in Sound settings, keeps playing.
- Play a link dropped on the menu bar icon ([#19](https://github.com/karbassi/sorl/pull/19))
  - Drag a link onto the menu bar icon to play it: from a browser's address bar, a link in a page, or a `.webloc` file.
  - Hold Option as you drop to add it to the end of Up next instead.

## [v1.2.0](https://github.com/karbassi/sorl/releases/tag/v1.2.0) - 2026-11-23

- Run on macOS 15 Sequoia ([#7](https://github.com/karbassi/sorl/pull/7))
  - Sorl now runs on macOS 15 Sequoia as well as macOS 26. On Sequoia the panel uses the standard popover material instead of Liquid Glass.

## [v1.1.0](https://github.com/karbassi/sorl/releases/tag/v1.1.0) - 2026-11-22

- Replace the README screenshot with the Sorl panel ([#5](https://github.com/karbassi/sorl/pull/5))
- Show the audio cache in the scrubber ([#6](https://github.com/karbassi/sorl/pull/6))
  - A faint band behind the scrubber shows how much of the video is saved.
  - A gray ↓ means it's still downloading; a blue ⤓ means it's saved and plays offline.

## [v1.0.0](https://github.com/karbassi/sorl/releases/tag/v1.0.0) - 2026-11-22

- Rename Undertone to Sorl and migrate Undertone's data ([#1](https://github.com/karbassi/sorl/pull/1))
  - Undertone is now Sorl. On first launch, Sorl brings over Undertone's settings, keyboard shortcuts and downloaded audio.
  - Turn Open at login on again in Settings.
  - Links now use `sorl://`; `undertone://` links no longer work.
- Use the Sorl app icon and menu bar glyphs ([#2](https://github.com/karbassi/sorl/pull/2))
  - New app icon, and a menu bar icon that shows when Sorl is idle, loading, playing or paused.
- Rename the README and LICENSE to Sorl, with credit to Undertone ([#3](https://github.com/karbassi/sorl/pull/3))
- Point CI, the release workflow and the docs at Sorl ([#4](https://github.com/karbassi/sorl/pull/4))
