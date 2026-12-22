"""Tests for fandeck.py. They use temporary files and never touch the real wallpaper, colors or terminals."""
import os
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import fandeck  # noqa: E402


class FandeckTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name).resolve()

    def ghostty(self, version):
        contents = self.dir / version / "Ghostty.app/Contents"
        (contents / "MacOS").mkdir(parents=True)
        (contents / "Info.plist").write_bytes(plistlib.dumps({"CFBundleShortVersionString": version}))
        return str(contents / "MacOS/ghostty")

    def test_only_ghostty_versions_that_handle_the_signal(self):
        for version, expected in [("1.1.3", False), ("1.2.0", True), ("1.10.0", True), ("2.0", True), ("a1b2c3d", True)]:
            self.assertEqual(fandeck.handles_sigusr2(self.ghostty(version)), expected, version)
        self.assertFalse(fandeck.handles_sigusr2("/nowhere/ghostty"))

    def test_reload_signals_only_new_ghostty(self):
        paths = {"11": self.ghostty("1.1.3"), "22": self.ghostty("1.3.0")}
        calls = []

        def run(cmd, **_):
            calls.append(cmd)
            out = "11\n22\n" if cmd[0] == "pgrep" else paths[cmd[-1]] + "\n" if cmd[0] == "ps" else ""
            return SimpleNamespace(stdout=out, returncode=0)

        with mock.patch.object(fandeck.subprocess, "run", run):
            fandeck.reload_terminals()
        self.assertEqual([c for c in calls if c[0] == "kill"], [["kill", "-USR2", "22"]])

    def test_relative_path_becomes_absolute(self):
        (self.dir / "a.jpg").write_bytes(b"x")
        cache = self.dir / "cache"
        cache.mkdir()
        (cache / "wal").write_text(str(self.dir / "a.jpg"))
        (cache / "fandeck-theme").write_text("dark")
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.dir)
        with mock.patch.object(fandeck, "WAL_CACHE", cache), mock.patch.object(sys, "argv", ["fandeck.py", "--set", "a.jpg"]), \
                mock.patch.object(fandeck, "set_wallpaper_everywhere") as set_wallpaper:
            self.assertEqual(fandeck.main(), 0)
        set_wallpaper.assert_called_once_with(str(self.dir / "a.jpg"))

    def test_wallpaper_store(self):
        store = self.dir / "Index.plist"
        store.write_bytes(plistlib.dumps({"Spaces": {"x": {}}, "Other": 1, "Displays": {
            "d": {"Desktop": {"Content": {"EncodedOptionValues": b"fit"}}}}}))
        with mock.patch.object(fandeck, "WALLPAPER_STORE", store), mock.patch.object(fandeck.subprocess, "run") as run:
            fandeck.set_wallpaper_everywhere("/w/a b.jpg")
        run.assert_called_once_with(["killall", "WallpaperAgent"], capture_output=True)
        saved = plistlib.loads(store.read_bytes())
        content = saved["AllSpacesAndDisplays"]["Desktop"]["Content"]
        self.assertEqual(plistlib.loads(content["Choices"][0]["Configuration"])["url"]["relative"], "file:///w/a%20b.jpg")
        self.assertEqual((content["EncodedOptionValues"], saved["Spaces"], saved["Displays"], saved["Other"]), (b"fit", {}, {}, 1))

    def test_accent(self):
        self.assertEqual([fandeck.nearest_accent(fandeck.hex_to_rgb(h)) for h in ("#ff0000", "#0080ff", "#808080", "#ff0010")],
                         [0, 4, fandeck.GRAPHITE, 0])


if __name__ == "__main__":
    unittest.main()
