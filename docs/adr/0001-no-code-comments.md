# 0001. No code comments

- Status: Accepted
- Date: 2026-12-08

## Context

An audit of every comment in Sorl (973 blocks, 1,352 lines in 104 files) found four kinds: tautologies that repeat the code, stale notes about code that had since changed, excuses that let a fragile workaround stay, and decision records explaining a non-obvious why. Only the last kind carried information, and it was scattered across files where nobody looking at the design as a whole would find it. Tautologies and stale comments cost reading time and drift out of date silently; excuses make a workaround look settled, so it gets copied.

## Decisions

- **Comments are banned in tracked source.** Swift, shell, Python, YAML and TOML outside `Vendor/`. Names, types and small functions say what code does. The reason for a change goes in its commit and PR.
- **Lasting decisions live in ADRs.** `docs/adr/`, one file per area, indexed in `docs/adr/README.md`. Each decision names the file and type or function it applies to, so it can be found from either direction.
- **Workarounds get issues, not comments.** A comment explaining why a hack is acceptable becomes a GitHub issue to fix the hack.
- **A ratchet enforces it.** `scripts/lint-comments.py` counts comment lines per file against `.comment-baseline.json` and runs in CI (`Comment ratchet` in `.github/workflows/ci.yml`) and as `mise run lint`. A file may never gain comment lines; when it loses them the baseline must be lowered in the same PR (`mise run lint -- --update`, which refuses to raise a count). New files start at zero.
- **Tool directives are exempt.** A shebang on line 1, `swift-tools-version`, `shellcheck`, `swiftlint:`, `noqa`, `type: ignore`, and the `# vX.Y.Z` after a GitHub Action pinned to a commit SHA are read by tools (or by whoever bumps the pin), not prose. Python docstrings are strings, not comments, and are not counted. Extensionless files with a python or shell shebang are checked too, as are untracked files that aren't ignored.
- **Raising the baseline is a reviewed exception.** `--update --allow-raise` exists for adding a new kind of directive; the PR must say why.
- **The audit is repeatable.** The `/delete-comment` skill (`.claude/skills/delete-comment/SKILL.md`) runs the same categorise-and-act pass on whatever the baseline still holds.

## Consequences

Reviewers no longer see inline explanations next to tricky code; they have to check the ADR for the area. When a decision in an ADR stops being true, update or supersede the ADR in the same PR as the code change. The lexer in `scripts/lint-comments.py` understands Swift strings, raw strings and interpolation, and Python via `tokenize`; for shell, YAML and TOML it treats `#` after whitespace and outside quotes as a comment, which could miscount a `#` inside a heredoc.
