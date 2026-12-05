import importlib.util
import os
import re
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "changelog_page", os.path.join(HERE, "changelog-page.py")
)
cp = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(cp)

REL = "https://github.com/karbassi/sorl/releases/tag/"
PULL = "https://github.com/karbassi/sorl/pull/"


def heading(version="v1.0.0", date="2026-01-05"):
    return f"## [{version}]({REL}{version}) - {date}"


def one_release(*lines, version="v1.0.0", date="2026-01-05"):
    return "\n".join([heading(version, date), "", *lines]) + "\n"


GOLDEN_MD = """## [v1.9.0](https://github.com/karbassi/sorl/releases/tag/v1.9.0) - 2026-12-04

- Download Sorl as a disk image ([#39](https://github.com/karbassi/sorl/pull/39))
  - Prefer not to use Homebrew? Download Sorl.dmg from the latest release on GitHub, open it, and drag Sorl to Applications.
  - Sorl doesn't include yt-dlp or deno. The README's "Without Homebrew" section has the two Terminal commands to install them yourself.
"""

GOLDEN_HTML = """<section class="release" id="v1-9-0">
<h2><a href="https://github.com/karbassi/sorl/releases/tag/v1.9.0">v1.9.0</a> <time datetime="2026-12-04">December 4, 2026</time></h2>
<ul class="changes">
<li><a href="https://github.com/karbassi/sorl/pull/39">Download Sorl as a disk image</a>
<ul>
<li>Prefer not to use Homebrew? Download Sorl.dmg from the latest release on GitHub, open it, and drag Sorl to Applications.</li>
<li>Sorl doesn't include yt-dlp or deno. The README's "Without Homebrew" section has the two Terminal commands to install them yourself.</li>
</ul>
</li>
</ul>
</section>
"""


class RenderTests(unittest.TestCase):
    def test_golden(self):
        self.assertEqual(cp.render(GOLDEN_MD), GOLDEN_HTML)

    def test_no_notes_single_line(self):
        md = (
            "## [v1.1.0](https://github.com/karbassi/sorl/releases/tag/v1.1.0) - 2026-11-20\n"
            "\n"
            "- Replace the README screenshot with the Sorl panel ([#5](https://github.com/karbassi/sorl/pull/5))\n"
        )
        out = cp.render(md)
        self.assertIn(
            '<li><a href="https://github.com/karbassi/sorl/pull/5">Replace the README screenshot with the Sorl panel</a></li>\n',
            out,
        )
        self.assertEqual(out.count("<ul"), 1)

    def test_title_escaped(self):
        md = one_release(f"- Fix <script>alert(1)</script> & more ([#2]({PULL}2))")
        out = cp.render(md)
        self.assertIn("&lt;script&gt;", out)
        self.assertIn("&amp;", out)
        self.assertNotIn("<script", out)

    def test_javascript_link_in_note(self):
        md = one_release(
            f"- A change ([#4]({PULL}4))",
            "  - [x](javascript:alert(1))",
        )
        out = cp.render(md)
        self.assertIn("<li>x</li>\n", out)
        self.assertNotIn("javascript", out)
        self.assertNotIn("<a href=\"javascript", out)
        self.assertNotIn("x)", out)

    def test_code_span_literal(self):
        md = one_release(
            f"- Use `**not bold** [a](https://e)` here ([#3]({PULL}3))"
        )
        out = cp.render(md)
        self.assertIn("<code>**not bold** [a](https://e)</code>", out)
        self.assertNotIn("<strong>", out)
        self.assertNotIn('<a href="https://e"', out)

    def test_title_with_parens(self):
        md = one_release(f"- Fix (and test) it ([#9]({PULL}9))")
        self.assertIn(
            '<li><a href="https://github.com/karbassi/sorl/pull/9">Fix (and test) it</a></li>\n',
            cp.render(md),
        )

    def test_date_formatting(self):
        out = cp.render(one_release(f"- X ([#1]({PULL}1))", date="2026-01-05"))
        self.assertIn(
            '<time datetime="2026-01-05">January 5, 2026</time>', out
        )

    def test_output_shape_multi_release(self):
        md = (
            "# Changelog\n\nintro text\n\n"
            + heading("v1.2.0", "2026-02-01")
            + f"\n\n- B ([#2]({PULL}2))\n\n"
            + heading("v1.1.0", "2026-01-01")
            + f"\n\n- A ([#1]({PULL}1))\n"
        )
        out = cp.render(md)
        self.assertFalse(out.startswith("\n"))
        self.assertTrue(out.endswith("</section>\n"))
        self.assertNotIn("\n\n", out)
        self.assertNotIn("intro text", out)
        self.assertEqual(
            re.findall(r'<section class="release" id="([^"]+)"', out),
            ["v1-2-0", "v1-1-0"],
        )

    def test_no_release_raises(self):
        with self.assertRaises(ValueError):
            cp.render("# Changelog\n\nnothing here\n")

    def test_bad_headings_not_sections(self):
        md = (
            heading("v1.0.0", "2026-01-01")
            + f"\n\n- Good ([#1]({PULL}1))\n\n"
            + f"## [v1.0.1]({REL}v1.0.1) - 2026-1-5\n\n"
            + "## [v1.0.2](javascript:alert(1)) - 2026-01-05\n"
        )
        out = cp.render(md)
        self.assertEqual(out.count('<section class="release"'), 1)
        self.assertNotIn('id="v1-0-1"', out)
        self.assertNotIn('id="v1-0-2"', out)
        self.assertRegex(out, r"<li>[^\n]*v1\.0\.1")
        self.assertRegex(out, r"<li>[^\n]*v1\.0\.2")
        self.assertNotIn('href="javascript', out)


class ReplaceRegionTests(unittest.TestCase):
    START = "<!-- changelog:start -->"
    END = "<!-- changelog:end -->"

    def test_exact_replacement(self):
        page = "a  \n<!-- changelog:start -->\nold\n<!-- changelog:end -->\nb  \nend"
        self.assertEqual(
            cp.replace_region(page, "NEW\n"),
            "a  \n<!-- changelog:start -->\nNEW\n<!-- changelog:end -->\nb  \nend",
        )

    def test_zero_markers(self):
        with self.assertRaises(ValueError):
            cp.replace_region("just text\n", "X\n")

    def test_two_start_markers(self):
        page = f"{self.START}\n{self.START}\nold\n{self.END}\n"
        with self.assertRaises(ValueError):
            cp.replace_region(page, "X\n")

    def test_end_before_start(self):
        page = f"{self.END}\nold\n{self.START}\n"
        with self.assertRaises(ValueError):
            cp.replace_region(page, "X\n")


class RealChangelogTests(unittest.TestCase):
    def test_every_release_has_section_in_order(self):
        path = os.path.join(HERE, "..", "..", "CHANGELOG.md")
        with open(path, encoding="utf-8") as f:
            md = f.read()
        versions = re.findall(r"^## \[(v[^\]]+)\]", md, re.M)
        self.assertTrue(versions)
        out = cp.render(md)
        ids = re.findall(r'<section class="release" id="([^"]+)"', out)
        self.assertEqual(ids, [v.replace(".", "-") for v in versions])
        self.assertEqual(out.count('<section class="release"'), len(versions))


if __name__ == "__main__":
    unittest.main()
