#!/usr/bin/env python3
"""Ban code comments, with a ratchet for the ones that are still here.

Decisions belong in docs/adr/, the reasons for a change in its commit and PR, and everything else in names and
types. This script finds every comment in the tracked source files (Vendor/ excluded) and compares the number of
comment lines in each file with .comment-baseline.json:

    lint-comments.py            fail if a file has more comment lines than its baseline, or a file not in the
                                baseline has any; also fail if a file has fewer, so the baseline is lowered with it
    lint-comments.py --update   rewrite the baseline to today's counts (only ever lowers a count; refuses to raise one)
    lint-comments.py --update --allow-raise   the same, but may raise a count: only for a reviewed exception,
                                such as a new kind of tool directive, and say why in the PR
    lint-comments.py --list     print every comment block (comments on consecutive lines merged) as JSON lines
    lint-comments.py --strip FILE:LINE ...   delete the comment blocks that start on those lines

Files are picked by extension (.swift, .py, .sh, .yml, .yaml, .toml) or, without one, by a python or shell shebang;
untracked files that aren't ignored count too. A few comments are read by tools, not people, and are always allowed:
a shebang on line 1, `swift-tools-version`, `shellcheck`, `swiftlint:`, `noqa`, `type: ignore`, and the `# vX.Y.Z`
after a GitHub Action pinned to a commit SHA. Standard library only, Python 3.9+.
"""
import io
import json
import re
import subprocess
import sys
import tokenize
from pathlib import Path

ROOT = Path(subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=True).stdout.strip())
BASELINE = ROOT / ".comment-baseline.json"
HASH_SUFFIXES = {".sh", ".yml", ".yaml", ".toml"}
DIRECTIVE = re.compile(r"^(//\s*swift-tools-version|#\s*shellcheck\b|//\s*swiftlint:|#\s*noqa\b|#\s*type:\s*ignore)")
PINNED_ACTION = re.compile(r"uses:\s*\S+@[0-9a-f]{40}\s*$")
PIN_VERSION = re.compile(r"#\s*v\d[\w.-]*\s*$")


def language(name):
    suffix = Path(name).suffix
    if suffix == ".swift":
        return "swift"
    if suffix == ".py":
        return "python"
    if suffix in HASH_SUFFIXES:
        return "hash"
    if suffix:
        return None
    try:
        first = (ROOT / name).open(errors="replace").readline()
    except OSError:
        return None
    if re.match(r"#!.*\bpython", first):
        return "python"
    if re.match(r"#!.*\b(sh|bash|zsh)\b", first):
        return "hash"
    return None


def tracked_files():
    cmd = ["git", "ls-files", "--cached", "--others", "--exclude-standard"]
    out = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, check=True).stdout
    for name in sorted(set(out.splitlines())):
        if name.startswith("Vendor/") or not (ROOT / name).is_file():
            continue
        if language(name):
            yield name


def swift_comments(src):
    """(start offset, end offset) of each comment, from a lexer that knows strings, raw strings and interpolation."""
    spans, i, n = [], 0, len(src)
    stack = [("code", 0)]
    while i < n:
        mode, arg = stack[-1]
        if mode == "code":
            if src.startswith("//", i):
                j = src.find("\n", i)
                j = n if j < 0 else j
                spans.append((i, j))
                i = j
            elif src.startswith("/*", i):
                depth, j = 1, i + 2
                while j < n and depth:
                    if src.startswith("/*", j):
                        depth, j = depth + 1, j + 2
                    elif src.startswith("*/", j):
                        depth, j = depth - 1, j + 2
                    else:
                        j += 1
                spans.append((i, j))
                i = j
            else:
                m = re.compile(r'(#*)("""|")').match(src, i)
                regex = re.compile(r"(#+)/").match(src, i)
                if regex:
                    close = "/" + regex.group(1)
                    j = src.find(close, regex.end())
                    i = n if j < 0 else j + len(close)
                elif m and (m.group(1) or src[i] == '"'):
                    stack.append(("string", (len(m.group(1)), m.group(2))))
                    i = m.end()
                elif src[i] == "(" and arg is not None and len(stack) > 1:
                    stack[-1] = ("code", arg + 1)
                    i += 1
                elif src[i] == ")" and len(stack) > 1 and arg == 0:
                    stack.pop()
                    i += 1
                elif src[i] == ")" and len(stack) > 1:
                    stack[-1] = ("code", arg - 1)
                    i += 1
                else:
                    i += 1
        else:
            hashes, quote = arg
            close = quote + "#" * hashes
            escape = "\\" + "#" * hashes
            if src.startswith(close, i):
                stack.pop()
                i += len(close)
            elif src.startswith(escape + "(", i):
                stack.append(("code", 0))
                i += len(escape) + 1
            elif src.startswith(escape, i):
                i += len(escape) + 1
            else:
                i += 1
    return spans


def python_comments(src):
    spans, offsets, total = [], [], 0
    for line in src.splitlines(keepends=True):
        offsets.append(total)
        total += len(line)
    try:
        for tok in tokenize.generate_tokens(io.StringIO(src).readline):
            if tok.type == tokenize.COMMENT:
                start = offsets[tok.start[0] - 1] + tok.start[1]
                spans.append((start, start + len(tok.string)))
    except (tokenize.TokenError, SyntaxError) as error:
        raise ValueError(f"cannot tokenize: {error}") from error
    return spans


