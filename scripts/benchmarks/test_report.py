import unittest

import report


class ReleaseTests(unittest.TestCase):
    def test_previous_stable_version_skips_reruns_and_newer_releases(self):
        releases = [
            {"tag_name": "v1.1.0"}, {"tag_name": "1.0.0"},
            {"tag_name": "0.99.0", "prerelease": True},
            {"tag_name": "0.98.0", "draft": True},
            {"tag_name": "0.9.1"}, {"tag_name": "v0.10.0"},
            {"tag_name": "0.11.0-rc1"}, {"tag_name": "invalid"},
        ]
        self.assertEqual(report.previous(releases, "v1.0.0")["tag_name"], "v0.10.0")

    def test_first_release_has_no_comparison(self):
        self.assertIsNone(report.previous([{"tag_name": "1.0.0"}], "1.0.0"))

    def test_incomplete_or_nonfinite_readings_are_not_a_median(self):
        self.assertEqual(report.cell([None, None, None, 2, 3, 4], "J"), "—")
        self.assertEqual(report.cell([None, 1], "J"), "—")
        self.assertEqual(report.cell([1, 2, 3, 4, None, float("nan")], "J"), "2.5 J")

    def test_only_stable_release_tags_are_accepted(self):
        for tag in ("v1.2.3", "1.2.3"):
            self.assertEqual(report.version(tag), (1, 2, 3))
        for tag in ("v1.2", "1.2.3-rc1", "v01.2.3", "１.２.３", "nightly"):
            self.assertIsNone(report.version(tag))

    def test_missing_counter_is_never_reported_as_zero(self):
        self.assertEqual(report.cell([None, None], "mJ/min"), "—")
        self.assertEqual(report.cell([0, 0], "%"), "0%")

    def test_table_keeps_regressions_and_uses_medians(self):
        text = report.table("Search", ["v1", "v2"], [("Load", "ms", [[3, 1, 2], [4, 9, 5]])])
        self.assertIn("| Search | v1 | v2 |", text)
        self.assertIn("| Load | 2 ms | 5 ms |", text)


if __name__ == "__main__":
    unittest.main()
