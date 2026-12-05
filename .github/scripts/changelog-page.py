#!/usr/bin/env python3
"""Render CHANGELOG.md into the HTML for the website's changelog page.

Called by .github/workflows/changelog-page.yml after each release:

    changelog-page.py CHANGELOG.md PAGE.html

It rewrites everything between the lines `<!-- changelog:start -->` and `<!-- changelog:end -->` in PAGE.html (the
changelog/index.html on the gh-pages branch) and leaves every other byte of the page alone. It prints `updated` or
`unchanged` and exits 0, or prints an error to stderr and exits 1. If PAGE.html doesn't exist it prints a
`::notice::` line and exits 0. Standard library only, Python 3.9+.

Grammar expected, exactly what .github/scripts/auto-release.sh writes:

    # Changelog                                   (title and intro paragraph: not shown on the page)

    ## [vX.Y.Z](https://github.com/OWNER/REPO/releases/tag/vX.Y.Z) - YYYY-MM-DD

    - PR title ([#N](https://github.com/OWNER/REPO/pull/N))
      - A release note, free Markdown from the PR body

Releases are newest first. Only inline code, links, and **bold** are rendered; everything else is escaped text. Anything
that doesn't fit the grammar becomes an escaped list item under the current release rather than being dropped or
turned into markup. Only http(s) links ever become an href.
"""

import datetime
import html
import re
import sys

START_MARKER = "<!-- changelog:start -->"
END_MARKER = "<!-- changelog:end -->"

MONTHS = [
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
]

HEADING_RE = re.compile(
    r"^## \[(v\d+\.\d+\.\d+)\]\((https?://[^\s)]+)\) - (\d{4}-\d{2}-\d{2})$"
)
CHANGE_RE = re.compile(r"^- (.+)$")
PR_LINK_RE = re.compile(r"^(.+) \(\[#\d+\]\((\S+)\)\)$")
NOTE_RE = re.compile(r"^  - (.+)$")
CODE_RE = re.compile(r"`([^`]+)`")
LINK_RE = re.compile(r"\[([^\]]+)\]\(((?:[^()\s]|\([^()\s]*\))+)\)")
BOLD_RE = re.compile(r"\*\*(.+?)\*\*")
TAG_RE = re.compile(r"(</?(?:a|strong)\b[^>]*>)")
PLACEHOLDER_RE = re.compile("\x00(\\d+)\x00")


def safe_href(url):
    """The escaped, attribute-safe URL if it is http(s), else None. `url` must already be HTML-escaped."""
    if url.startswith("http://") or url.startswith("https://"):
        return url.replace('"', "&quot;")
    return None


def _balanced(fragment):
    stack = []
    for tag in TAG_RE.findall(fragment):
        if tag.startswith("</"):
            name = tag[2:-1].strip()
            if not stack or stack.pop() != name:
                return False
        else:
            stack.append("a" if tag.startswith("<a") else "strong")
    return not stack


def _bold(fragment):
    whole = BOLD_RE.sub(r"<strong>\1</strong>", fragment)
    if _balanced(whole):
        return whole
    # Bold would cross a link boundary: only bold inside each stretch of plain text.
    parts = TAG_RE.split(fragment)
    return "".join(
        part if i % 2 else BOLD_RE.sub(r"<strong>\1</strong>", part)
        for i, part in enumerate(parts)
    )


def inline(text, links=True):
    """Escape `text`, then render code spans, http(s) links (text only when links=False) and bold."""
    escaped = html.escape(text.replace("\x00", ""), quote=False)
    stash = []

    def code(match):
        stash.append("<code>%s</code>" % match.group(1))
        return "\x00%d\x00" % (len(stash) - 1)

    escaped = CODE_RE.sub(code, escaped)

    def link(match):
        label, url = match.group(1), match.group(2)
        href = None if (not links or "\x00" in url) else safe_href(url)
        if href is None:
            return label
        return '<a href="%s">%s</a>' % (href, label)

    escaped = LINK_RE.sub(link, escaped)
    escaped = _bold(escaped)
    return PLACEHOLDER_RE.sub(lambda m: stash[int(m.group(1))], escaped)


def _date(iso):
    try:
        year, month, day = (int(part) for part in iso.split("-"))
        datetime.date(year, month, day)
    except ValueError:
        return None
    return '<time datetime="%s">%s %d, %d</time>' % (iso, MONTHS[month - 1], day, year)


