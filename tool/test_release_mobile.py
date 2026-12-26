"""Tests of release_mobile.py with small made-up archives."""
import os
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import release_mobile  # noqa: E402


class ReleaseMobileTest(unittest.TestCase):
    def app(self, name, files):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = os.path.join(folder.name, name)
        with zipfile.ZipFile(path, "w") as z:
            for inside, data in files.items():
                z.writestr(inside, data)
        return path

    def test_clean(self):
        apk = self.app("a.apk", {"lib/arm64-v8a/libapp.so": b"Settings\0Remotes"})
        ipa = self.app("a.ipa", {"Payload/Runner.app/Frameworks/App.framework/App": b"Settings"})
        self.assertEqual(release_mobile.main([apk, ipa]), 0)

    def test_every_word_is_found_in_both_spellings(self):
        for word in release_mobile.WORDS:
            for coding in ("ascii", "utf-16-le"):
                aab = self.app("a.aab", {"base/lib/x86_64/libapp.so": b"xx" + word.encode(coding)})
                self.assertEqual(release_mobile.main([aab]), 1, (word, coding))

    def test_one_bad_processor_is_enough(self):
        apk = self.app("a.apk", {"lib/a/libapp.so": b"fine", "lib/b/libapp.so": b"airclone-cli"})
        self.assertEqual(release_mobile.main([apk]), 1)

    def test_no_code_is_not_a_pass(self):
        self.assertEqual(release_mobile.main([self.app("a.apk", {"classes.dex": b"x"})]), 2)
        self.assertEqual(release_mobile.main([]), 2)


if __name__ == "__main__":
    unittest.main()
