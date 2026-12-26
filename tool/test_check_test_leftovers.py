import os
import tempfile
import unittest

from check_test_leftovers import leftovers


class Leftovers(unittest.TestCase):
    def test_sees_what_is_left_and_passes_what_is_meant_to_stay(self):
        with tempfile.TemporaryDirectory() as root:
            for path in (
                "home/.dartServer/x",
                "config/tool_state",
                "tmp/airclone_rcd.lock",
                "tmp/airclone-quick-AB1234/file",
                "data/notes.txt",
            ):
                full = os.path.join(root, path)
                os.makedirs(os.path.dirname(full), exist_ok=True)
                open(full, "w").close()
            self.assertEqual(
                sorted(leftovers(root)),
                [
                    "data/notes.txt",
                    "tmp/airclone-quick-AB1234",
                    "tmp/airclone-quick-AB1234/file",
                ],
            )


if __name__ == "__main__":
    unittest.main()
