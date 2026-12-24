import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent.parent / "claude/skills/prq-tasks-from-commits/scripts"
sys.path.insert(0, str(SCRIPTS))

from collect_commits import find_repos  # noqa: E402


class FindReposTest(unittest.TestCase):
    def test_finds_repositories_inside_the_groups_of_a_client(self) -> None:
        expected = ["guiacereza.tech/prq/api", "rappi", "stores/chisa.co"]
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            for repo in expected:
                (root / repo / ".git").mkdir(parents=True)
            found = sorted(str(Path(repo).relative_to(root)) for repo in find_repos(str(root)))
        self.assertEqual(found, expected)

    def test_scans_the_cereza_projects_by_default(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder).resolve()
            for repo in ("cereza/stores/chisa.co", "dubo/dubo-shopify"):
                subprocess.run(["git", "init", "-q", str(home / "Projects" / repo)], check=True)
            report = subprocess.run(
                [sys.executable, "-B", str(SCRIPTS / "collect_commits.py"), "--no-fetch"],
                check=True, capture_output=True, text=True, cwd=home, env={**os.environ, "HOME": str(home)},
            )
        self.assertEqual([repo["name"] for repo in json.loads(report.stdout)["repos"]], ["chisa.co"])

    def test_reports_a_commit_once_when_two_clones_have_it(self) -> None:
        git = ["git", "-c", "user.name=me", "-c", "user.email=me@example.com", "-c", "commit.gpgsign=false"]
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            subprocess.run([*git, "init", "-q", str(root / "site")], check=True)
            subprocess.run([*git, "-C", str(root / "site"), "commit", "-q", "--allow-empty", "-m", "feat: one"], check=True)
            subprocess.run([*git, "clone", "-q", str(root / "site"), str(root / "site_bk")], check=True, capture_output=True)
            report = subprocess.run(
                [sys.executable, "-B", str(SCRIPTS / "collect_commits.py"), str(root), "--days", "1", "--no-fetch",
                 "--author", "me"],
                check=True, capture_output=True, text=True,
            )
        counts = {repo["name"]: repo["commit_count"] for repo in json.loads(report.stdout)["repos"]}
        self.assertEqual(counts.get("site"), 1)
        self.assertEqual(counts.get("site_bk", 0), 0)


if __name__ == "__main__":
    unittest.main()
