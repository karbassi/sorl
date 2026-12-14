# 0010. yt-dlp integration

- Status: Accepted
- Date: 2026-12-08

## Context

Sorl shells out to yt-dlp (and deno for YouTube's JS challenges) to resolve links into stream URLs and metadata. yt-dlp's output, failures and versions vary, and the tools may live in several places.

## Decisions

### `Sources/Sorl/Player/PlayerEngine.swift`

- PlayerEngine keeps speculative resolves (clipboard warm-up, next-entry prefetch) in backgroundResolves keyed by cache key so a user resolve of the same link awaits the in-flight task instead of spawning a second yt-dlp process.
- PlayerEngine.open(_:mode:) cancels every background warm-up or prefetch except one for the link being opened, since they are wasted yt-dlp work once the user picks something else.
- PlayerEngine.openPlaylist falls back to playing the seed video alone (keeping Up next) when listing a Mix fails, because Mix listing can fail where the video itself plays; earlier code kept acting on the previous playlist.
- PlayerEngine.openPlaylist treats a Mix listing with one or fewer entries as no Mix, because YouTube has Mixes only for some videos and yt-dlp then returns just the video; it plays the video alone with a notice.
- PlayerEngine.warm skips a link whose warm-up failed in the last 10 minutes (failedWarmKeys), so a private video left on the clipboard does not spawn yt-dlp on every panel open.
- PlayerEngine.backgroundResolve runs at most one speculative yt-dlp at a time and never alongside a user resolve, caching successful results in the stream cache.

### `Sources/Sorl/Player/YTDLPService.swift`

- ToolStatus.isUsable treats .outdated as usable because YouTube often keeps working for a while after a breaking change, so an old yt-dlp should still be allowed to try.
- YTDLPService.simulatedCommands and simulatedDenoMissing are set only by the sorl://demo harness (tools=...); nil and false mean real detection is used.
- YTDLPService.recheck cancels and replaces any in-flight probe task so readyClient() waits for the newest result and repeated Recheck clicks never run concurrent probes.
- Callers should use YTDLPService.readyClient(), which awaits the initial probe, so a link opened right after launch waits for yt-dlp detection instead of failing as 'not installed'.
- YTDLPService.commands offers Homebrew install/update commands when yt-dlp came from Homebrew (or isn't installed but Homebrew is), and yt-dlp's own commands otherwise, so updates go through the same channel that installed it.
- YTDLPService.refresh reuses a cached probe (path, deno, version) younger than 24 h so a normal launch, including launch-at-login, spawns no processes; Recheck, a path override, an outdated cached version or a stale probe bypass it.
- YTDLPService.refresh returns silently on cancellation because a newer probe (from recheck) superseded it; reporting .broken would clobber the newer result.
- YTDLPService builds its search PATH from ToolPaths.candidateDirectories, ToolPaths.systemPATH (/etc/paths and /etc/paths.d, as path_helper reads them) and the app's own PATH, and launches no shell: a login-shell probe ran the user's dotfiles, could hang, and missed non-zsh shells. Tools in other places are reached through the path override in Settings.

### `Sources/Sorl/Settings/AppSettings.swift`

- AppSettings caches the last successful yt-dlp probe (path, deno, version, time) so a normal launch spawns no processes.

### `Sources/Sorl/Views/Kit/ProblemBanner.swift`

- ProblemBanner.problem checks yt-dlp status before the engine's load error, since a failed load usually follows from a yt-dlp problem and Fix is the useful action.

### `Sources/SorlCore/MediaLink.swift`

- MediaLink.Kind.other is handed to yt-dlp unchanged but restricted to site-specific extractors, so a link only the generic extractor would try is reported as YTDLPFailure.unsupported rather than downloaded and scraped.

### `Sources/SorlCore/PlaylistEntry.swift`

- PlaylistEntry.isAvailable detects private, deleted and unavailable videos by YouTube's placeholder titles ("[Private video]" etc.) because flat-playlist output lists them with no other marker.
- PlaylistEntry.decodeLines skips malformed NDJSON lines from yt-dlp --flat-playlist rather than failing the whole playlist, so one odd entry never blocks the queue.

### `Sources/SorlCore/ProcessRunner.swift`

- SystemProcessRunner (ProcessRunner.swift) accumulates output via readability handlers instead of a blocking read-to-EOF, because a grandchild such as deno can inherit the pipe and keep it open after yt-dlp is killed; it kills on timeout or cancellation and skips the kill once the child has exited.
- SystemProcessRunner.run uses a buffered AsyncStream for the exit status because the termination handler can fire before the caller starts awaiting it.

### `Sources/SorlCore/ToolCommands.swift`

- ToolCommands (ToolCommands.swift) picks install/update commands by how yt-dlp is installed: Homebrew when it came from Homebrew (or brew can install it), pipx or MacPorts when from those, otherwise the standalone build and its own -U. Sorl bundles neither yt-dlp nor deno, and the type is pure so it is tested without the file system.
- ToolCommands.ytdlpWithoutHomebrew installs yt-dlp's standalone build into ~/.local/bin (a ToolPaths search dir), downloading beside the target then moving it so an existing symlink (pipx's) is replaced rather than written through, and uses no shell variables so it pastes into fish as well as zsh.
- ToolCommands.denoWithoutHomebrew relies on deno's installer putting it in ~/.deno/bin, which ToolPaths searches; -y skips the installer's prompts.
- ToolCommands.init detects the installer from the symlink-resolved yt-dlp path: Homebrew's bin/yt-dlp links into Cellar and pipx's into pipx/venvs, so the resolved path, not the search-path one, decides the update command.
- ToolCommands.init suggests `<path> -U` for any non-Homebrew, non-pipx, non-MacPorts yt-dlp: the standalone build updates itself, and a plain pip install refuses -U with a message pointing to pip, which is still the right next step.

### `Sources/SorlCore/ToolPaths.swift`

- ToolPaths (ToolPaths.swift) searches explicit directories for yt-dlp and deno because GUI apps launch with a bare PATH (/usr/bin:/bin:…).
- ToolPaths.environment starts from the current process environment, so variables like TMPDIR survive, and overrides only HOME, PATH, locale and colour settings.
- ToolPaths.candidateDirectories also lists MacPorts, Nix and the mise, pyenv and asdf shim directories at their default locations, since those are where a Python yt-dlp lands outside Homebrew and ~/.local/bin; MISE_DATA_DIR, PYENV_ROOT and similar are ignored because a GUI app doesn't see them.
- YTDLPService also searches the folders of the last cached yt-dlp and deno paths, so a tool found once stays found without a shell.

### `Sources/SorlCore/YTDLPClient.swift`

- YTDLPClient.jsRuntime passes deno's path via --js-runtimes so yt-dlp does not depend on PATH for YouTube's JavaScript challenges.
- YTDLPClient.formatSelector prefers audio-only AAC/MP3, then a progressive MP4, then anything, because AVPlayer cannot play Opus/WebM.
- YTDLPClient.fastClient is visionos, the fastest YouTube player client measured (about 5 s vs 8.5 s for the default set); resolve falls back to yt-dlp's default clients on failure.
- YTDLPClient.fastClientTimeout is 20 s: the fast client normally answers in 5-10 s, so past that it is treated as stuck and the default client set gets the remaining time.
- YTDLPClient.supportedExtractors is default,-generic so a page no real extractor supports (a news article, a blog) fails in about 2 s with "No suitable extractor found" instead of being downloaded and scraped for media.
- YTDLPClient.resolve retries with yt-dlp's own client rotation when the fast client fails with a retryable error or times out, so a hung fast client gets the same second chance.

### `Sources/SorlCore/YTDLPFailure.swift`

- YTDLPDiagnostics.classify maps "No suitable extractor found" (what --use-extractors default,-generic reports) and "Unsupported URL" (the generic extractor giving up) to YTDLPFailure.unsupported.
- YTDLPDiagnostics.classify checks availability first, then YouTube-changed signals (including HTTP 403/429, which yt-dlp prefixes with "Unable to download webpage"), then connectivity errors, then unknown; reordering would misclassify 403/429 as network errors.

### `Sources/SorlCore/YTDLPVersion.swift`

- YTDLPVersion parses yt-dlp's date versions (2026.08.19) and ignores the nightly suffix (2026.08.19.123456) by taking only the first three parts.

### `Sources/SorlSelfTest/ToolCommandsTests.swift`

- `ToolCommands` identifies Homebrew yt-dlp by its resolved Cellar path, since Intel Homebrew shares /usr/local with pip installs.
- `ToolCommands` picks the updater from the resolved path, so a link elsewhere on PATH into /opt/local is still updated with MacPorts.
- `ToolCommands.ytdlpWithoutHomebrew` downloads to a temp name and `mv -f`s it into ~/.local/bin, because that path may be pipx's symlink and `curl -o` would overwrite pipx's file.
- On a Homebrew Mac, a non-Cellar /usr/local yt-dlp (pip install) is updated with its own `-U`, which yt-dlp answers with its own pip hint.

### `Sources/SorlSelfTest/YTDLPTests.swift`

- `YTDLPDiagnostics.classify` maps "Requested format is not available" to outdated (a yt-dlp update fixes it) while a genuine "This video is not available" stays unavailable; substring matching on "not available" previously conflated them.
- `YTDLPDiagnostics.classify` treats a 403/429 inside "Unable to download webpage" as a blocked client (outdated, retryable with yt-dlp's default clients), not a connectivity problem.
- The unsupported-site stderr in YTDLPDiagnosticsTests is what yt-dlp 2026.10 prints with `--use-extractors default,-generic` when no real extractor handles a page.
- `YTDLPDiagnostics.classify` treats the generic extractor's "Unsupported URL" the same as "No suitable extractor": the site is unsupported.
- `YTDLPClient` caps the visionos fast-client attempt at `fastClientTimeout` so a hang leaves most of the overall timeout for the default-clients fallback.
- `YTDLPClient.resolve` runs non-YouTube links once with `--use-extractors default,-generic`, so unsupported sites fail fast instead of falling to the generic extractor.

## Consequences

Changes to arguments, parsing or failure mapping need checking against the fixtures in `YTDLPTests` and a real resolve.
