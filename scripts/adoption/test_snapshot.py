"""Synthetic data only. Run with python3 -B scripts/adoption/test_snapshot.py."""

import json
import subprocess
import unittest
from copy import deepcopy
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import snapshot


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        output = patch.object(snapshot, "OUTPUT", Path(folder.name) / "adoption")
        self.folder = output.start()
        self.addCleanup(output.stop)
        traffic = [{"timestamp": f"2026-01-0{i}T00:00:00Z", "count": n, "uniques": 1}
                   for i, n in enumerate([1, 3, 3, 2, 1, 1, 99, 99], 1)]
        asset = {"id": 7, "name": "Cull.zip", "state": "uploaded", "download_count": 5}
        release = {"published_at": "2026-01-02", "tag_name": "v1", "draft": False,
                   "assets": [asset, dict(asset, id=8, name="Cull.zip.sha256")]}
        run = {"conclusion": "success", "updated_at": "2026-01-04", "run_attempt": 2,
               "actor": "private"}
        pages = [
            {"created_at": "2026-01-02", "stargazers_count": 3, "owner": "private"},
            {"views": traffic}, {"clones": traffic},
            [[dict(release, draft=True, assets=[dict(asset, id=9)])], [release]],
            [{"workflow_runs": [run]}, {"workflow_runs": [dict(run, conclusion="cancelled", run_attempt=1)]}],
        ]
        with patch.object(snapshot, "api", side_effect=pages):
            self.current = snapshot.snapshot(datetime(2026, 1, 8, tzinfo=timezone.utc))
        self.prior = deepcopy(self.current)
        self.prior["utc"] = "2026-01-07T00:00:00.000000Z"
        self.prior["traffic"].pop("2026-01-06")

    def test_launch_and_privacy(self):
        self.assertEqual(list(self.current["traffic"]), [f"2026-01-0{d}" for d in range(2, 7)])
        self.assertIn("8/10 views (80%)", snapshot.report(self.current))
        self.assertEqual(self.current["zips"], {"7": ["v1", 5]})
        self.assertEqual(self.current["ci"], dict(runs=2, passed=1, reruns=1, latest_update="2026-01-04"))
        self.assertNotIn("private", json.dumps(self.current))

    def test_compare_by_asset_id_and_new_dates_only(self):
        self.prior["stars"] = 4
        self.prior["traffic"]["2026-01-02"][0] = 100  # An older day was revised.
        self.prior["zips"] = {"7": ["v1", 3], "8": ["v2", 10], "9": ["v3", 6]}
        self.current["zips"].update({"10": ["v2", 12], "9": ["v3", 1]})
        text = snapshot.report(self.current, self.prior)
        for phrase in ["Stars 3 (-1)", "5 (+2)", "12 (first reading)", "1 (counter decreased)",
                       "Missing previously listed ZIPs (1)", "Views 1   Clones 1"]:
            self.assertIn(phrase, text)

    def test_discovery_limits_searches_and_does_not_store_private_referrers(self):
        search = {"items": [{"full_name": "private/repo"}, {"full_name": "melkeydev/Cull"}],
                  "total_count": 2, "incomplete_results": False}
        pages = [search, dict(search, items=search["items"][:1]), dict(search, incomplete_results=True)]
        sources = [{"referrer": host, "count": 8, "uniques": 4} for host in ("t.co", "private.test")]
        paths = [
            {"path": "/melkeydev/cull/blob/main/docs/agents.md", "title": "private", "count": 11, "uniques": 6},
            {"path": "/Melkeydev/cull/blob/private/docs/agents.md", "count": 88, "uniques": 42},
        ]
        with patch.object(snapshot, "github_get", side_effect=pages + [sources, paths]) as read:
            result = snapshot.visibility({"description": "private", "topics": ["macos"]})
        self.assertEqual(len(read.call_args_list), 5)
        self.assertTrue(read.call_args_list[-1].args[0].endswith("/traffic/popular/paths"))
        self.assertEqual(result["agentGuide"], [11, 6])
        self.assertIn("per_page=100", read.call_args_list[0].args[0])
        self.assertNotIn("private", json.dumps(result))
        text = snapshot.report(dict(self.current, discovery=result), self.prior)
        for phrase in ["position 2", "absent from first 1", "incomplete response", "Topics 1",
                       "t.co   8 views, 4 visitors", "github.com   outside reported list",
                       "Agent setup guide, rolling 14 days   11 views, 6 visitors"]:
            self.assertIn(phrase, text)

    def test_discovery_can_report_an_empty_search_without_changing_older_readings(self):
        empty = {"items": [], "total_count": 0, "incomplete_results": False}
        with patch.object(snapshot, "github_get", side_effect=[empty, empty, empty, [], []]):
            result = snapshot.visibility({})
        report = snapshot.report(dict(self.current, discovery=result))
        self.assertEqual(report.count("no results"), 3)
        self.assertIn("Agent setup guide, rolling 14 days   outside reported list", report)
        self.assertIsNone(result.pop("agentGuide"))
        self.assertNotIn("Agent setup guide", snapshot.report(dict(self.current, discovery=result)))
        self.assertNotIn("top referrers", snapshot.report(self.current, self.prior))

    def test_baseline_must_be_earlier_and_for_cull(self):
        for prior in [self.current, dict(self.prior, repo="other/repo")]:
            with self.assertRaisesRegex(SystemExit, "earlier Cull snapshot"):
                snapshot.report(self.current, prior)

    def test_incomplete_traffic(self):
        del self.current["traffic"]["2026-01-05"]
        text = snapshot.report(self.current, self.prior)
        self.assertIn("missing", text)
        self.assertNotIn("%", text)
        self.current["traffic"] = {"2026-02-01": [1, 1, 1, 1]}
        self.assertIn("gap", snapshot.report(self.current, self.prior))

    def test_local_snapshots_are_private_and_never_overwritten(self):
        with patch.object(snapshot, "snapshot", side_effect=[self.prior, self.current]):
            snapshot.run()
            self.assertIn(self.prior["utc"], snapshot.run())
        paths = list(self.folder.glob("*.json"))
        self.assertEqual(len(paths), 2)
        self.assertTrue(all(p.stat().st_mode & 0o077 == 0 for p in paths))
        for expected in [self.prior, self.current]:
            self.assertIn(expected, [json.loads(p.read_text()) for p in paths])

    def test_gh_permission_error_never_saves_partial_counts_or_raw_output(self):
        repo = subprocess.CompletedProcess("gh", 0, stdout=b'{"created_at":"2026-01-02"}')
        denied = subprocess.CalledProcessError(1, "gh", stderr=b"private")
        with patch("subprocess.run", side_effect=[repo, denied]) as gh:
            with self.assertRaisesRegex(SystemExit, "permissions") as error:
                snapshot.run()
        self.assertIn("GET", gh.call_args.args[0])
        self.assertNotIn("private", str(error.exception))
        self.assertEqual(list(self.folder.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
