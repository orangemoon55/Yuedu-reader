#!/usr/bin/env python3
"""Offline negative tests of the 70 fixture gate, never Swift/App acceptance."""
import copy
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import run_readcc70_validation as gate

IDENTITY = dict(head_sha='a' * 40, manifest_sha256='b' * 64, run_id=None, run_attempt=None)


def result(name='reading'):
    ids = gate.REQUIRED.get(name, (name + '.Source.test_contract',))
    return dict(exit_code=0, unittest_success=True, tests_run=len(ids),
                cases=[dict(id=value, status='passed') for value in ids])


class Fixture70Evaluation(unittest.TestCase):
    def test_required_fixtures_are_explicit_and_real_methods_exist(self):
        root = Path(__file__).resolve().parents[1]
        for name, target in gate.SUITES:
            text = (root / target).read_text()
            for value in gate.REQUIRED.get(name, ()):
                method = value.split('.')[-1]
                self.assertIn('def ' + method + '(', text)
                self.assertEqual(gate.evaluate_suite(result(name), name, False), ([], []))
        self.assertEqual(len(gate.SUITES), 11)
        self.assertEqual(sum(map(len, gate.REQUIRED.values())), 6)

    def test_zero_skips_required_even_when_unittest_calls_them_success(self):
        data = result()
        data['cases'][0]['status'] = 'skipped'
        errors, _ = gate.evaluate_suite(data, 'reading', False)
        self.assertTrue(errors)
        self.assertEqual(gate.evaluate_suite(data, 'reading', True)[0], [])
        data['cases'][0]['id'] = 'unexpected.source.skip'
        self.assertTrue(gate.evaluate_suite(data, 'reading', True)[0])

    def test_missing_required_duplicate_count_mismatch_and_bad_status_rejected(self):
        for alteration in ('missing', 'duplicate', 'count', 'bool', 'failed', 'error',
                           'expected_failure', 'unexpected_success', 'started'):
            data = result()
            if alteration == 'missing': data['cases'][0]['id'] = 'unrelated.method'
            elif alteration == 'duplicate': data['cases'] *= 2; data['tests_run'] = 2
            elif alteration == 'count': data['tests_run'] = 0
            elif alteration == 'bool': data['tests_run'] = True
            else: data['cases'][0]['status'] = alteration
            with self.subTest(alteration=alteration):
                self.assertTrue(gate.evaluate_suite(data, 'reading', False)[0])
        for field, value in (('exit_code', 1), ('unittest_success', False)):
            data = result(); data[field] = value
            self.assertTrue(gate.evaluate_suite(data, 'reading', False)[0])


class Fixture70Execution(unittest.TestCase):
    def invoke(self, root, available, allow=False, ci=False, data=None, snapshots=None):
        out = root / 'output'
        with patch.dict(os.environ, {'GITHUB_ACTIONS': 'true' if ci else 'false'}), \
             patch.object(gate.engine, 'identity', return_value=IDENTITY), \
             patch.object(gate, 'snapshot', side_effect=snapshots or ['c' * 64, 'c' * 64]), \
             patch.object(gate.engine, 'swift_available', return_value=available), \
             patch.object(gate.engine, 'run_suite', side_effect=lambda r, o, n, t: copy.deepcopy(data or result(n))) as run:
            code = gate.run(root, out, allow)
            summary = json.loads((out / 'summary.json').read_text())
            return code, summary, run.call_count

    def test_default_missing_compiler_fails_before_suites(self):
        with tempfile.TemporaryDirectory() as temp:
            code, summary, calls = self.invoke(Path(temp), False)
        self.assertEqual((code, summary['acceptance'], calls), (1, 'FAIL', 0))
        self.assertFalse(summary['native_fixture_pass'])

    def test_local_only_can_never_be_native_pass(self):
        with tempfile.TemporaryDirectory() as temp:
            code, summary, calls = self.invoke(Path(temp), False, True)
        self.assertEqual((code, summary['acceptance'], calls), (0, 'LOCAL_ONLY', 11))
        self.assertFalse(summary['native_fixture_pass'])
        self.assertFalse(summary['full_app_ui_tested'])

    def test_allow_missing_is_forbidden_in_ci_even_with_compiler(self):
        with tempfile.TemporaryDirectory() as temp:
            code, summary, calls = self.invoke(Path(temp), True, True, True)
        self.assertEqual((code, summary['acceptance'], calls), (1, 'FAIL', 0))

    def test_mocked_complete_execution_has_no_ui_claim(self):
        with tempfile.TemporaryDirectory() as temp:
            code, summary, calls = self.invoke(Path(temp), True)
        self.assertEqual((code, summary['acceptance'], calls), (0, 'PASS', 11))
        self.assertTrue(summary['native_fixture_pass'])
        for field in ('device_tested', 'uikit_tested', 'full_app_ui_tested'):
            self.assertFalse(summary[field])

    def test_source_change_during_execution_rejects_result(self):
        with tempfile.TemporaryDirectory() as temp:
            code, summary, _ = self.invoke(Path(temp), True, snapshots=['c' * 64, 'd' * 64])
        self.assertEqual((code, summary['acceptance']), (1, 'FAIL'))
        self.assertIn('source inputs changed during validation', summary['errors'])

    def test_output_must_be_new(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp); out = root/'output'; out.mkdir()
            marker = out/'summary.json'; marker.write_text('old')
            with self.assertRaises(FileExistsError): gate.run(root, out)
            self.assertEqual(marker.read_text(), 'old')


if __name__ == '__main__':
    unittest.main(verbosity=2)
