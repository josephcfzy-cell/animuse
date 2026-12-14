import hashlib
import importlib.util
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("promotion", Path(__file__).with_name("check-feature-promotions.py"))
promotion = importlib.util.module_from_spec(spec)
spec.loader.exec_module(promotion)


class PromotionChecks(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.line = "PASS editable layer, archive reopen and decoded output"
        data = (self.line + "\n").encode()
        (self.root / "result.txt").write_bytes(data)
        self.before = {"T12": ["T12", "reuse", "局部", "手聊", "samples", "x", "F09"]}
        self.after = {"T12": ["T12", "reuse", "已有", "手聊", "exact samples and rules", "x", "F09"]}
        self.record = {"path": "result.txt", "sha256": hashlib.sha256(data).hexdigest(), "line": self.line}
        self.row = {"id": "T12", "limit": "Desktop Moho exchange not verified",
                    "proof": {key: [self.record.copy()] for key in promotion.PHASES}}
        self.manifest = {"version": 1, "promotions": [self.row]}

    def verify(self):
        return promotion.check(self.before, self.after, self.root, self.manifest)

    def test_complete(self):
        self.assertEqual(self.verify(), ["T12"])

    def test_v2_requires_distinct_ai_result_and_environment(self):
        self.manifest["version"] = 2
        with self.assertRaises(ValueError): self.verify()
        self.row["proof"]["ai"] = [self.record.copy()]
        self.row["ai_environment"] = "host_mock_provider"
        with self.assertRaises(ValueError): self.verify()
        result = b"PASS typed action touched target then restored on undo\n"
        (self.root / "ai.txt").write_bytes(result)
        self.row["proof"]["ai"] = [{
            "path":"ai.txt", "sha256":hashlib.sha256(result).hexdigest(),
            "line":result.decode().strip()
        }]
        self.assertEqual(promotion.check(self.before,self.after,self.root,self.manifest,True), ["T12"])
        self.row["ai_environment"] = "unknown"
        with self.assertRaises(ValueError): self.verify()

    def test_strict_mode_does_not_allow_skipping_ai_by_dropping_entry(self):
        self.manifest["version"] = 2
        self.after["T12"][3] = "手"
        self.assertEqual(self.verify(), ["T12"])
        with self.assertRaisesRegex(ValueError, "对话入口"):
            promotion.check(self.before, self.after, self.root, self.manifest, True)

    def test_copied_native_result_cannot_be_ai_evidence(self):
        self.manifest["version"] = 2
        self.row["ai_environment"] = "host_offline"
        (self.root / "ai.txt").write_bytes((self.root / "result.txt").read_bytes())
        self.row["proof"]["ai"] = [dict(self.record, path="ai.txt")]
        with self.assertRaisesRegex(ValueError, "复制原生"):
            promotion.check(self.before, self.after, self.root, self.manifest, True)

    def test_v1_accepted_for_historical_reports_not_new_strict_mode(self):
        with self.assertRaises(ValueError):
            promotion.check(self.before,self.after,self.root,self.manifest,True)
        self.assertEqual(self.verify(), ["T12"])

    def test_missing_duplicate_and_extra(self):
        self.manifest["promotions"] = []
        with self.assertRaises(ValueError): self.verify()
        self.manifest["promotions"] = [self.row, self.row]
        with self.assertRaises(ValueError): self.verify()
        self.manifest["promotions"] = [self.row]
        self.after["T12"][2] = "局部"
        with self.assertRaises(ValueError): self.verify()

    def test_candidate_text_alone_does_not_verify(self):
        self.row["proof"]["output"] = []
        with self.assertRaises(ValueError): self.verify()

    def test_tampered_or_unmatched_log(self):
        self.row["proof"]["output"][0]["line"] = "PASS other case only"
        with self.assertRaises(ValueError): self.verify()
        self.row["proof"]["output"][0]["line"] = self.line
        (self.root / "result.txt").write_text(self.line + "\nchanged")
        with self.assertRaises(ValueError): self.verify()

    def test_no_path_escape_or_link(self):
        (self.root / "link.txt").symlink_to(self.root / "result.txt")
        for bad in ("../result.txt", "/tmp/result.txt", "link.txt", "./result.txt"):
            with self.subTest(path=bad):
                self.row["proof"]["reopen"][0]["path"] = bad
                with self.assertRaises(ValueError): self.verify()


if __name__ == "__main__":
    unittest.main()
