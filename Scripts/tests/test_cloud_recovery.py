import importlib.util
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).parents[1]))
import candidate

spec = importlib.util.spec_from_file_location('recovery', Path(__file__).parents[1] / 'restore-cloud-release.py')
recovery = importlib.util.module_from_spec(spec)
spec.loader.exec_module(recovery)


class CloudRecovery(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.run = {'id':42, 'run_attempt':2, 'head_sha':'a' * 40, 'head_branch':'master',
                    'event':'workflow_dispatch', 'path':candidate.WORKFLOW,
                    'head_repository':{'full_name':candidate.REPOSITORY}}
        self.artifacts = [{'id':1, 'name':'computer-mcp-candidate-42-1', 'expired':False},
                          {'id':2, 'name':'computer-mcp-candidate-42-2', 'expired':False}]
        self.steps = [{'name':name, 'conclusion':'success'} for name in (
            'Build, sign, notarize, and verify release', 'Preserve immutable signed candidate')]
        self.history = {1:[dict(self.job(1), conclusion='success', steps=self.steps)]}
        self.artifact_count = None
        self.job_counts = {}
        self.downloads = []
        for patcher in (patch.object(recovery, 'ROOT', self.root),
                        patch.dict(os.environ, {'GITHUB_RUN_ID':'42', 'GITHUB_RUN_ATTEMPT':'2', 'GITHUB_SHA':'a' * 40}),
                        patch.object(recovery.subprocess, 'run'),
                        patch.object(recovery, 'api', side_effect=self.api),
                        patch.object(recovery, 'download', side_effect=self.download)):
            patcher.start()
            self.addCleanup(patcher.stop)

    def job(self, attempt):
        return {'id':100 + attempt, 'run_id':42, 'run_attempt':attempt,
                'head_sha':'a' * 40, 'name':'Build and publish signed release',
                'status':'completed', 'conclusion':'skipped', 'steps':[]}

    def api(self, path):
        path = path.split('?')[0]
        if path.endswith('/artifacts'):
            count = len(self.artifacts) if self.artifact_count is None else self.artifact_count
            return {'total_count':count, 'artifacts':self.artifacts}
        if path.endswith('/jobs'):
            attempt = int(path.split('/attempts/')[1].split('/')[0])
            jobs = self.history[attempt]
            return {'total_count':self.job_counts.get(attempt, len(jobs)), 'jobs':jobs}
        return self.run

    def skipped_history(self):
        self.run.update(id=42, run_attempt=3, head_sha='a' * 40)
        os.environ['GITHUB_RUN_ATTEMPT'] = '3'
        self.artifacts = [{'id':10, 'name':'interop-results-1', 'expired':False}]
        self.history = {attempt: [self.job(attempt)] for attempt in (1, 2)}
        self.artifact_count = None
        self.job_counts = {}

    def download(self, run, work, commit):
        self.downloads.append(run['run_attempt'])
        (work / 'candidate.json').write_text('{}')
        (work / 'candidate.tar.gz').write_bytes(b'candidate')
        (work / 'dist').mkdir()
        (work / 'dist/Product.dmg').write_bytes(b'signed bytes')

    def test_retry_restores_prior_candidate_without_using_current_attempt(self):
        self.assertEqual(recovery.restore(None), (True, False))
        self.assertEqual(self.downloads, [1])
        self.assertEqual((self.root / 'dist/Product.dmg').read_bytes(), b'signed bytes')

    def test_first_dispatch_needs_no_recovery(self):
        with patch.dict(os.environ, {'GITHUB_RUN_ATTEMPT':'1'}):
            self.assertEqual(recovery.restore(None), (False, False))
        self.assertEqual(self.downloads, [])

    def test_wrong_source_missing_candidate_or_unverified_build_stops_recovery(self):
        self.run['head_sha'] = 'b' * 40
        with self.assertRaisesRegex(ValueError, 'trusted master'):
            recovery.restore(None)
        self.run['head_sha'] = 'a' * 40
        self.steps[0]['conclusion'] = 'failure'
        with self.assertRaisesRegex(ValueError, 'protected build'):
            recovery.restore(None)
        self.artifacts.clear()
        with self.assertRaisesRegex(ValueError, 'no preserved'):
            recovery.restore(None)
        self.assertEqual(self.downloads, [])

    def test_publication_archive_must_belong_to_the_same_candidate(self):
        artifact = {'id':3, 'name':'computer-mcp-publication-42-1', 'expired':False}
        self.artifacts.append(artifact)
        archive = self.root / 'publication.zip'
        record = {'source_commit':'a' * 40, 'candidate':'42.1', 'assets':{'Product.dmg':'digest'}}
        with zipfile.ZipFile(archive, 'w') as stream:
            stream.writestr('publication-assets.json', json.dumps(record))
            stream.writestr('dist/Product.dmg', b'signed bytes')
        with patch.object(recovery, 'artifact_download', return_value=archive):
            self.assertEqual(recovery.restore(None), (True, True))
        self.assertEqual((self.root / '.agent/publication/dist/Product.dmg').read_bytes(), b'signed bytes')
        shutil.rmtree(self.root / 'dist')
        record['candidate'] = '42.2'
        with zipfile.ZipFile(archive, 'w') as stream:
            stream.writestr('publication-assets.json', json.dumps(record))
            stream.writestr('dist/Product.dmg', b'signed bytes')
        with patch.object(recovery, 'artifact_download', return_value=archive):
            with self.assertRaisesRegex(ValueError, 'another candidate'):
                recovery.restore(None)


    def test_skipped_attempts_allow_first_build_and_output(self):
        self.skipped_history()
        self.history[1].append(dict(self.job(1), id=999, name='Interop', conclusion='failure'))
        self.assertEqual(recovery.restore(None), (False, False))
        output = self.root / 'output'
        with patch.dict(os.environ, {'GITHUB_OUTPUT':str(output)}), patch.object(sys, 'argv', ['restore-cloud-release.py']):
            recovery.main()
        self.assertEqual(output.read_text(), 'candidate=false\npublication=false\n')
        self.assertEqual(self.downloads, [])

    def test_explicit_same_run_requires_candidate(self):
        self.skipped_history()
        with self.assertRaises(ValueError):
            recovery.restore(42)
        self.assertEqual(self.downloads, [])

    def test_prior_candidate_is_reused(self):
        self.skipped_history()
        self.artifacts.append({'id':1, 'name':'computer-mcp-candidate-42-1', 'expired':False})
        self.history[1][0].update(conclusion='success', steps=self.steps)
        self.assertEqual(recovery.restore(None), (True, False))
        self.assertEqual(self.downloads, [1])
        self.assertEqual((self.root / 'dist/Product.dmg').read_bytes(), b'signed bytes')

    def test_incomplete_or_contradictory_evidence_refuses_build(self):
        cases = {
            'failed': lambda: self.history[1][0].update(conclusion='failure'),
            'cancelled': lambda: self.history[1][0].update(conclusion='cancelled'),
            'started': lambda: self.history[1][0].update(steps=[{'name':'Build', 'conclusion':'failure'}]),
            'in progress': lambda: self.history[1][0].update(status='in_progress', conclusion=None),
            'missing steps': lambda: self.history[1][0].pop('steps'),
            'missing job': lambda: self.history[1].clear(),
            'wrong job': lambda: self.history[1][0].update(name='Interop'),
            'duplicate job': lambda: self.history[1].append(dict(self.history[1][0])),
            'wrong run': lambda: self.history[1][0].update(run_id=43),
            'wrong attempt': lambda: self.history[1][0].update(run_attempt=2),
            'wrong sha': lambda: self.history[1][0].update(head_sha='b' * 40),
            'truncated jobs': lambda: self.job_counts.update({1:2}),
            'truncated artifacts': lambda: setattr(self, 'artifact_count', 2),
            'expired candidate': lambda: self.artifacts.append({'id':2, 'name':'computer-mcp-candidate-42-1', 'expired':True}),
            'publication': lambda: self.artifacts.append({'id':3, 'name':'computer-mcp-publication-42-1', 'expired':False}),
            'wrong run identity': lambda: self.run.update(id=43),
            'wrong current attempt': lambda: self.run.update(run_attempt=2),
            'untrusted source': lambda: self.run.update(head_sha='b' * 40),
        }
        for name, change in cases.items():
            with self.subTest(name=name):
                self.skipped_history()
                change()
                with self.assertRaises((ValueError, KeyError)):
                    recovery.restore(None)
                self.assertEqual(self.downloads, [])

    def test_invalid_explicit_run_id_is_rejected_on_first_attempt_and_retry(self):
        for attempt in (1, 3):
            for run_id in (0, -1):
                with self.subTest(attempt=attempt, run_id=run_id):
                    self.skipped_history()
                    self.run['run_attempt'] = attempt
                    os.environ['GITHUB_RUN_ATTEMPT'] = str(attempt)
                    with self.assertRaises(ValueError):
                        recovery.restore(run_id)
        self.assertEqual(self.downloads, [])

    def test_started_latest_attempt_refuses_another_build(self):
        self.skipped_history()
        self.run['run_attempt'] = 4
        os.environ['GITHUB_RUN_ATTEMPT'] = '4'
        self.history[3] = [dict(self.job(3), conclusion='failure',
                                steps=[{'name':'Build', 'conclusion':'failure'}])]
        with self.assertRaises(ValueError):
            recovery.restore(None)
        self.assertEqual(self.downloads, [])

    def test_restore_failure_never_falls_back_to_build(self):
        self.skipped_history()
        self.artifacts.append({'id':1, 'name':'computer-mcp-candidate-42-1', 'expired':False})
        self.history[1][0].update(conclusion='success', steps=self.steps)
        with patch.object(recovery, 'download', side_effect=ValueError('bad candidate')):
            with self.assertRaises(ValueError):
                recovery.restore(None)


if __name__ == '__main__':
    unittest.main()
