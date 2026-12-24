import unittest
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

    def test_zero_coverage_is_reported_not_divided_by_zero(self):
        files=parse_lcov("SF:lib/empty.dart\nDA:1,0\nend_of_record\n","/workspace/repo")
        self.assertEqual(summarize(files)["Total"],(0,1))
        self.assertIn("0.0%",render_markdown(files))

if __name__=="__main__":
    unittest.main()
