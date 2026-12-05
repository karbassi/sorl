# gh-pages

This branch is the Sorl website, served at https://sorl.ali.codes/. It shares no history with `main`, and nothing here builds or releases the app.

Edit by opening a PR into `gh-pages`. Preview with `python3 -m http.server 8123 --bind 127.0.0.1` in this folder, then open http://127.0.0.1:8123/.

The install commands under "Without Homebrew" must match `ToolCommands.ytdlpWithoutHomebrew` and `ToolCommands.denoWithoutHomebrew` in `Sources/SorlCore/ToolCommands.swift` on `main`. `assets/panel.svg` is `docs/panel.svg` from `main`, and `assets/panel-still.svg` is that file with its `<animate…/>` elements removed.
