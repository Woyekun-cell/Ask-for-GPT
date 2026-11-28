"""The generated reader consumes one private, coherent PaperLens revision."""
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import paper_skill_source as skill


FILES = (
    'SKILL.md', 'references/build.md', 'references/review.md', 'assets/reader.src.html',
    'scripts/extract_pdf.py', 'scripts/prepare_html.py', 'scripts/verify_evidence.py',
    'scripts/verify_browser.mjs',
)


@unittest.skipIf(os.name == 'nt', 'PaperLens integration uses the local macOS Skill')
class PaperSkillSourceTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.home = self.root / 'home'
        self.home.mkdir()
        self.bundle = self.root / 'bundle'
        self.installed = self.home / '.codex/skills/paperlens'
        self.legacy = self.installed.with_name('paper-reading-workflow')
        self.make_skill(self.bundle, 'bundled')

    def make_skill(self, directory, marker):
        for name in FILES:
            path = directory / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f'{marker}: {name}\n', encoding='utf-8')

    def snapshot(self, job='job'):
        work = self.root / job
        work.mkdir(mode=0o700)
        return skill.snapshot_workflow(work, self.bundle, self.home)

    def test_prefers_renamed_skill_and_keeps_job_bytes_after_a_future_update(self):
        self.make_skill(self.legacy, 'legacy')
        self.make_skill(self.installed, 'current')
        self.bundle = self.root / 'missing' / 'bundled'
        (self.installed / 'scripts/extra.py').write_text('ignored\n', encoding='utf-8')
        first = self.snapshot('first')
        self.make_skill(self.installed, 'updated')
        second = self.snapshot('second')
        for name in FILES:
            self.assertEqual((first / name).read_text(), f'current: {name}\n')
            self.assertEqual((second / name).read_text(), f'updated: {name}\n')
            self.assertEqual((second / name).stat().st_mode & 0o777, 0o600)
        self.assertFalse((first / 'scripts/extra.py').exists())
        first_source = json.loads((first / 'source.json').read_text())
        second_source = json.loads((second / 'source.json').read_text())
        self.assertEqual(first_source['source'], 'paperlens')
        self.assertNotEqual(first_source['revision'], second_source['revision'])

    def test_legacy_or_bundled_applies_only_when_preferred_source_is_absent(self):
        bundled = self.snapshot('bundled')
        self.assertEqual((bundled / 'SKILL.md').read_text(), 'bundled: SKILL.md\n')
        self.make_skill(self.legacy, 'legacy')
        legacy = self.snapshot('legacy')
        self.assertEqual((legacy / 'SKILL.md').read_text(), 'legacy: SKILL.md\n')
        self.installed.mkdir()
        with self.assertRaises(skill.WorkflowSourceError):
            self.snapshot('broken')

    def test_rejects_file_and_directory_symlinks(self):
        self.make_skill(self.installed, 'current')
        resource = self.installed / 'assets/reader.src.html'
        resource.unlink()
        resource.symlink_to(self.bundle / 'assets/reader.src.html')
        with self.assertRaises(skill.WorkflowSourceError):
            self.snapshot('linked-file')
        self.installed.rename(self.root / 'moved')
        self.installed.symlink_to(self.root / 'moved', target_is_directory=True)
        with self.assertRaises(skill.WorkflowSourceError):
            self.snapshot('linked-parent')

    def test_rejects_group_writable_scripts_and_hardlinks(self):
        self.make_skill(self.installed, 'current')
        script = self.installed / 'scripts/extract_pdf.py'
        script.chmod(0o666)
        with self.assertRaises(skill.WorkflowSourceError):
            self.snapshot('writable')
        script.unlink()
        os.link(self.bundle / 'scripts/extract_pdf.py', script)
        with self.assertRaises(skill.WorkflowSourceError):
            self.snapshot('hardlink')

    def test_detects_a_file_changed_after_it_was_read_before_publishing_snapshot(self):
        self.make_skill(self.installed, 'before')
        original = skill.platform.secure_open

        def simultaneous_edit(path, flags, *args, **kwargs):
            if path == self.installed / FILES[-1]:
                (self.installed / FILES[0]).write_text('during: SKILL.md\n')
            return original(path, flags, *args, **kwargs)

        with patch.object(skill.platform, 'secure_open', side_effect=simultaneous_edit):
            with self.assertRaises(skill.WorkflowSourceError):
                self.snapshot('editing')
        self.assertFalse((self.root / 'editing' / 'workflow-source').exists())
        following = self.snapshot('after')
        self.assertEqual((following / FILES[0]).read_text(), 'during: SKILL.md\n')
