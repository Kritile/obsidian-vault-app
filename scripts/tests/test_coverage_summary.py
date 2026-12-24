import unittest
import pathlib
import subprocess
import sys
import tempfile
from scripts.coverage_summary import parse_lcov, summarize, render_markdown

class CoverageSummaryTests(unittest.TestCase):
    def test_unique_lines_across_records_and_scope(self):
        data = """TN:
SF:lib/src/core/a.dart
DA:1,0
DA:2,3
end_of_record
SF:lib/src/core/a.dart
DA:1,1
DA:3,0
end_of_record
SF:/workspace/repo/lib/src/app/b.dart
DA:10,1
DA:11,0
end_of_record
SF:/tmp/dependency/lib/external.dart
DA:1,1
end_of_record
SF:lib/src/core/generated.g.dart
DA:1,1
end_of_record
SF:test/a_test.dart
DA:1,1
end_of_record
"""
        files=parse_lcov(data,"/workspace/repo")
        self.assertEqual(set(files),{"lib/src/core/a.dart","lib/src/app/b.dart"})
        self.assertEqual(summarize(files)["Total"],(3,5))
        self.assertEqual(summarize(files)["Core"],(2,3))
        self.assertEqual(summarize(files)["App"],(1,2))
        summary=render_markdown(files)
        self.assertIn("| Total | 3 | 5 | 60.0% |",summary)
        self.assertIn("| Core | 2 | 3 | 66.7% |",summary)

    def test_cli_floors_report_and_reject_regressions_with_exact_ratios(self):
        script = pathlib.Path(__file__).resolve().parents[1] / "coverage_summary.py"
        with tempfile.TemporaryDirectory() as temp:
            path = pathlib.Path(temp) / "lcov.info"
            path.write_text("SF:lib/src/core/a.dart\nDA:1,1\nDA:2,1\nDA:3,0\nend_of_record\n", encoding="utf-8")
            ok = subprocess.run([sys.executable, str(script), str(path), "--min-total", "66", "--min-core", "66"], capture_output=True, text=True)
            self.assertEqual(ok.returncode, 0, ok.stderr)
            self.assertIn("Coverage floor", ok.stdout)
            bad = subprocess.run([sys.executable, str(script), str(path), "--min-total", "67"], capture_output=True, text=True)
            self.assertNotEqual(bad.returncode, 0)
            self.assertIn("67%", bad.stdout)
            self.assertIn("Total", bad.stderr)

    def test_tagged_release_enforces_the_same_coverage_gate_as_normal_ci(self):
        workflows = pathlib.Path(__file__).resolve().parents[2] / ".github" / "workflows"
        for filename in ("flutter.yml", "release.yml"):
            source = (workflows / filename).read_text(encoding="utf-8")
            self.assertIn("flutter test --coverage", source, filename)
            self.assertRegex(source, r"coverage_summary\.py coverage/lcov\.info[^\n]*--min-total 65 --min-core 80", filename)
            self.assertIn('exit "$result"', source, filename)

    def test_windows_drive_paths_match_case_insensitively_without_sibling_leak(self):
        data = "SF:c:\\Users\\Pasha\\repo\\lib\\src\\core\\a.dart\nDA:1,1\nend_of_record\nSF:C:\\Users\\Pasha\\repo-other\\lib\\external.dart\nDA:1,1\nend_of_record\n"
        files = parse_lcov(data, "C:/Users/Pasha/Repo")
        self.assertEqual(set(files), {"lib/src/core/a.dart"})

    def test_zero_coverage_is_reported_not_divided_by_zero(self):
        files=parse_lcov("SF:lib/empty.dart\nDA:1,0\nend_of_record\n","/workspace/repo")
        self.assertEqual(summarize(files)["Total"],(0,1))
        self.assertIn("0.0%",render_markdown(files))

if __name__=="__main__":
    unittest.main()
