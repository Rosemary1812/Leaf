"""Offline checks for bundling policy. Run from the repository root."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from macos import bundle


class BundleTests(unittest.TestCase):
    def test_load_commands(self):
        sample = """
              cmd LC_SEGMENT_64
          cmdsize 152
              cmd LC_ID_DYLIB
          cmdsize 80
             name @rpath/liba.dylib (offset 24)
              cmd LC_RPATH
          cmdsize 64
             path @loader_path/Library Files (offset 12)
              cmd LC_LOAD_DYLIB
          cmdsize 56
             name /usr/lib/libSystem.B.dylib (offset 24)
              cmd LC_LOAD_DYLIB
          cmdsize 56
             name /opt/homebrew/lib/libgtk-3.0.dylib (offset 24)
              cmd LC_LOAD_WEAK_DYLIB
          cmdsize 56
             name @rpath/libb.dylib (offset 24)
        """
        with patch.object(bundle, "run", return_value=sample):
            deps, paths, ident = bundle.mach_info("liba.dylib")
        self.assertEqual(deps, ["/opt/homebrew/lib/libgtk-3.0.dylib", "@rpath/libb.dylib"])
        self.assertEqual(paths, ["@loader_path/Library Files"])
        self.assertEqual(ident, "@rpath/liba.dylib")
        with patch.object(bundle, "run", return_value="missing architecture"):
            with self.assertRaisesRegex(ValueError, "arm64"):
                bundle.mach_info("liba.dylib")

    def test_dependencies_must_resolve_to_installed_libraries(self):
        with tempfile.TemporaryDirectory() as folder:
            prefix = Path(folder).resolve()
            lib = prefix / "Cellar/foo/1/lib"
            lib.mkdir(parents=True)
            dep = lib / "libdependency.dylib"
            dep.touch()
            main = lib / "libfoo.dylib"
            outside = prefix / "extra.dylib"
            outside.touch()
            with patch.object(bundle, "BREW", prefix):
                self.assertEqual(bundle.resolve("@rpath/" + dep.name, main, ["@loader_path"]), dep)
                self.assertEqual(bundle.resolve("@loader_path/" + dep.name, main, []), dep)
                for invalid in ("@rpath/absent.dylib", str(outside)):
                    with self.assertRaises(ValueError):
                        bundle.resolve(invalid, main, [])

    def test_existing_app_is_untouched(self):
        with tempfile.TemporaryDirectory() as folder:
            exe = Path(folder) / "Bloodslide"
            exe.touch()
            target = exe.with_suffix(".app")
            target.mkdir()
            with patch.multiple(bundle, EXE=exe, APP=target), \
                    patch("platform.system", return_value="Darwin"), \
                    patch("platform.machine", return_value="arm64"):
                with self.assertRaisesRegex(SystemExit, "overwrite"):
                    bundle.main()
            self.assertEqual(list(target.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
