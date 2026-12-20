"""Only exercises the local runner guardrails, never simulates Apple test success."""
import tempfile
import unittest
import contextlib
import io
from pathlib import Path
from unittest.mock import patch
import run


class RunnerContract(unittest.TestCase):
    def setUp(self):
        self.apps = {"platform": "iOS Simulator", "deviceId": "ABC"}
        self.summary = {"result": "Passed", "passedTests": len(run.TESTS), "totalTestCount": len(run.TESTS),
                        "failedTests": 0, "skippedTests": 0, "expectedFailures": 0}
        self.nodes = [{"nodeType": "Test Case", "name": p.rsplit("/", 1)[1] + "()",
                       "nodeIdentifier": p.split("/", 1)[1] + "()", "result": "Passed"}
                      for p in run.TESTS]
        self.tests = {"devices": [self.apps],
                      "testNodes": [{"nodeType": "Test Plan", "name": "Acceptance", "children": self.nodes}]}

    def verify(self, device="ABC", physical=False):
        return run.validate_results(self.summary, self.tests, run.TESTS, device, physical)

    def test_manifest(self):
        run.check_manifest(run.TESTS + run.EXTRA)
        self.assertEqual(len(run.provenance()), 64)
        with self.assertRaises(run.Blocked):
            run.check_manifest(run.TESTS + run.TESTS)

    def test_manifest_uses_test_type_not_filename(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "project.yml").write_text(f"  {run.SCHEME}:\n    - AnimuseNativeTests\n")
            folder = root / "NativeTests"
            folder.mkdir()
            (folder / "Primary.swift").write_text(
                "final class Primary: XCTestCase {\n"
                "    func testOne() {}\n"
                "}\n"
                "final class Neighbor: XCTestCase {\n"
                "    func testTwo() {}\n"
                "}\n"
            )
            companion = folder / "Helper.swift"
            companion.write_text("extension Primary {\n    @MainActor func testThree() {}\n}\n")
            names = ["AnimuseNativeTests/Primary/testOne", "AnimuseNativeTests/Neighbor/testTwo",
                     "AnimuseNativeTests/Primary/testThree"]
            run.check_manifest(names, root)
            with self.assertRaisesRegex(run.Blocked, "Missing or ambiguous test"):
                run.check_manifest(["AnimuseNativeTests/Primary/testTwo"], root)
            companion.write_text("extension Primary {\n    func testOne() {}\n}\n")
            with self.assertRaisesRegex(run.Blocked, "Missing or ambiguous test"):
                run.check_manifest(names[:1], root)

    def test_isolated_copy_preserves_production(self):
        original = run.provenance()
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "copy"
            run.make_snapshot(out, "org.example.acceptance")
            spec = (out / "project.yml").read_text()
            self.assertNotIn("PRODUCT_BUNDLE_IDENTIFIER: com.minis.animuse", spec)
            self.assertNotIn("CODE_SIGN_ENTITLEMENTS: Animuse/Animuse.entitlements", spec)
            self.assertEqual(spec.count("PRODUCT_BUNDLE_IDENTIFIER: org.example.acceptance"), 3)
            run.check_manifest(run.TESTS + run.EXTRA, out)
        self.assertEqual(run.provenance(), original)

    def test_snapshot_refuses_a_nonmatching_receipt(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaisesRegex(run.Blocked, "snapshot differs"):
                run.make_snapshot(Path(tmp) / "copy", "org.example.acceptance", expected="0" * 64)

    def test_snapshot_refuses_copied_source_divergence(self):
        old_copytree = run.shutil.copytree
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "copy"
            def copy_with_drift(src, dst, *args, **kw):
                result = old_copytree(src, dst, *args, **kw)
                if dst == out / "NativeTests":
                    (dst / "Unexpected.swift").write_text("// inconsistent copy")
                return result
            with patch("run.shutil.copytree", side_effect=copy_with_drift):
                with self.assertRaisesRegex(run.Blocked, "snapshot differs"):
                    run.make_snapshot(out, "org.example.acceptance")

    def test_destination_kind(self):
        self.assertEqual(self.verify(), sorted(run.TESTS))
        with self.assertRaises(run.Blocked):
            self.verify(physical=True)
        self.apps["platform"] = "iOS"
        with self.assertRaises(run.Blocked):
            self.verify()
        self.assertEqual(self.verify(physical=True), sorted(run.TESTS))

    def test_destination_id(self):
        with self.assertRaises(run.Blocked):
            self.verify(device="XYZ")
        self.tests["devices"] = []
        with self.assertRaises(run.Blocked):
            self.verify()

    def test_missing_and_repeated(self):
        self.nodes[-1] = self.nodes[0]
        with self.assertRaises(run.Blocked):
            self.verify()
        self.nodes.clear()
        with self.assertRaises(run.Blocked):
            self.verify()

    def test_skipped_or_partial(self):
        for key in ("failedTests", "skippedTests", "expectedFailures", "totalTestCount", "passedTests"):
            with self.subTest(key=key):
                old = self.summary[key]
                self.summary[key] = 1
                with self.assertRaises(run.Blocked):
                    self.verify()
                self.summary[key] = old
        for result in ("Skipped", "Expected Failure", "Failed", "Unknown"):
            self.nodes[0]["result"] = result
            with self.assertRaises(run.Blocked):
                self.verify()

    def test_choose_compatible_simulator(self):
        def runtime(major, usable=True):
            return {"identifier": f"com.apple.CoreSimulator.SimRuntime.iOS-{major}-0",
                    "isAvailable": usable, "version": f"{major}.0",
                    "supportedDeviceTypes": [{"identifier": f"phone{major}", "name": "iPhone 17 Pro"},
                                             {"identifier": "tablet", "name": "iPad Pro 13-inch"}]}
        env = {"runtimes": [runtime(16), runtime(27, False), runtime(26), runtime(17)]}
        self.assertEqual(run.simulator(env, "iPhone")[0], "phone26")
        self.assertEqual(run.simulator(env, "iPhone", 17)[0], "phone17")
        self.assertEqual(run.simulator(env, "iPad")[0], "tablet")
        with self.assertRaisesRegex(run.Blocked, "iOS 18.x"):
            run.simulator(env, "iPhone", 18)
        with self.assertRaises(run.Blocked):
            run.simulator({"runtimes": [runtime(16)]}, "iPhone")

    def test_no_physical_install_without_explicit_test_id(self):
        with patch("sys.argv", ["run.py", "--device", "a" * 40, "--team", "A" * 10,
                                "--bundle", "com.minis.animuse"]), patch("sys.stderr"), patch("run.run") as launch:
            with self.assertRaises(SystemExit):
                run.main()
            launch.assert_not_called()

    def test_focused_manifest_lists_only_exact_selected_identifiers(self):
        chosen = [run.EXTRA[0], run.TESTS[-1]]
        argv = ["run.py", "--list", "--ios-major", "17", "--case", chosen[0], "--case", chosen[1]]
        output = io.StringIO()
        with patch("sys.argv", argv), contextlib.redirect_stdout(output), patch("run.run") as launch:
            run.main()
            launch.assert_not_called()
        self.assertEqual(output.getvalue().splitlines()[1:], chosen)

    def test_walk_cloth_and_art_fixtures_are_focusable_without_expanding_production(self):
        # These are test class names, not the names of their Swift source files.
        chosen = [
            "AnimuseNativeTests/ProductionAgentTests/testTravelOnlyWalkDecodingClockAndReview",
            "AnimuseNativeTests/ProductionAgentTests/testAutomaticWalkHoldsBothFeetAndRecoversAuthoredHeadOnReopen",
            "AnimuseNativeTests/DirectorIdentityAnchorTests/testDrapesFollowActorAcrossWalkButIgnoreCameraAndResetAtCuts",
            "AnimuseNativeTests/DirectorIdentityAnchorTests/testDrapeContactAndReflection",
            "AnimuseNativeTests/DirectorIdentityAnchorTests/testClothEdgesCannotCrossEachOtherOrTunnelThroughWrist",
            "AnimuseNativeTests/DirectorIdentityAnchorTests/testLiveDrapeIsSeekableAndUsesEditedMotionWithoutRebaking",
            "AnimuseNativeTests/DirectorIdentityAnchorTests/testOcclusionCompletesOnlyAnOpaqueSameColourGapAndChangesRank",
            "AnimuseNativeTests/DirectorIdentityAnchorTests/testViewRegistrationRejectsBeltMovedToCollar",
        ]
        self.assertTrue(set(chosen).isdisjoint((*run.TESTS, *run.PRODUCTION)))
        argv = ["run.py", "--list"]
        for name in chosen:
            argv.extend(["--case", name])
        output = io.StringIO()
        with patch("sys.argv", argv), contextlib.redirect_stdout(output), patch("run.run") as launch:
            run.main()  # checks the Swift declarations before listing the exact selectors
            launch.assert_not_called()
        self.assertEqual(output.getvalue().splitlines()[1:], chosen)

    def test_invalid_focus_never_starts_apple_tools(self):
        for arg in (["--case", run.TESTS[0] + "*"],
                    ["--case", run.TESTS[0], "--case", run.TESTS[0]],
                    ["--case", run.TESTS[0], "--extended"],
                    ["--ios-major", "16"], ["--ios-major", "17", "--device", "a" * 40]):
            with self.subTest(arg=arg), patch("sys.argv", ["run.py", "--list", *arg]), \
                    contextlib.redirect_stderr(io.StringIO()), patch("run.run") as launch:
                with self.assertRaises(SystemExit):
                    run.main()
                launch.assert_not_called()


if __name__ == "__main__":
    unittest.main()
