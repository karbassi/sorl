# gh-pages

This branch is the Sorl website, served at https://sorl.karbassi.com/. It shares no history with `main`, and nothing here builds or releases the app.

Edit by opening a PR into `gh-pages`. Preview with `python3 -m http.server 8123 --bind 127.0.0.1` in this folder, then open http://127.0.0.1:8123/.

The install commands under "Without Homebrew" must match `ToolCommands.ytdlpWithoutHomebrew` and `ToolCommands.denoWithoutHomebrew` in `Sources/SorlCore/ToolCommands.swift` on `main`. `assets/panel.svg` is `docs/panel.svg` from `main`, and `assets/panel-still.svg` is that file with its `<animate…/>` elements removed. `assets/panel-dark.svg` and `assets/panel-still-dark.svg` are those two with their dark `@media` block always on, made by replacing `@media (prefers-color-scheme: dark)` with `@media all`. Safari doesn't follow dark mode inside an SVG shown through `<img>`, so `index.html` picks the dark files with `<source media>`. `changelog/index.html` is generated between its `<!-- changelog:start -->` and `<!-- changelog:end -->` markers by `.github/workflows/changelog-page.yml` on `main` after each release; edit everything else by PR, never that part. The job pushes as `github-actions[bot]`, so branch protection or a ruleset on `gh-pages` would stop it.