def hash_comments(src):
    """Shell, YAML and TOML: a # at the start of a line or after whitespace, outside quotes.

    A quote opens only where a word starts (so the apostrophe in `don't` is text), a backslash escapes the next
    character outside single quotes, and the body of a heredoc is text, not code.
    """
    spans, offset, heredoc = [], 0, None
    for line in src.splitlines(keepends=True):
        if heredoc:
            if line.strip() == heredoc:
                heredoc = None
            offset += len(line)
            continue
        quote, escaped, code = None, False, line
        for k, ch in enumerate(line):
            if escaped:
                escaped = False
            elif ch == "\\" and quote != "'":
                escaped = True
            elif quote:
                if ch == quote:
                    quote = None
            elif ch in "\"'" and (k == 0 or not line[k - 1].isalnum()):
                quote = ch
            elif ch == "#" and (k == 0 or line[k - 1] in " \t"):
                spans.append((offset + k, offset + len(line.rstrip("\n"))))
                code = line[:k]
                break
        opener = re.search(r"(?<!<)<<(?!<)-?\s*(['\"]?)([A-Za-z_]\w*)\1", code)
        if opener:
            heredoc = opener.group(2)
        offset += len(line)
    return spans


def comments(name):
    src = (ROOT / name).read_text()
    lexer = {"swift": swift_comments, "python": python_comments, "hash": hash_comments}[language(name)]
    try:
        spans = lexer(src)
    except ValueError as error:
        sys.exit(f"{name}: {error}")
    found = []
    for start, end in spans:
        text = src[start:end]
        line = src.count("\n", 0, start) + 1
        before = src[src.rfind("\n", 0, start) + 1 : start]
        if line == 1 and text.startswith("#!") or DIRECTIVE.match(text):
            continue
        if PIN_VERSION.match(text) and PINNED_ACTION.search(before):
            continue
        found.append({"file": name, "line": line, "end_line": line + text.count("\n"), "text": text})
    return src, spans, found


def comment_lines(found):
    return len({ln for c in found for ln in range(c["line"], c["end_line"] + 1)})


def counts():
    result = {}
    for name in tracked_files():
        n = comment_lines(comments(name)[2])
        if n:
            result[name] = n
    return result


def blocks(found):
    """Merge comments on consecutive lines into one block, the unit a person reads and the skill judges."""
    merged = []
    for c in found:
        last = merged[-1] if merged else None
        if last and c["line"] == last["end_line"] + 1:
            last["end_line"] = c["end_line"]
            last["text"] += "\n" + c["text"]
            last["parts"].append(c)
        else:
            merged.append({**c, "parts": [c]})
    return merged


def strip(targets):
    by_file = {}
    for t in targets:
        name, _, line = t.rpartition(":")
        by_file.setdefault(name, set()).add(int(line))
    for name, lines in by_file.items():
        if not (ROOT / name).is_file() or not language(name):
            sys.exit(f"{name}: not a file this lint checks")
        src, _, found = comments(name)
        chosen = [b for b in blocks(found) if b["line"] in lines]
        missing = lines - {b["line"] for b in chosen}
        if missing:
            sys.exit(f"{name}: no comment block starts on line(s) {sorted(missing)}")
        doomed = [part for b in chosen for part in b["parts"]]
        out = src.splitlines(keepends=True)
        for c in sorted(doomed, key=lambda c: -c["line"]):
            first, last = c["line"] - 1, c["end_line"] - 1
            first_text, last_text = c["text"].split("\n")[0], c["text"].split("\n")[-1]
            head = out[first][: out[first].rfind(first_text)]
            after = out[last].rstrip("\n")
            after = after[after.rfind(last_text) + len(last_text) :]
            merged = (head + after).rstrip()
            newline = "\n" if out[last].endswith("\n") else ""
            if merged.strip():
                out[first : last + 1] = [merged + newline]
            else:
                out[first : last + 1] = []
                prev = out[first - 1].strip() if first > 0 else ""
                nxt = out[first].strip() if first < len(out) else ""
                if first < len(out) and nxt == "" and (prev == "" or prev.endswith("{") or first == 0):
                    del out[first]
                elif first > 0 and prev == "" and (nxt.startswith("}") or first == len(out)):
                    del out[first - 1]
        (ROOT / name).write_text("".join(out))


def main(argv):
    if argv[:1] == ["--list"]:
        for name in tracked_files():
            for b in blocks(comments(name)[2]):
                print(json.dumps({k: v for k, v in b.items() if k != "parts"}))
        return 0
    if argv[:1] == ["--strip"]:
        strip(argv[1:])
        return 0
    baseline = json.loads(BASELINE.read_text()) if BASELINE.exists() else {}
    now = counts()
    if argv[:1] == ["--update"]:
        raised = {f: n for f, n in now.items() if n > baseline.get(f, 0)}
        if raised and "--allow-raise" not in argv:
            for f, n in sorted(raised.items()):
                print(f"{f}: {n} comment lines, baseline {baseline.get(f, 0)}; delete the new comments instead", file=sys.stderr)
            return 1
        BASELINE.write_text(json.dumps(dict(sorted(now.items())), indent=2) + "\n")
        print(f"baseline: {sum(now.values())} comment lines in {len(now)} files")
        return 0
    errors = []
    for f in sorted(set(now) | set(baseline)):
        have, allowed = now.get(f, 0), baseline.get(f, 0)
        if have > allowed:
            errors.append(f"{f}: {have} comment lines, baseline allows {allowed}. Comments are banned: rename, add a type, or write an ADR in docs/adr/.")
        elif have < allowed:
            errors.append(f"{f}: {have} comment lines, baseline still says {allowed}. Run `mise run lint -- --update` to lower it.")
    for e in errors:
        print(f"::error::{e}" if "GITHUB_ACTIONS" in __import__("os").environ else e, file=sys.stderr)
    if not errors:
        print(f"comments: {sum(now.values())} lines left in {len(now)} files (ratchet ok)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
