"""Offline checks only: validate the receipt checker, not the actual keyboard."""
import unittest, copy, re, tempfile, json
from unittest.mock import patch
from pathlib import Path
import channel_app_ui70 as runner

ROOT = Path(__file__).resolve().parents[1]
UI = (ROOT/'Tests/iOS-UI/ChannelPanelSearchUITests.swift').read_text()

class ChannelAppReceipt(unittest.TestCase):
    def setUp(self):
        self.summary = dict(result='Passed',passedTests=3,totalTestCount=3,skippedTests=0,expectedFailures=0,failedTests=0)
        self.cases = [dict(name=name+'()', nodeType='Test Case',result='Passed') for name in sorted(runner.EXPECTED)]
        self.suite = dict(name='ChannelPanelSearchUITests', nodeType='Test Suite', children=self.cases)
        self.tree = dict(testNodes=[self.suite])

    def test_expected_suite_matches_real_methods(self):
        self.assertEqual(set(re.findall(r'func (test\w+)\(',UI)),runner.EXPECTED)
        runner.validate(self.summary,self.tree)

    def test_reject_zero_skip_failure_retry(self):
        for key,value in [('totalTestCount',0),('passedTests',2),('skippedTests',1),('failedTests',1),('expectedFailures',1),('result','Failed')]:
            with self.subTest(key=key),self.assertRaises(ValueError):
                runner.validate({**self.summary,key:value},self.tree)
        for rows in [[], self.cases[1:], self.cases+[self.cases[0]], [self.cases[0]]*3]:
            with self.assertRaises(ValueError):
                runner.validate(self.summary,dict(testNodes=[dict(self.suite,children=rows)]))

    def test_reject_wrong_suite_and_skipped_case(self):
        for suite in ('ChannelPanelSearchEditingTests', 'NotChannelPanelSearchUITests','ChannelPanelSearchUITestsOld'):
            with self.subTest(suite=suite),self.assertRaises(ValueError):
                runner.validate(self.summary,dict(testNodes=[dict(self.suite,name=suite)]))
        self.cases[0]['result']='Skipped'
        with self.assertRaises(ValueError): runner.validate(self.summary,self.tree)

    def test_accept_synthetic_wrapper_and_consistent_case_identifiers(self):
        for prefix in ('', 'yuedu appUITests/', 'yuedu_appUITests/'):
            tree = copy.deepcopy(self.tree)
            for case in tree['testNodes'][0]['children']:
                case['nodeIdentifier'] = prefix + 'ChannelPanelSearchUITests/' + case['name']
            tree['testNodes'] = [dict(name='All tests', nodeType='Test Plan', result='Passed',
                                      children=tree['testNodes'])]
            runner.validate(self.summary, tree)

    def test_reject_noninteger_missing_and_wrong_counts(self):
        keys = ('passedTests', 'totalTestCount', 'skippedTests', 'failedTests', 'expectedFailures')
        for key in keys:
            for value in (True, False, float(self.summary[key]), str(self.summary[key]), None, [], {}):
                with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                    runner.validate({**self.summary, key: value}, self.tree)
            missing = dict(self.summary)
            del missing[key]
            with self.subTest(missing=key), self.assertRaises(ValueError):
                runner.validate(missing, self.tree)

    def test_reject_failed_wrapper_and_failed_attempt_under_passed_case(self):
        for result in ('Failed', 'Skipped', 'Expected Failure', 'Unknown', None):
            tree = copy.deepcopy(self.tree)
            tree['testNodes'][0]['result'] = result
            with self.subTest(wrapper=result), self.assertRaises(ValueError):
                runner.validate(self.summary, tree)
            tree = copy.deepcopy(self.tree)
            tree['testNodes'][0]['children'][0]['children'] = [
                dict(name='Attempt 1', nodeType='Test Case Run', result=result)]
            with self.subTest(attempt=result), self.assertRaises(ValueError):
                runner.validate(self.summary, tree)

    def test_reject_successful_repetition_or_expanded_case_too(self):
        for kind in ('Test Case Run', 'Repetition', 'Test Repetition'):
            node = dict(name='Attempt 1', nodeType=kind, result='Passed')
            tree = copy.deepcopy(self.tree)
            tree['testNodes'][0]['children'][0]['children'] = [node]
            with self.subTest(child=kind), self.assertRaises(ValueError):
                runner.validate(self.summary, tree)
            tree = copy.deepcopy(self.tree)
            tree['testNodes'][0]['children'].append(node)
            with self.subTest(sibling=kind), self.assertRaises(ValueError):
                runner.validate(self.summary, tree)

    def test_reject_contradictory_failure_list(self):
        runner.validate({**self.summary, 'testFailures': []}, self.tree)
        for failures in ([dict(message='failed')], None, {}, 0, False, ''):
            with self.subTest(failures=failures), self.assertRaises(ValueError):
                runner.validate({**self.summary, 'testFailures': failures}, self.tree)

    def test_reject_malformed_tree_shapes(self):
        for summary, tree in ((None, self.tree), ([], self.tree), (self.summary, None),
                              (self.summary, []), (self.summary, {}),
                              (self.summary, dict(testNodes=[])),
                              (self.summary, dict(testNodes={})),
                              (self.summary, dict(testNodes=[None])),
                              (self.summary, dict(testNodes=[dict(name='suite', children=None)]))):
            with self.subTest(summary=summary, tree=tree), self.assertRaises(ValueError):
                runner.validate(summary, tree)

    def test_reject_disagreeing_identifier_and_qualified_case_name(self):
        name = self.cases[0]['name']
        for identifier in (None, '', name, 'WrongSuite/' + name,
                           'ChannelPanelSearchUITests/testWrongMethod()',
                           'OtherTarget/ChannelPanelSearchUITests/' + name,
                           'a/b/ChannelPanelSearchUITests/' + name):
            tree = copy.deepcopy(self.tree)
            tree['testNodes'][0]['children'][0]['nodeIdentifier'] = identifier
            with self.subTest(identifier=identifier), self.assertRaises(ValueError):
                runner.validate(self.summary, tree)
        for name in ('WrongSuite.' + self.cases[0]['name'], self.cases[0]['name'] + 'junk'):
            tree = copy.deepcopy(self.tree)
            tree['testNodes'][0]['children'][0]['name'] = name
            with self.subTest(name=name), self.assertRaises(ValueError):
                runner.validate(self.summary, tree)

    def test_reject_suite_name_without_suite_type(self):
        for kind in (None, 'Test Plan', 'Test Case Run'):
            tree = copy.deepcopy(self.tree)
            tree['testNodes'][0]['nodeType'] = kind
            with self.subTest(kind=kind), self.assertRaises(ValueError):
                runner.validate(self.summary, tree)

    def test_parent_suite_identity_must_not_contradict_case(self):
        name = self.cases[0]['name']
        for suite_id in ('WrongSuite', None, '', 'OtherTarget/ChannelPanelSearchUITests',
                         'OtherModule.ChannelPanelSearchUITests'):
            tree = copy.deepcopy(self.tree)
            parent = tree['testNodes'][0]
            parent['name'] = 'GoodModule.ChannelPanelSearchUITests'
            parent['nodeIdentifier'] = suite_id
            for case in parent['children']:
                case['nodeIdentifier'] = 'GoodModule.ChannelPanelSearchUITests/' + case['name']
            with self.subTest(suite_id=suite_id), self.assertRaises(ValueError):
                runner.validate(self.summary, tree)
        tree = copy.deepcopy(self.tree)
        tree['testNodes'][0]['name'] = 'GoodModule.ChannelPanelSearchUITests'
        tree['testNodes'][0]['children'][0]['nodeIdentifier'] = 'OtherModule.ChannelPanelSearchUITests/' + name
        with self.assertRaises(ValueError):
            runner.validate(self.summary, tree)

    def test_accept_consistent_optional_parent_identity(self):
        for prefix in ('', 'yuedu_appUITests/'):
            tree = copy.deepcopy(self.tree)
            parent = tree['testNodes'][0]
            parent['name'] = 'GoodModule.ChannelPanelSearchUITests'
            parent['nodeIdentifier'] = prefix + parent['name']
            for case in parent['children']:
                case['nodeIdentifier'] = prefix + parent['name'] + '/' + case['name']
            runner.validate(self.summary, tree)

    def test_reject_node_without_explicit_type(self):
        tree = copy.deepcopy(self.tree)
        tree['testNodes'][0]['children'].append(dict(name='Unidentified execution', result='Passed'))
        with self.assertRaises(ValueError):
            runner.validate(self.summary, tree)

    def test_export_preserves_raw_bytes_before_parsing(self):
        for raw in (b'{"result": "Passed"}\n', b'not JSON\n'):
            with tempfile.TemporaryDirectory() as tmp, patch.object(runner.sp, 'check_output', return_value=raw) as call:
                out = Path(tmp)
                if raw.startswith(b'{'):
                    self.assertEqual(runner.read_result(out, out/'app.xcresult', 'summary'), dict(result='Passed'))
                else:
                    with self.assertRaises(json.JSONDecodeError):
                        runner.read_result(out, out/'app.xcresult', 'summary')
                self.assertEqual((out/'summary.json').read_bytes(), raw)
                call.assert_called_once_with(['xcrun', 'xcresulttool', 'get', 'test-results',
                                              'summary', '--path', str(out/'app.xcresult')])
                with self.assertRaises(FileExistsError):
                    runner.read_result(out, out/'app.xcresult', 'summary')

    def test_export_rejects_unknown_kind_without_invoking_xcrun(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(runner.sp, 'check_output') as call:
            with self.assertRaises(ValueError):
                runner.read_result(Path(tmp), Path(tmp)/'app.xcresult', '../other')
            call.assert_not_called()

    def test_no_focus_assist_in_cold_loop(self):
        cold=UI.split('func testColdChannelSearch',1)[1].split('func testSingleScreenTap',1)[0]
        self.assertIn('for cycle in 0..<10',cold)
        self.assertEqual(cold.count('field.coordinate('),1)
        self.assertNotIn('field.typeText(',cold)
        self.assertNotIn('field.tap()',cold)
        self.assertLess(cold.index('assertKeyboardStaysVisible'),cold.index('app.typeText('))
        self.assertGreaterEqual(cold.count('app.typeText('),2)
        self.assertIn('clear.tap()',cold)
