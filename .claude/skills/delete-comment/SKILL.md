---
name: delete-comment
description: Audit and delete code comments in Sorl. Categorise every comment as tautology, stale, excuse or decision record; delete tautologies and stale ones, file a GitHub issue for each excuse, move decision records into docs/adr/, then lower the comment ratchet. Use for "/delete-comment", "delete comments", "comment audit", or when `mise run lint` fails because a file gained comments. Optional argument: a path or glob to limit the pass (default: every file still in .comment-baseline.json).
---

# /delete-comment

Comments are banned in Sorl (see `docs/adr/0001-no-code-comments.md`). `scripts/lint-comments.py` enforces it with a per-file ratchet in `.comment-baseline.json`: a file may never gain comment lines, and the baseline must be lowered whenever it loses them. This skill removes the comments that are still there.

## 1. Inventory

```bash
python3 -I scripts/lint-comments.py --list > "$(mktemp -d)/comments.jsonl"
```

Write it to your session scratchpad if you have one, otherwise a `mktemp -d` directory as above (note its path). Each line is one comment block (comments on consecutive lines merged): `{file, line, end_line, text}`. Limit to the argument's paths if one was given. Comments a tool reads (a shebang on line 1, `swift-tools-version`, `shellcheck`, `swiftlint:`, `noqa`, `type: ignore`, the `# vX.Y.Z` after a SHA-pinned GitHub Action) are never listed.

## 2. Categorise

Judge every block against the code around it — read the whole file, and grep before calling anything stale. Exactly one category each:

| Category | Meaning | Action |
|---|---|---|
| Tautology | Repeats what names, types, the signature or the next line already say | Delete |
| Stale | Names code, behaviour, files or numbers that no longer exist or are no longer true | Delete |
| Excuse | Lets a hacky implementation stay (fixed sleeps, timed re-checks, swallowed errors, duplicated logic, "can't because") when a proper fix exists | Delete and file an issue |
| Decision record | An important, non-obvious why: a platform quirk that forces the code, an invariant that's easy to break, an option that was tried and rejected | Move into an ADR, then delete |

Be strict. A doc comment that paraphrases its declaration is a tautology. If a block mixes a tautology with a real why, it's a decision record and only the why moves.

For more than ~150 blocks, split the files across parallel subagents (one per area: player, sync, views, core, tests, tooling), give each the table above, and have each write a JSON array of `{id, category, reason, issue?, topic?, decision?}` to the scratchpad. Spot-check a sample of each agent's tautology and stale calls yourself before deleting anything.

## 3. Act

- **Decision records:** group by topic and add them to the matching ADR in `docs/adr/` (`docs/adr/README.md` is the index). Append to an existing ADR's Decisions list when the topic exists; otherwise create `docs/adr/NNNN-topic.md` from `docs/adr/template.md` with the next number and add it to the index. Name the file and the type or function each decision applies to, never line numbers. No hard-wrapped lines.
- **Excuses:** one issue each with `gh issue create --label bug` (or `enhancement`): what the hack is (file + symbol), why it's fragile, what a proper fix looks like. Check `gh issue list --search` first so you don't file a duplicate.
- **Delete:** pass every block's `file:line` (the block's first line) to the stripper. It removes the block, trims trailing comments, and tidies the blank lines it leaves:

```bash
python3 -I scripts/lint-comments.py --strip Sources/Sorl/Foo.swift:12 Sources/Sorl/Foo.swift:40 ...
```

Strip from the bottom of the list up or all in one call; line numbers are read before anything moves, per file.

## 4. Ratchet and verify

```bash
mise run lint -- --update
swift build --product Sorl 2>&1 | grep -E "error|warning: " | grep -v Vendor
mise run test
mise run lint
```

`--update` only ever lowers counts; it refuses if any file gained comments. Commit the baseline with the deletions.

## 5. Ship

One PR, labelled `skip-release` (users can't see it). Title like "Delete N code comments and move decisions into ADRs". The body lists counts per category, the ADRs added or extended, and the issues filed (as `karbassi/sorl#N` links). Report to Ali: counts per category, lines shed, issues filed, what's left in the baseline.

## When the lint fails on a PR

Someone added a comment. Don't raise the baseline (`--update` won't, on purpose). Delete the comment: rename or extract until the code says it, put the why in the PR description, or, if it's a lasting decision, add it to an ADR.