def _heading(match):
    """(version, heading html) for a matching release heading, or None if its URL or date is unusable."""
    version, url, iso = match.groups()
    href = safe_href(html.escape(url, quote=False))
    when = _date(iso)
    if href is None or when is None:
        return None
    return version, '<h2><a href="%s">%s</a> %s</h2>' % (href, version, when)


def _change(text):
    """Inner html for a change line's text (everything after `- `, without notes)."""
    pr = PR_LINK_RE.match(text)
    if pr:
        href = safe_href(html.escape(pr.group(2), quote=False))
        if href is not None:
            return '<a href="%s">%s</a>' % (href, inline(pr.group(1), links=False))
    return inline(text)


def render(markdown):
    """HTML for the changelog region: one <section> per release, newest first, one element per line."""
    releases = []  # each: [version, heading html, items]; item: [inner html, notes, is_change]
    started = False
    for raw in markdown.split("\n"):
        line = raw.rstrip()
        if not started:
            if not line.startswith("## ["):
                continue
            if not HEADING_RE.match(line) or _heading(HEADING_RE.match(line)) is None:
                raise ValueError("first release heading is malformed: %r" % line)
            started = True
        match = HEADING_RE.match(line)
        heading = _heading(match) if match else None
        if heading:
            releases.append([heading[0], heading[1], []])
            continue
        if not line.strip():
            continue
        items = releases[-1][2]
        change = CHANGE_RE.match(line)
        note = NOTE_RE.match(line)
        if change:
            items.append([_change(change.group(1).strip()), [], True])
        elif note and note.group(1).strip() and items and items[-1][2]:
            items[-1][1].append(inline(note.group(1).strip()))
        else:
            items.append([inline(line.strip()), [], False])
    if not releases:
        raise ValueError("no release found (expected lines like '## [v1.2.3](URL) - YYYY-MM-DD')")

    out = []
    for version, heading_html, items in releases:
        out.append('<section class="release" id="%s">' % version.replace(".", "-"))
        out.append(heading_html)
        if items:
            out.append('<ul class="changes">')
            for inner, notes, _ in items:
                if notes:
                    out.append("<li>%s" % inner)
                    out.append("<ul>")
                    out.extend("<li>%s</li>" % n for n in notes)
                    out.append("</ul>")
                    out.append("</li>")
                else:
                    out.append("<li>%s</li>" % inner)
            out.append("</ul>")
        out.append("</section>")
    return "\n".join(out) + "\n"


def replace_region(page, region):
    """`page` with everything between the marker lines replaced by `region`; the rest stays byte-identical."""
    starts, ends = [], []
    pos = 0
    while pos < len(page):
        nl = page.find("\n", pos)
        stop = len(page) if nl == -1 else nl + 1
        content = page[pos:stop].rstrip("\n")
        if content.endswith("\r"):
            content = content[:-1]
        if content == START_MARKER:
            starts.append((pos, stop))
        elif content == END_MARKER:
            ends.append((pos, stop))
        pos = stop
    if len(starts) != 1:
        raise ValueError("expected exactly one %s line, found %d" % (START_MARKER, len(starts)))
    if len(ends) != 1:
        raise ValueError("expected exactly one %s line, found %d" % (END_MARKER, len(ends)))
    if starts[0][0] > ends[0][0]:
        raise ValueError("%s comes before %s" % (END_MARKER, START_MARKER))
    if region and not region.endswith("\n"):
        region += "\n"
    return page[: starts[0][1]] + region + page[ends[0][0]:]


def main(argv):
    if len(argv) != 3:
        print("usage: changelog-page.py CHANGELOG.md PAGE.html", file=sys.stderr)
        return 1
    changelog_path, page_path = argv[1], argv[2]
    try:
        with open(changelog_path, encoding="utf-8", newline="") as handle:
            markdown = handle.read().replace("\r\n", "\n")
        region = render(markdown)
        try:
            with open(page_path, encoding="utf-8", newline="") as handle:
                page = handle.read()
        except FileNotFoundError:
            print("::notice::%s not found; nothing to render" % page_path)
            return 0
        updated = replace_region(page, region)
        if updated == page:
            print("unchanged")
            return 0
        with open(page_path, "w", encoding="utf-8", newline="") as handle:
            handle.write(updated)
        print("updated")
        return 0
    except (OSError, ValueError) as error:
        print("changelog-page.py: %s" % error, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
