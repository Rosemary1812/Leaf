"""Check search and navigation across reloads on an isolated Win32 desktop.

    python tests/windows/refresh.py dist/Bloodslide/bin/Bloodslide.exe --out new-directory

Each case uses its own temporary collection, profile, database and screenshots.
Both cases run even if one fails. Requires pywin32 and Pillow.
"""
import argparse
import tempfile
import unittest
from pathlib import Path

from gui import Session, W, until
from reading import body, difference


class RefreshTests(unittest.TestCase):
    def setUp(self):
        self.session = Session(self.exe, self.output / self._testMethodName)
        self.folder = self.session.out / "测试 文集"
        self.folder.mkdir()

    def test_find_position_after_reload(self):
        """Closing the find bar and refreshing must not forget the second hit."""
        article = self.folder / "find.md"
        sections = [f"## 第 {i} 节\n\n正文第 {i} 段，供阅读位置测试。" for i in range(20)]
        text = ["# 检索", "needle 第一处。", *sections, "这是第二处 needle。", "末段。"]
        article.write_text("\n\n".join(text), encoding="utf-8")
        s = self.session
        with s.launch("find", article) as app:
            app.key("F", ctrl=True)
            app.type_ascii("needle")
            first = body(app.shot("first-hit"))
            app.key(W.VK_F3)
            second = body(app.shot("second-hit"))
            self.assertGreater(difference(first, second), 2, "The two hits were not distinct")
            app.key(W.VK_ESCAPE)
            token = s.query("SELECT token FROM selection")
            self.assertTrue(token)
            app.key("R", ctrl=True)

            def reindexed():
                current = s.query("SELECT token FROM selection")
                return current and current != token

            until(reindexed, "Ctrl+R did not refresh the selection", timeout=10)
            app.shot("reloaded")
            app.key("F", ctrl=True)
            reopened = body(app.shot("reopened"))
            delta = difference(second, reopened)
            s.log("reopened-find", first_delta=difference(first, reopened), second_delta=delta)
        self.assertLess(delta, 1, "Reopening find after Ctrl+R lost the second result")

    def test_history_skips_missing_document(self):
        """A → B → C, then removing B, must still let the user return to A."""
        first, middle, last = [self.folder / name for name in ("a.md", "b.md", "c.md")]
        for file in (first, middle, last):
            file.write_text(f"# {file.stem}\n\n{file.name} 的正文。", encoding="utf-8")
        s = self.session
        with s.launch("history", self.folder) as app:
            self.assertEqual(app.title, s.title_prefix + first.name)
            for doc in (middle, last):
                app.key(W.VK_RIGHT, ctrl=True)
                until(lambda: app.has_document(doc.name), f"Did not open {doc.name}")
                app.shot(f"opened-{doc.stem}")
            middle.rename(self.folder / "b.backup")
            until(lambda: s.query("SELECT name FROM pages ORDER BY name") ==
                  [(first.name,), (last.name,)], "Removing B was not indexed", timeout=10)
            app.shot("after-removal")
            self.assertEqual(app.title, s.title_prefix + last.name)
            visits = []
            for attempt in (1, 2):
                app.key(W.VK_LEFT, alt=True)
                app.shot(f"back-{attempt}")
                visits.append(app.title)
                if app.has_document(first.name):
                    break
            reached = app.has_document(first.name)
            if reached:
                app.key(W.VK_RIGHT, alt=True)
                app.shot("forward")
            final = app.title
            s.log("history-after-removal", back=visits, forward=final if reached else None)
        self.assertTrue(reached, f"Back was blocked by missing B, titles were {visits}")
        self.assertEqual(final, s.title_prefix + last.name, "Forward did not return to C")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    root = args.out.resolve() if args.out else Path(tempfile.mkdtemp(prefix="bloodslide-refresh-"))
    if args.out:
        root.mkdir(parents=True, exist_ok=False)
    RefreshTests.exe = args.exe.resolve(strict=True)
    RefreshTests.output = root
    print(f"Output {root}", flush=True)
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(RefreshTests)
    result = unittest.TextTestRunner(verbosity=2, failfast=False).run(suite)
    raise SystemExit(0 if result.wasSuccessful() else 1)


if __name__ == "__main__":
    main()
