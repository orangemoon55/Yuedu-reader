#!/usr/bin/env python3
"""Portable parser regressions only. Synthetic logs never count as native tests."""
import copy,json,pathlib,subprocess,sys,tempfile,unittest
import native_test_evidence as subject

LOG='''Command line invocation:
    /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild test -scheme IDJShortDrama -destination "platform=iOS Simulator,id=SYNTHETIC" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
{diagnostic}
Test Case '-[IDJShortDramaTests.FixtureTests testSynthetic]' started.
Test Case '-[IDJShortDramaTests.FixtureTests testSynthetic]' passed (0.001 seconds).
{result}
Executed 24 tests, with 0 failures (0 unexpected) in 1.0 seconds
** TEST SUCCEEDED **
'''
SUMMARY={'totalTestCount':24,'passedTests':24,'failedTests':0,'skippedTests':0,'expectedFailures':0}
class NativeEvidenceParserTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup)
        self.out=pathlib.Path(self.tmp.name);self.log=self.out/'short-drama-native.log'
    def parse(self,diagnostic='',result='',text=None):
        self.log.write_text(text if text is not None else LOG.format(diagnostic=diagnostic,result=result))
        return subject.command(self.log)
    def reject(self,**values):
        with self.assertRaises(ValueError):self.parse(**values)
    def test_clean_synthetic_log(self):self.assertEqual(self.parse()[1],24)
    def test_exact_observed_appintents_warning_is_not_test_skip(self):
        cmd,total=self.parse(diagnostic='2026-12-08 07:37:41.703 appintentsmetadataprocessor[6407:21739] warning: Metadata extraction skipped, no AppIntents.framework dependency found')
        self.assertEqual(total,24);self.assertIn('xcodebuild test',cmd)
    def test_other_compiler_skip_diagnostics_are_not_test_results(self):
        self.assertEqual(self.parse(diagnostic='warning: incremental compilation skipped\nCompileSwift /tmp/skip/Fixture.swift\nnote: skipped rebuild for unchanged module')[1],24)
    def test_zero_skipped_xctest_count_is_accepted(self):
        self.assertEqual(self.parse(result='Executed 24 tests, with 0 failures, 0 tests skipped in 1.0 seconds')[1],24)
    def test_nonzero_skipped_xctest_count_is_rejected(self):
        self.reject(result='Executed 24 tests, with 0 failures, 1 test skipped in 1.0 seconds')
    def test_standalone_nonzero_skipped_count_is_rejected(self):self.reject(result='1 test skipped')
    def test_case_skip_is_rejected_even_with_success_marker(self):
        self.reject(result="Test Case '-[IDJShortDramaTests.FixtureTests testSynthetic]' skipped (0.001 seconds).")
    def test_suite_skip_is_rejected(self):self.reject(result="Test Suite 'FixtureTests' was skipped (0.001 seconds).")
    def test_xctskip_diagnostic_is_rejected(self):self.reject(result='/tmp/Fixture.swift:12: Test skipped - unavailable fixture')
    def test_nonzero_failures_in_any_suite_are_rejected(self):
        self.reject(result='Executed 1 test, with 1 failure (1 unexpected) in 1.0 seconds')
    def test_failed_marker_is_rejected(self):self.reject(result='** TEST FAILED **')
    def test_missing_success_marker_is_rejected(self):
        self.reject(text=LOG.format(diagnostic='',result='').replace('** TEST SUCCEEDED **',''))
    def test_no_executed_tests_is_rejected(self):
        self.reject(text=LOG.format(diagnostic='',result='').replace('Executed 24 tests','Executed 0 tests'))
    def test_missing_native_command_is_rejected(self):
        self.reject(text=LOG.format(diagnostic='',result='').replace('Command line invocation:','Not an invocation:'))
    def test_ambiguous_native_command_is_rejected(self):
        self.reject(text=LOG.format(diagnostic='',result='')*2)
    def test_valid_summary_requires_exact_integer_counters(self):
        self.assertEqual(subject.counts(copy.deepcopy(SUMMARY)),{'executed_tests':24,'passed':24,'failures':0,'skipped':0})
    def test_summary_empty_failed_skipped_expected_failure_rejected(self):
        for patch in ({'totalTestCount':0,'passedTests':0},{'passedTests':23},{'failedTests':1},{'skippedTests':1},{'expectedFailures':1}):
            with self.subTest(patch=patch),self.assertRaises(ValueError):subject.counts({**SUMMARY,**patch})
    def test_summary_missing_or_bool_counter_rejected(self):
        for key in ('totalTestCount','passedTests','failedTests','skippedTests'):
            for value in (None,False,'0',0.0):
                with self.subTest(key=key,value=value),self.assertRaises(ValueError):subject.counts({**SUMMARY,key:value})
    def test_log_and_xcresult_count_mismatch_is_rejected(self):
        self.parse();(self.out/'short-drama-summary.json').write_text(json.dumps({**SUMMARY,'totalTestCount':25,'passedTests':25}))
        with self.assertRaisesRegex(ValueError,'count mismatch'):
            subject.build_evidence(self.out,1,1,'a'*40,'b'*64)
    def test_cli_cannot_seal_synthetic_logs_off_actions(self):
        import os
        p=subprocess.run([sys.executable,'-B',str(pathlib.Path(subject.__file__)), 'seal','--root',str(self.out)],capture_output=True,env={**os.environ,'GITHUB_ACTIONS':'false'})
        self.assertEqual(p.returncode,1);self.assertIn(b'requires actual macOS Actions',p.stderr)
        self.assertFalse((self.out/'short-drama-evidence.json').exists())
if __name__=='__main__':unittest.main()
