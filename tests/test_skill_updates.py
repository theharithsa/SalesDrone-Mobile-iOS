"""Exercise the PR gate against real commits, including diverged branches."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

CHECK = Path(__file__).resolve().parents[1] / 'scripts/check_skill_updates.py'
APP = 'skills/service-app/SKILL.md'
APP_LOG = 'skills/service-app/continuation.md'
CI = 'skills/service-ci/SKILL.md'
CI_LOG = 'skills/service-ci/continuation.md'


class SkillUpdatesTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.git('init', '-q', '-b', 'main')
        self.git('config', 'user.name', 'Synthetic checks')
        self.git('config', 'user.email', 'checks@example.invalid')
        catalog = {
            'skills': [{'id': 'app', 'path': APP}, {'id': 'ci', 'path': CI}],
            'services': [
                {'skillId': 'app', 'sourcePaths': ['App'], 'contracts': ['docs/api.md'], 'continuation': APP_LOG},
                {'skillId': 'ci', 'sourcePaths': ['.github', 'tests'], 'contracts': [], 'continuation': CI_LOG},
            ],
        }
        self.base = self.commit({
            'skills/catalog.json': json.dumps(catalog), 'App/entry.swift': 'old',
            APP: 'App steps', APP_LOG: 'App handoff', CI: 'CI steps', CI_LOG: 'CI handoff',
        })

    def git(self, *args):
        return subprocess.check_output(['git', *args], cwd=self.root, encoding='utf-8', stderr=subprocess.PIPE).strip()

    def commit(self, updates):
        for path, text in updates.items():
            file = self.root / path
            file.parent.mkdir(parents=True, exist_ok=True)
            if text is None:
                file.unlink()
            else:
                file.write_text(text + '\n', encoding='utf-8')
        self.git('add', '-A')
        self.git('-c', 'commit.gpgsign=false', 'commit', '-qm', 'Fixture')
        return self.git('rev-parse', 'HEAD')

    def gate(self, expected_error=None):
        result = subprocess.run([sys.executable, '-I', str(CHECK), self.base, 'HEAD'], cwd=self.root,
                                capture_output=True, encoding='utf-8', timeout=15)
        if expected_error:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(expected_error, result.stderr)
        else:
            self.assertEqual(result.returncode, 0, result.stderr)

    def test_docs_also_require_a_matching_pair(self):
        self.commit({'README.md': 'Document behavior', 'skills/README.md': 'Index'})
        self.gate('SKILL.md')
        self.commit({CI: 'New operation', APP_LOG: 'Tested'})
        self.gate(CI_LOG)
        self.commit({CI_LOG: 'Tested', APP_LOG: 'App handoff'})
        self.gate()

    def test_each_owner_is_required_even_when_catalog_changes(self):
        self.commit({'App/entry.swift': None, '.github/workflows/check.yml': 'new',
                     'skills/catalog.json': '{}', CI: 'New CI steps', CI_LOG: 'Validated'})
        self.gate(APP)
        self.commit({APP: 'Remove entry point'})
        self.gate(APP_LOG)
        self.commit({APP_LOG: 'Checked replacement'})
        self.gate()

    def test_comments_whitespace_removal_and_reverts_do_not_count(self):
        self.commit({'docs/api.md': 'Changed contract', APP: 'App  steps\n<!-- placeholder -->', APP_LOG: 'Updated'})
        self.gate(APP)
        self.commit({APP: 'New guidance'})
        self.gate()
        self.commit({APP: 'App steps'})
        self.gate(APP)
        self.commit({APP: 'New guidance', APP_LOG: None})
        self.gate(APP_LOG)

    def test_changes_on_target_or_in_worktree_cannot_satisfy_pr(self):
        start = self.base
        self.base = self.commit({CI: 'Revised runs', CI_LOG: 'Reviewed'})
        self.git('switch', '-qc', 'topic', start)
        self.commit({'tests/case.py': 'new'})
        (self.root / CI).write_text('working copy', encoding='utf-8')
        self.gate(CI)
        self.commit({CI: 'Revised runs', CI_LOG: 'Reviewed'})
        self.gate(CI)
        self.commit({CI: 'New test', CI_LOG: 'Passed the new case'})
        self.gate()
