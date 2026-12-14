#!/usr/bin/env python3
"""Guard against changing an acceptance count without moving a workflow."""
from copy import deepcopy
from contextlib import contextmanager
import csv
import importlib.util
import io
from pathlib import Path
import tempfile
import unittest

loc = Path(__file__).with_name("check-parity-matrix.py")
spec = importlib.util.spec_from_file_location("parity", loc)
parity = importlib.util.module_from_spec(spec)
spec.loader.exec_module(parity)


class ParityGateTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = parity.read_rows()

    def test_all_production_and_ai_groups_remain_distinct(self):
        self.assertEqual(sum(not row[0].startswith("A") for row in self.rows), 143)
        self.assertEqual(sum(row[0].startswith("A") for row in self.rows), 11)

    def test_storyboard_not_accepted_as_general_ai(self):
        rows = [["D01", "drawing", "已有", "镜"], ["A01", "planner", "已有", "聊"]]
        out = io.StringIO()
        self.assertEqual(parity.direct_ai_gate(rows, out), 1)
        self.assertIn("D01", out.getvalue())
        self.assertNotIn("A01", out.getvalue())
        rows[0][3] = "手聊"
        self.assertEqual(parity.direct_ai_gate(rows, io.StringIO()), 0)

    def test_compare_disallows_relabeling_counts_without_changed_evidence(self):
        old = deepcopy(self.rows)
        next(row for row in old if row[0] == "W06")[2] = "已有"
        with self.tmp_baseline(old) as f:
            with self.assertRaisesRegex(SystemExit, "W06.*未更新行为证据"):
                parity.changes_against(self.rows, f, io.StringIO())

    def test_compare_disallows_renumbering(self):
        old = deepcopy(self.rows)
        old[0][0] = "D00"
        with self.tmp_baseline(old) as f:
            with self.assertRaisesRegex(SystemExit, "编号完全一致"):
                parity.changes_against(self.rows, f, io.StringIO())

    def test_compare_logs_reviewable_transition(self):
        old = deepcopy(self.rows)
        row = next(row for row in old if row[0] == "W06")
        row[2], row[4] = "缺项", "No matching implementation yet."
        row[3] = "无"
        with self.tmp_baseline(old) as f:
            out = io.StringIO()
            self.assertEqual(parity.changes_against(self.rows, f, out), 0)
            self.assertRegex(out.getvalue(), r"W06：缺项/无 → \S+")
            self.assertIn("制作行为：", out.getvalue())

    @staticmethod
    @contextmanager
    def tmp_baseline(rows):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "baseline.csv"
            with path.open("w", encoding="utf-8-sig", newline="") as f:
                writer = csv.writer(f)
                writer.writerow(parity.CSV_HEADER)
                writer.writerows(rows)
            yield path


if __name__ == "__main__":
    unittest.main()
