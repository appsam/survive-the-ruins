"""Synthetic receipts only. No user IDs or Roblox credentials are needed."""
import copy
import sys
import unittest
from pathlib import Path

from receipts import compare, read, template


class Receipts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.blank = template(Path(sys.argv[1]))
        cls.example = copy.deepcopy(cls.blank)
        cls.example.update(scopeApproved=True, rightsVerified=True, privateVerified=True,
                           ownerOnlyVerified=True, costRobux=0)
        cls.example["target"].update(ownerId="101", universeId="202", placeId="303")
        for n, row in enumerate(cls.example["rows"].values(), 1):
            row.update(ownerId="101", ownerType="User", universeId="202", assetId=str(n),
                       permissionVerified=True, moderation="Approved", privacy="Restricted")

    def check(self, receipt, excluded="404"):
        return compare(self.blank, receipt, "101", "202", "303", excluded)

    def test_match_only(self):
        self.assertEqual(self.check(self.example), 31)
        self.assertFalse(self.example["enabled"])
        self.assertTrue(all(row["enabled"] is False for row in self.example["rows"].values()))

    def test_disabled_draft_and_excluded_universe(self):
        with self.assertRaises(ValueError):
            self.check(self.blank)
        with self.assertRaises(ValueError):
            self.check(self.example, "202")

    def test_target(self):
        for field in self.example["target"]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.check(dict(self.example, target=dict(self.example["target"], **{field: "505"})))

    def test_approval(self):
        for field in ("scopeApproved", "rightsVerified", "privateVerified", "ownerOnlyVerified"):
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.check(dict(self.example, **{field: False}))
        for cost in (None, False, 1, "0"):
            with self.subTest(cost=cost), self.assertRaises(ValueError):
                self.check(dict(self.example, costRobux=cost))

    def test_exact_set(self):
        changed = copy.deepcopy(self.example)
        del changed["rows"]["survivor.R15_LOD0/Head"]
        with self.assertRaises(ValueError):
            self.check(changed)
        with self.assertRaises(ValueError):
            self.check(dict(self.example, rows=dict(self.example["rows"], extra={})))

    def test_receipt(self):
        key = "model.BOT-01.LOD0"
        duplicate = self.example["rows"]["ui.slot.Page1"]["assetId"]
        for field, value in (("privacy", "Open Use"), ("moderation", "Pending"),
                             ("permissionVerified", False), ("kind", "Model"),
                             ("fileSHA256", "other"), ("assetId", duplicate),
                             ("assetId", None), ("universeId", "404"), ("enabled", True)):
            changed = copy.deepcopy(self.example)
            changed["rows"][key][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.check(changed)

    def test_duplicate_json(self):
        from unittest.mock import Mock
        with self.assertRaises(ValueError):
            read(Mock(read_text=lambda **kwargs: '{"rows": {}, "rows": {}}'))


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1], verbosity=2)
