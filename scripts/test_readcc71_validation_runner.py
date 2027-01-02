#!/usr/bin/env python3
"""Offline negative tests of the 71 fixture gate, never Swift/App acceptance."""
import copy
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import run_readcc71_validation as gate

IDENTITY = dict(head_sha='a' * 40, manifest_sha256='b' * 64, run_id=None, run_attempt=None)


def result(name='tmdb'):
    ids = list(gate.REQUIRED.get(name, ()))
    ids += [name + '.Source.test_contract_' + str(i) for i in range(gate.EXPECTED_COUNTS[name] - len(ids))]
    return dict(exit_code=0, unittest_success=True, tests_run=len(ids),
                cases=[dict(id=value, status='passed') for value in ids])


class Fixture71Evaluation(unittest.TestCase):
    def test_required_fixtures_are_explicit_and_real_methods_exist(self):
        root = Path(__file__).resolve().parents[1]
        for name, target in gate.SUITES:
            text = (root / target).read_text()
            for value in gate.REQUIRED.get(name, ()):
                method = value.split('.')[-1]
                self.assertIn('def ' + method + '(', text)
                self.assertEqual(gate.evaluate_suite(result(name), name, False), ([], []))
        self.assertEqual(len(gate.SUITES), 3)
        self.assertEqual(sum(map(len, gate.REQUIRED.values())), 2)

    def test_fixed_suite_counts_cannot_be_replaced_with_fewer_cases(self):
        for name, count in gate.EXPECTED_COUNTS.items():
            data = result(name)
            data['cases'].append(dict(id=name + '.Source.extra', status='passed'))
            data['tests_run'] += 1
            self.assertIn('fixed suite test count mismatch', gate.evaluate_suite(data, name, False)[0])
        self.assertEqual(gate.EXPECTED_COUNTS, {'tmdb': 14, 'share': 5, 'native-blue': 10})
        self.assertEqual(sum(gate.EXPECTED_COUNTS.values()), 29)

    def test_all_actual_suite_ids_and_counts_match_declared_contract(self):
        import importlib.util
        root = Path(__file__).resolve().parents[1]
        for name, target in gate.SUITES:
            spec = importlib.util.spec_from_file_location(Path(target).stem, root / target)
            module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
            suite = unittest.defaultTestLoader.loadTestsFromModule(module)
            self.assertEqual(suite.countTestCases(), gate.EXPECTED_COUNTS[name])

    def test_zero_skips_required_even_when_unittest_calls_them_success(self):
        data = result()
        data['cases'][0]['status'] = 'skipped'
        errors, _ = gate.evaluate_suite(data, 'tmdb', False)
        self.assertTrue(errors)
        self.assertEqual(gate.evaluate_suite(data, 'tmdb', True)[0], [])
        data['cases'][0]['id'] = 'unexpected.source.skip'
        self.assertTrue(gate.evaluate_suite(data, 'tmdb', True)[0])

    def test_missing_required_duplicate_count_mismatch_and_bad_status_rejected(self):
        for alteration in ('missing', 'duplicate', 'count', 'bool', 'failed', 'error',
                           'expected_failure', 'unexpected_success', 'started'):
            data = result()
            if alteration == 'missing': data['cases'][0]['id'] = 'unrelated.method'
            elif alteration == 'duplicate': data['cases'][1]['id'] = data['cases'][0]['id']
            elif alteration == 'count': data['tests_run'] = 0
            elif alteration == 'bool': data['tests_run'] = True
            else: data['cases'][0]['status'] = alteration
            with self.subTest(alteration=alteration):
                self.assertTrue(gate.evaluate_suite(data, 'tmdb', False)[0])
        for field, value in (('exit_code', 1), ('unittest_success', False)):
            data = result(); data[field] = value
            self.assertTrue(gate.evaluate_suite(data, 'tmdb', False)[0])


class Fixture71Execution(unittest.TestCase):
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
        self.assertEqual((code, summary['acceptance'], calls), (0, 'LOCAL_ONLY', 3))
        self.assertFalse(summary['native_fixture_pass'])
        self.assertFalse(summary['full_app_ui_tested'])

    def test_allow_missing_is_forbidden_in_ci_even_with_compiler(self):
        with tempfile.TemporaryDirectory() as temp:
            code, summary, calls = self.invoke(Path(temp), True, True, True)
        self.assertEqual((code, summary['acceptance'], calls), (1, 'FAIL', 0))

    def test_mocked_complete_execution_has_no_ui_claim(self):
        with tempfile.TemporaryDirectory() as temp:
            code, summary, calls = self.invoke(Path(temp), True)
        self.assertEqual((code, summary['acceptance'], calls), (0, 'PASS', 3))
        self.assertTrue(summary['native_fixture_pass'])
        for field in ('device_tested', 'uikit_tested', 'full_app_ui_tested'):
            self.assertFalse(summary[field])

    def test_source_change_during_execution_rejects_result(self):
        with tempfile.TemporaryDirectory() as temp:
            code, summary, _ = self.invoke(Path(temp), True, snapshots=['c' * 64, 'd' * 64])
        self.assertEqual((code, summary['acceptance']), (1, 'FAIL'))
        self.assertIn('source inputs changed during validation', summary['errors'])

    def test_each_run_identity_field_is_bound_after_execution(self):
        for field in IDENTITY:
            with self.subTest(field=field), tempfile.TemporaryDirectory() as temp:
                root = Path(temp); out = root / 'output'
                changed = dict(IDENTITY); changed[field] = 'changed'
                with patch.object(gate.engine, 'identity', side_effect=[IDENTITY, changed]), \
                     patch.object(gate, 'snapshot', return_value='c' * 64), \
                     patch.object(gate.engine, 'swift_available', return_value=True), \
                     patch.object(gate.engine, 'run_suite', side_effect=lambda r, o, n, t: result(n)):
                    code = gate.run(root, out)
                summary = json.loads((out / 'summary.json').read_text())
                self.assertEqual((code, summary['native_fixture_pass']), (1, False))
                self.assertIn('run, commit or manifest identity changed', summary['errors'])

    def test_output_must_be_new(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp); out = root/'output'; out.mkdir()
            marker = out/'summary.json'; marker.write_text('old')
            with self.assertRaises(FileExistsError): gate.run(root, out)
            self.assertEqual(marker.read_text(), 'old')


if __name__ == '__main__':
    unittest.main(verbosity=2)
