"""Small structural cases. Real copies are verified in prepare() on write."""
import tempfile
import unittest
from pathlib import Path

from prepare_local import ENTRY, KEY, audit, prepare, restore


class LocalCopy(unittest.TestCase):
    ref = f'<SharedString name="Tags">{KEY}</SharedString>'.encode()
    sample = (b"<roblox><SharedStrings></SharedStrings>" + ref * 338 +
              b'<ProtectedString name="Source">return 1</ProtectedString></roblox>')

    def test_only_dictionary_changes(self):
        fixed, refs, sources = restore(self.sample)
        self.assertEqual((refs, sources), (338, 1))
        self.assertEqual(audit(fixed)[0], {})
        self.assertEqual(fixed.replace(ENTRY, b""), self.sample)

    def test_reject_different_or_repaired_references(self):
        fixed = restore(self.sample)[0]
        for bad in (fixed, self.sample.replace(b"Tags", b"Other", 1),
                    self.sample.replace(KEY.encode(), b"unknown", 1),
                    fixed.replace(ENTRY, ENTRY + ENTRY), self.sample.replace(self.ref, b"", 1)):
            with self.assertRaises(ValueError):
                restore(bad)

    def test_unknown_file_not_written(self):
        with tempfile.TemporaryDirectory() as folder:
            src, dest = Path(folder) / "input", Path(folder) / "copy"
            src.write_bytes(self.sample)
            with self.assertRaises(ValueError):
                prepare(src, dest)
            self.assertFalse(dest.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
