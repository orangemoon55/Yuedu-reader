#!/usr/bin/env python3
"""Offline runner protocol tests. Synthetic suites are NOT native evidence."""
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest import mock

import run_readcc61_validation as subject


class ReadCC61RunnerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / 'scripts').mkdir()
        self.out = self.root / 'output'
        self.out.mkdir()
        self.identity = {'head_sha': 'a' * 40, 'manifest_sha256': 'b' * 64,
                         'run_id': None, 'run_attempt': None}
        self.env = mock.patch.dict(os.environ, {'GITHUB_ACTIONS': 'false'})
        self.env.start()
        self.addCleanup(self.env.stop)

    def summary(self):
        return json.loads((self.out / 'summary.json').read_text())

    def write_suite(self, body):
        path = self.root / 'scripts/synthetic.py'
        path.write_text('import unittest\nclass Synthetic(unittest.TestCase):\n' + body)
        return 'scripts/synthetic.py'

    def run_synthetic(self, body, available=True, allow=False):
        target = self.write_suite(body)
        with mock.patch.object(subject, 'identity', return_value=self.identity), \
                mock.patch.object(subject, 'swift_available', return_value=available):
            return subject.run_validation(self.root, self.out, allow,
                                          suites=(('synthetic', target),))

    def test_required_default_missing_swift_fails_before_child(self):
        with mock.patch.object(subject, 'identity', return_value=self.identity), \
                mock.patch.object(subject, 'swift_available', return_value=False), \
                mock.patch.object(subject, 'run_suite') as child:
            self.assertEqual(subject.run_validation(self.root, self.out), 1)
        child.assert_not_called()
        self.assertEqual(self.summary()['acceptance'], 'FAIL')
        self.assertFalse(self.summary()['native_fixture_pass'])
        self.assertEqual(self.summary()['tests_run'], 0)
        self.assertIn('required swiftc missing', self.summary()['errors'][0])

    def test_nonexecutable_or_broken_swift_probe_is_rejected(self):
        with mock.patch.object(subject.shutil, 'which', return_value=None):
            self.assertFalse(subject.swift_available())
        with mock.patch.object(subject.shutil, 'which', return_value='/synthetic/swiftc'), \
                mock.patch.object(subject.os, 'access', return_value=False):
            self.assertFalse(subject.swift_available())
        with mock.patch.object(subject.shutil, 'which', return_value='/synthetic/swiftc'), \
                mock.patch.object(subject.os, 'access', return_value=True), \
                mock.patch.object(subject.subprocess, 'run', side_effect=OSError('broken compiler')):
            self.assertFalse(subject.swift_available())

    def test_child_failure_cannot_pass(self):
        code = self.run_synthetic('    def test_failure(self): self.fail("synthetic failure")\n')
        self.assertEqual(code, 1)
        report = self.summary()
        self.assertEqual(report['acceptance'], 'FAIL')
        self.assertEqual(report['suites'][0]['cases'][0]['status'], 'failed')
        self.assertIn('synthetic failure', (self.out / 'synthetic.log').read_text())

    def test_child_success_with_skip_is_required_failure(self):
        code = self.run_synthetic('    def test_skip(self): self.skipTest("synthetic reason")\n')
        self.assertEqual(code, 1)
        report = self.summary()
        self.assertEqual(report['acceptance'], 'FAIL')
        self.assertTrue(report['suites'][0]['unittest_success'])
        self.assertEqual(report['skips'][0]['id'], 'synthetic.Synthetic.test_skip')
        self.assertEqual(report['skips'][0]['reason'], 'synthetic reason')

    def test_allow_missing_reports_only_known_swift_skip_as_partial(self):
        required = {'synthetic': ('synthetic.Synthetic.test_swift',)}
        with mock.patch.object(subject, 'REQUIRED_SWIFT', required):
            code = self.run_synthetic('    def test_swift(self): self.skipTest("swiftc unavailable")\n',
                                      available=False, allow=True)
        self.assertEqual(code, 0)
        report = self.summary()
        self.assertEqual(report['acceptance'], 'LOCAL_PARTIAL_NOT_NATIVE_PASS')
        self.assertFalse(report['native_fixture_pass'])
        self.assertEqual(len(report['skips']), 1)

    def test_allow_missing_unknown_skip_still_fails(self):
        self.assertEqual(self.run_synthetic('    def test_other(self): self.skipTest("other")\n',
                                           available=False, allow=True), 1)

    def test_allow_mode_with_compiler_still_rejects_skip(self):
        with mock.patch.object(subject, 'REQUIRED_SWIFT', {'synthetic': ('synthetic.Synthetic.test_swift',)}):
            self.assertEqual(self.run_synthetic('    def test_swift(self): self.skipTest("other")\n',
                                               available=True, allow=True), 1)

    def test_allow_missing_failure_cannot_pass(self):
        self.assertEqual(self.run_synthetic('    def test_failure(self): self.fail()\n',
                                           available=False, allow=True), 1)

    def test_allow_mode_forbidden_in_ci(self):
        with mock.patch.dict(os.environ, {'GITHUB_ACTIONS': 'true'}), \
                mock.patch.object(subject, 'identity', return_value=self.identity), \
                mock.patch.object(subject, 'run_suite') as child:
            self.assertEqual(subject.run_validation(self.root, self.out, True), 1)
        child.assert_not_called()
        self.assertIn('forbidden in CI', self.summary()['errors'][0])

    def test_missing_required_id_empty_suite_and_expected_failure_rejected(self):
        clean = {'exit_code': 0, 'unittest_success': True, 'tests_run': 1,
                 'cases': [{'id': 'synthetic.case', 'status': 'passed'}]}
        self.assertTrue(subject.evaluate(clean, ('missing.fixture',), False)[0])
        self.assertTrue(subject.evaluate({**clean, 'tests_run': 0, 'cases': []}, (), False)[0])
        self.assertTrue(subject.evaluate({**clean, 'cases': [{'id': 'x', 'status': 'expected_failure'}]}, (), False)[0])

    def test_failed_subtest_and_import_error_cannot_pass(self):
        self.assertEqual(self.run_synthetic('    def test_subtest(self):\n        with self.subTest(x=1): self.fail()\n'), 1)
        self.assertEqual(self.run_synthetic('    raise RuntimeError("import failed")\n'), 1)

    def test_clean_synthetic_protocol_records_ids_and_hashes(self):
        self.assertEqual(self.run_synthetic('    def test_ok(self): pass\n'), 0)
        report = self.summary()
        self.assertEqual(report['suites'][0]['cases'][0]['id'], 'synthetic.Synthetic.test_ok')
        self.assertEqual(report['head_sha'], self.identity['head_sha'])
        self.assertEqual(report['manifest_sha256'], self.identity['manifest_sha256'])
        self.assertEqual(report['suites'][0]['log_sha256'], subject.digest(self.out / 'synthetic.log'))
        self.assertEqual(report['suites'][0]['result_sha256'], subject.digest(self.out / 'synthetic.json'))

    def test_url_and_secret_are_redacted_from_logs(self):
        with mock.patch.dict(os.environ, {'FIXTURE_API_KEY': 'synthetic-sensitive-value'}):
            body = '    def test_output(self):\n        print("https://media.invalid/path?token=example synthetic-sensitive-value")\n'
            self.assertEqual(self.run_synthetic(body), 0)
        log = (self.out / 'synthetic.log').read_text()
        self.assertNotIn('https://', log)
        self.assertNotIn('synthetic-sensitive-value', log)
        self.assertIn('[URL REDACTED]', log)
        self.assertIn('[SECRET REDACTED]', log)

    def test_allow_mode_with_compiler_never_claims_native_pass(self):
        self.assertEqual(self.run_synthetic('    def test_ok(self): pass\n', available=True, allow=True), 0)
        self.assertEqual(self.summary()['acceptance'], 'LOCAL_PARTIAL_NOT_NATIVE_PASS')
        self.assertFalse(self.summary()['native_fixture_pass'])

    def test_json_redaction_preserves_quoted_values(self):
        path = self.out / 'quoted.json'
        subject.save_json(path, {'reason': 'quoted "https://media.invalid/example" and \\ path'})
        data = json.loads(path.read_text())
        self.assertNotIn('https://', data['reason'])
        self.assertIn('[URL REDACTED]', data['reason'])

    def test_fixed_fourteen_suites_and_both_decoder_fixtures_present(self):
        self.assertEqual(len(subject.SUITES), 14)
        self.assertEqual(dict(subject.SUITES)['player-all'], 'discover:test_player*.py')
        self.assertEqual(dict(subject.SUITES)['film-resolution'], 'scripts/test_film_resource_resolution.py')
        self.assertEqual(len(subject.REQUIRED_SWIFT['player-all']), 2)
        self.assertEqual(len(subject.REQUIRED_SWIFT['film-search']), 1)
        self.assertEqual(len(subject.REQUIRED_SWIFT['film-resolution']), 1)
        self.assertEqual(sum(map(len, subject.REQUIRED_SWIFT.values())), 11)


if __name__ == '__main__':
    unittest.main(verbosity=2)
