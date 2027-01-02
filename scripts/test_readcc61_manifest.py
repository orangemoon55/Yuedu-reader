#!/usr/bin/env python3
"""Portable negative tests of the 61 review seal; NOT Swift/native acceptance."""
import copy
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
import os
import subprocess
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('combined_gate61', ROOT / 'scripts/verify_combined_manifest.py')
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)

class ReviewSealTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.evidence = Path(self.temp.name) / 'review.json'
        self.record = {'sha256': 'a' * 64, 'bytes': 123, 'mode': 420}
        self.build = {'build': '61', 'version': '1.0.3', 'branch': 'feat/readcc-media-fixes-20261219'}
        self.review = {'status': 'ACCEPTED_FOR_NATIVE_VALIDATION', 'reviewer': 'test reviewer',
                       'candidate_baseline': gate.REVIEW61_BASE, 'build_identity': self.build,
                       'native_validation': 'PENDING_REQUIRED_IN_WORKFLOW',
                       'inputs': {'product.swift': copy.deepcopy(self.record)}}
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW61: {}}
        self.delta = {'product.swift', gate.REVIEW61, 'COMBINED_SOURCE_MANIFEST.json'}
        self.actual = copy.deepcopy(self.record)
        self.manifest = {'acceptance': {}}

    def seal(self):
        digest = gate.sha(json.dumps(self.review['inputs'], sort_keys=True, separators=(',', ':')).encode())
        self.review['input_delta_sha256'] = digest
        self.evidence.write_text(json.dumps(self.review))
        self.manifest['acceptance'] = {
            'main_readiness_evidence_sha256': gate.sha(self.evidence.read_bytes()),
            'metadata_input_delta_sha256': digest}

    def check(self):
        with patch.object(gate, 'native', return_value=self.evidence), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual):
            gate.verify_review61(self.manifest, self.paths)

    def test_exact_source_seal_pass_is_not_a_native_pass(self):
        self.seal()
        self.check()
        self.assertEqual(self.review['native_validation'], 'PENDING_REQUIRED_IN_WORKFLOW')

    def test_source_edit_after_review_is_rejected(self):
        self.seal()
        self.actual['bytes'] += 1
        with self.assertRaisesRegex(ValueError, 'unreviewed input drift'):
            self.check()

    def test_extra_or_missing_path_is_rejected(self):
        self.seal()
        for delta in (self.delta | {'unowned.swift'}, self.delta - {'product.swift'}):
            with self.subTest(delta=delta), patch.object(gate, 'source_delta', return_value=delta):
                old, self.delta = self.delta, delta
                try:
                    with self.assertRaisesRegex(ValueError, 'input set mismatch'):
                        self.check()
                finally:
                    self.delta = old

    def test_wrong_baseline_cannot_replace_the_frozen_parent(self):
        self.review['candidate_baseline'] = '0' * 40
        self.seal()
        with self.assertRaisesRegex(ValueError, 'candidate baseline drift'):
            self.check()

    def test_build_identity_must_match(self):
        self.review['build_identity'] = dict(self.build, build='60')
        self.seal()
        with self.assertRaisesRegex(ValueError, 'review/build identity drift'):
            self.check()

    def test_old_evidence_and_delta_digest_are_rejected(self):
        self.seal()
        self.manifest['acceptance']['main_readiness_evidence_sha256'] = 'b' * 64
        with self.assertRaisesRegex(ValueError, 'evidence digest drift'):
            self.check()
        self.seal()
        self.manifest['acceptance']['metadata_input_delta_sha256'] = 'c' * 64
        with self.assertRaisesRegex(ValueError, 'input-delta seal drift'):
            self.check()

    def test_native_success_must_not_be_fabricated_in_source_review(self):
        self.review['native_validation'] = 'PASSED'
        self.seal()
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()

    def test_pending_source_review_or_missing_ownership_cannot_pass(self):
        self.review['status'] = 'PENDING'
        self.seal()
        with self.assertRaisesRegex(ValueError, 'not accepted'):
            self.check()
        self.review['status'] = 'ACCEPTED_FOR_NATIVE_VALIDATION'
        self.review['reviewer'] = ''
        self.seal()
        with self.assertRaisesRegex(ValueError, 'not accepted'):
            self.check()

    def test_restored_delta_requires_real_node_validation(self):
        self.seal()
        self.delta.add(gate.NODE24)
        with patch.object(gate, 'node_transport', side_effect=ValueError('invalid receipt')) as validate:
            with self.assertRaisesRegex(ValueError, 'invalid receipt'):
                self.check()
        validate.assert_called_once()

    def test_gzip_node_candidate_is_not_unconditionally_removed(self):
        self.seal()
        self.delta.add(gate.NODE24)
        with patch.object(gate, 'node_transport', return_value=(gate.NODE24, {}, 'gzip-transport')):
            with self.assertRaisesRegex(ValueError, 'input set mismatch extra='):
                self.check()

    def test_verified_raw_normalizes_only_the_node_representation(self):
        self.seal()
        self.delta.add(gate.NODE24)
        with patch.object(gate, 'node_transport', return_value=(gate.NODE24, {}, 'restored-device-Mach-O')), \
             patch.object(gate, 'verify_node_transport_source') as source:
            self.check()
            source.assert_called_once()

    def test_verified_raw_does_not_hide_extra_or_missing_source(self):
        self.seal()
        self.delta.add(gate.NODE24)
        with patch.object(gate, 'node_transport', return_value=(gate.NODE24, {}, 'restored-device-Mach-O')), \
             patch.object(gate, 'verify_node_transport_source'):
            self.delta.add('unowned.swift')
            with self.assertRaisesRegex(ValueError, 'extra=.*unowned.swift'):
                self.check()
            self.delta.remove('unowned.swift')
            self.delta.remove('product.swift')
            with self.assertRaisesRegex(ValueError, 'missing=.*product.swift'):
                self.check()

    def test_reviewed_node_candidate_cannot_use_restore_normalization(self):
        self.review['inputs'][gate.NODE24] = copy.deepcopy(self.record)
        self.paths[gate.NODE24] = copy.deepcopy(self.record)
        self.delta.add(gate.NODE24)
        self.seal()
        with patch.object(gate, 'node_transport', return_value=(gate.NODE24, {}, 'restored-device-Mach-O')):
            with self.assertRaisesRegex(ValueError, 'cannot mask a reviewed Node candidate change'):
                self.check()

    def test_restored_source_guard_failure_is_not_ignored(self):
        self.delta.add(gate.NODE24)
        self.seal()
        with patch.object(gate, 'node_transport', return_value=(gate.NODE24, {}, 'restored-device-Mach-O')), \
             patch.object(gate, 'verify_node_transport_source', side_effect=ValueError('source drift')):
            with self.assertRaisesRegex(ValueError, 'source drift'):
                self.check()

    def test_original_base_music_and_node_guards_still_exist(self):
        self.assertEqual(gate.BASE, '28d590a6813d2df7f8cc78389ec9f5e710349381')
        self.assertEqual(gate.REVIEW62_BASE, '90e236b3ced53dc8b084bc61137ff2b921aa7fcc')
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text()
        for guard in ('node_transport(paths)', 'reviewed Music_CURRENT hash drift',
                      'preserved music/prerequisite baseline drift', 'exact BASE28 delta mismatch',
                      "m.get('distribution')=='UNSIGNED_NO_TEAM'", 'verify_review61_historical(m,paths)',
                      'verify_review62_historical(m,paths)', 'verify_review63_historical(m,paths)', 'verify_review64_historical(m,paths)', 'verify_review65_historical(m,paths)', 'verify_review66_historical(m,paths)', 'verify_review67(m,paths)'):
            self.assertIn(guard, text)

class RestoredNodeGitDeltaTests(unittest.TestCase):
    """Actual temporary Git tree/index/worktree, with a mocked validation state.

    Small synthetic blobs test Git-delta handling, not real Node receipt/hash
    acceptance. Real pinned payload validation is a separate integration check.
    """
    def git(self, *args, content=None):
        return subprocess.check_output(['git', '-C', str(self.root), *args], input=content,
                                       env=dict(os.environ, GIT_CONFIG_NOSYSTEM='1',
                                                GIT_CONFIG_GLOBAL=os.devnull,
                                                GIT_TERMINAL_PROMPT='0'))

    def commit(self):
        self.git('-c', 'user.name=Local synthetic test', '-c', 'user.email=test@example.invalid',
                 '-c', 'commit.gpgsign=false', 'commit', '-qm', 'Synthetic fixture only')

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.git('init', '-q')
        self.git('config', 'core.filemode', 'true')
        self.node = self.root / gate.NODE24
        self.node.parent.mkdir(parents=True)
        self.node.write_bytes(b'fixture-gzip-representation')
        self.node.chmod(0o755)
        self.product = self.root / 'product.swift'
        self.product.write_text('baseline')
        self.git('add', '--', gate.NODE24, 'product.swift')
        self.commit()
        baseline = self.git('rev-parse', 'HEAD').decode().strip()
        blob = self.git('rev-parse', 'HEAD:' + gate.NODE24).decode().strip()
        for name, value in (('ROOT', self.root), ('REVIEW61_BASE', baseline), ('NODE24_GIT_BLOB', blob)):
            self.enterContext(patch.object(gate, name, value))
        self.product.write_text('reviewed candidate source')
        self.inputs = {'product.swift': {}}
        self.validate = self.enterContext(patch.object(gate, 'node_transport',
            return_value=(gate.NODE24, {}, 'restored-device-Mach-O')))

    def reviewed_delta(self):
        return gate.reviewed_delta61(self.inputs, {})

    def restore_representation(self):
        self.node.write_bytes(b'fixture-raw-representation')
        self.node.chmod(0o755)

    def test_real_gzip_checkout_has_no_extra_node_delta(self):
        self.assertEqual(self.reviewed_delta(), {'product.swift'})
        self.validate.assert_not_called()

    def test_real_restored_delta_normalizes_only_validated_node(self):
        self.restore_representation()
        self.assertIn(gate.NODE24, gate.source_delta(gate.REVIEW61_BASE))
        self.assertEqual(self.reviewed_delta(), {'product.swift'})
        self.validate.assert_called_once()

    def test_real_untracked_source_remains_visible(self):
        self.restore_representation()
        (self.root / 'unowned.swift').write_text('not reviewed')
        self.assertEqual(self.reviewed_delta(), {'product.swift', 'unowned.swift'})

    def test_real_missing_source_delta_is_not_invented(self):
        self.restore_representation()
        self.product.write_text('baseline')
        self.assertEqual(self.reviewed_delta(), set())

    def test_real_index_blob_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        with self.assertRaisesRegex(ValueError, 'index drift'):
            self.reviewed_delta()

    def test_real_head_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        self.node.write_bytes(b'fixture-another-raw-representation')
        with self.assertRaisesRegex(ValueError, 'source drift: HEAD'):
            self.reviewed_delta()

    def test_real_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        self.node.write_bytes(b'fixture-another-raw-representation')
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        with patch.object(gate, 'REVIEW61_BASE', changed):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()

    def test_real_nonexecutable_index_is_rejected(self):
        self.restore_representation()
        self.git('update-index', '--chmod=-x', '--', gate.NODE24)
        with self.assertRaisesRegex(ValueError, 'index drift'):
            self.reviewed_delta()


class Review62SealTests(ReviewSealTests):
    """Run all original seal negatives against the original 62 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '62', 'version': '1.0.3', 'branch': 'fixes/readcc-62-pip-render'}
        self.review.update(candidate_baseline=gate.REVIEW62_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW62: {}}
        self.delta = {'product.swift', gate.REVIEW62, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW62 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review62(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC61 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        self.assertIn('verify_review61_historical(m,paths)', text)
        self.assertIn('verify_review62_historical(m,paths)', text)
        self.assertIn('verify_review63_historical(m,paths)', text)
        self.assertIn('verify_review64_historical(m,paths)', text)
        self.assertIn('verify_review65_historical(m,paths)', text)
        self.assertIn('verify_review66_historical(m,paths)', text)
        self.assertIn('verify_review67_historical(m,paths)', text)
        self.assertIn('verify_review68_historical(m,paths)', text)
        self.assertIn('verify_review69_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)


class RestoredNode62GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 62 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW62_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta62(self.inputs, {})

    def test_specific_62_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 62-parent check.
        with patch.object(gate, 'REVIEW62_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical61SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '61'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW61_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW61, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc61_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review61_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review63SealTests(ReviewSealTests):
    """Run all original seal negatives against the original 63 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '63', 'version': '1.0.3', 'branch': 'minis/readcc63-rex-20261224'}
        self.review.update(candidate_baseline=gate.REVIEW63_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW63: {}}
        self.delta = {'product.swift', gate.REVIEW63, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW63 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review63(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC62 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        self.assertIn('verify_review61_historical(m,paths)', text)
        self.assertIn('verify_review62_historical(m,paths)', text)
        self.assertIn('verify_review63_historical(m,paths)', text)
        self.assertIn('verify_review64_historical(m,paths)', text)
        self.assertIn('verify_review65_historical(m,paths)', text)
        self.assertIn('verify_review66_historical(m,paths)', text)
        self.assertIn('verify_review67_historical(m,paths)', text)
        self.assertIn('verify_review68_historical(m,paths)', text)
        self.assertIn('verify_review69_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)


class RestoredNode63GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 63 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW63_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta63(self.inputs, {})

    def test_specific_63_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 63-parent check.
        with patch.object(gate, 'REVIEW63_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical62SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '62'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW62_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW62, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc62_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review62_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review64SealTests(ReviewSealTests):
    """Run all original seal negatives against the original 64 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '64', 'version': '1.0.3', 'branch': 'minis/readcc64-device-20261225'}
        self.review.update(candidate_baseline=gate.REVIEW64_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW64: {}}
        self.delta = {'product.swift', gate.REVIEW64, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW64 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review64(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC63 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        self.assertIn('verify_review61_historical(m,paths)', text)
        self.assertIn('verify_review62_historical(m,paths)', text)
        self.assertIn('verify_review63_historical(m,paths)', text)
        self.assertIn('verify_review64_historical(m,paths)', text)
        self.assertIn('verify_review65_historical(m,paths)', text)
        self.assertIn('verify_review66_historical(m,paths)', text)
        self.assertIn('verify_review67_historical(m,paths)', text)
        self.assertIn('verify_review68_historical(m,paths)', text)
        self.assertIn('verify_review69_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)
        self.assertEqual(gate.REVIEW64_BASE, '4673c149c6c22eda0e4a08c06f603611a516e00e')


class RestoredNode64GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 64 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW64_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta64(self.inputs, {})

    def test_specific_64_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 64-parent check.
        with patch.object(gate, 'REVIEW64_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical63SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '63'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW63_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW63, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc63_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review63_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review65SealTests(ReviewSealTests):
    """Run all original seal negatives against the original 65 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '65', 'version': '1.0.3', 'branch': 'minis/readcc65-library-20261225'}
        self.review.update(candidate_baseline=gate.REVIEW65_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW65: {}}
        self.delta = {'product.swift', gate.REVIEW65, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW65 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review65(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC64 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        self.assertIn('verify_review61_historical(m,paths)', text)
        self.assertIn('verify_review62_historical(m,paths)', text)
        self.assertIn('verify_review63_historical(m,paths)', text)
        self.assertIn('verify_review64_historical(m,paths)', text)
        self.assertIn('verify_review65_historical(m,paths)', text)
        self.assertIn('verify_review66_historical(m,paths)', text)
        self.assertIn('verify_review67_historical(m,paths)', text)
        self.assertIn('verify_review68_historical(m,paths)', text)
        self.assertIn('verify_review69_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)
        self.assertEqual(gate.REVIEW65_BASE, '90da1956ccaee6d7fdf11924fcb5fc9767fa182e')


class RestoredNode65GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 65 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW65_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta65(self.inputs, {})

    def test_specific_65_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 65-parent check.
        with patch.object(gate, 'REVIEW65_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical64SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '64'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW64_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW64, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc64_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review64_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review66SealTests(ReviewSealTests):
    """Run all original seal negatives against the original 66 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '66', 'version': '1.0.3', 'branch': 'minis/readcc66-tmdb-20261225'}
        self.review.update(candidate_baseline=gate.REVIEW66_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW66: {}}
        self.delta = {'product.swift', gate.REVIEW66, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW66 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review66(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC65 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        self.assertIn('verify_review61_historical(m,paths)', text)
        self.assertIn('verify_review62_historical(m,paths)', text)
        self.assertIn('verify_review63_historical(m,paths)', text)
        self.assertIn('verify_review64_historical(m,paths)', text)
        self.assertIn('verify_review65_historical(m,paths)', text)
        self.assertIn('verify_review66_historical(m,paths)', text)
        self.assertIn('verify_review67_historical(m,paths)', text)
        self.assertIn('verify_review68_historical(m,paths)', text)
        self.assertIn('verify_review69_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)
        self.assertEqual(gate.REVIEW66_BASE, '52450734ae30537c1a72eb37eacf6ce87da7d24d')


class RestoredNode66GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 66 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW66_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta66(self.inputs, {})

    def test_specific_66_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 66-parent check.
        with patch.object(gate, 'REVIEW66_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical65SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '65'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW65_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW65, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc65_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review65_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review67SealTests(ReviewSealTests):
    """Run all original seal negatives against the current 67 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '67', 'version': '1.0.3', 'branch': 'minis/readcc67-feedback-20261226'}
        self.review.update(candidate_baseline=gate.REVIEW67_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW67: {}}
        self.delta = {'product.swift', gate.REVIEW67, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW67 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review67(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC66 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        self.assertIn('verify_review61_historical(m,paths)', text)
        self.assertIn('verify_review62_historical(m,paths)', text)
        self.assertIn('verify_review63_historical(m,paths)', text)
        self.assertIn('verify_review64_historical(m,paths)', text)
        self.assertIn('verify_review65_historical(m,paths)', text)
        self.assertIn('verify_review66_historical(m,paths)', text)
        self.assertIn('verify_review67_historical(m,paths)', text)
        self.assertIn('verify_review68_historical(m,paths)', text)
        self.assertIn('verify_review69_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)
        self.assertEqual(gate.REVIEW67_BASE, 'c870d5666353056c0b197d0ab1d5f5876aa2f04e')


class RestoredNode67GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 67 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW67_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta67(self.inputs, {})

    def test_specific_67_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 67-parent check.
        with patch.object(gate, 'REVIEW67_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical66SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '66'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW66_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW66, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc66_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review66_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review68SealTests(ReviewSealTests):
    """Run all original seal negatives against the current 68 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '68', 'version': '1.0.3', 'branch': 'minis/readcc68-feedback-20261229'}
        self.review.update(candidate_baseline=gate.REVIEW68_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW68: {}}
        self.delta = {'product.swift', gate.REVIEW68, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW68 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review68(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC67 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        self.assertIn('verify_review61_historical(m,paths)', text)
        self.assertIn('verify_review62_historical(m,paths)', text)
        self.assertIn('verify_review63_historical(m,paths)', text)
        self.assertIn('verify_review64_historical(m,paths)', text)
        self.assertIn('verify_review65_historical(m,paths)', text)
        self.assertIn('verify_review67_historical(m,paths)', text)
        self.assertIn('verify_review68_historical(m,paths)', text)
        self.assertIn('verify_review69_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)
        self.assertEqual(gate.REVIEW68_BASE, 'f8fecc353f97f46563a0e5801269cca47b7f3d11')


class RestoredNode68GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 68 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW68_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta68(self.inputs, {})

    def test_specific_68_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 68-parent check.
        with patch.object(gate, 'REVIEW68_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical67SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '67'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW67_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW67, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc67_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review67_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review69SealTests(ReviewSealTests):
    """Run all original seal negatives against the current 69 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '69', 'version': '1.0.3', 'branch': 'minis/readcc69-feedback-20261230'}
        self.review.update(candidate_baseline=gate.REVIEW69_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW69: {}}
        self.delta = {'product.swift', gate.REVIEW69, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW69 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review69(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC68 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        self.assertIn('verify_review61_historical(m,paths)', text)
        self.assertIn('verify_review62_historical(m,paths)', text)
        self.assertIn('verify_review63_historical(m,paths)', text)
        self.assertIn('verify_review64_historical(m,paths)', text)
        self.assertIn('verify_review65_historical(m,paths)', text)
        self.assertIn('verify_review66_historical(m,paths)', text)
        self.assertIn('verify_review67_historical(m,paths)', text)
        self.assertIn('verify_review68_historical(m,paths)', text)
        self.assertIn('verify_review69_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)
        self.assertEqual(gate.REVIEW69_BASE, 'cbae154d51888eaa11f0cc0ae0f1a68d80809413')


class RestoredNode69GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 69 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW69_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta69(self.inputs, {})

    def test_specific_69_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 69-parent check.
        with patch.object(gate, 'REVIEW69_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical68SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '68'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW68_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW68, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc68_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review68_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review70SealTests(ReviewSealTests):
    """Run all original seal negatives against the current 70 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '70', 'version': '1.0.3', 'branch': 'minis/readcc70-feedback-20270101'}
        self.review.update(candidate_baseline=gate.REVIEW70_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW70: {}}
        self.delta = {'product.swift', gate.REVIEW70, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW70 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review70(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC69 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        for number in range(61, 70):
            self.assertIn(f'verify_review{number}_historical(m,paths)', text)
        self.assertIn('verify_review70_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)
        self.assertEqual(gate.REVIEW70_BASE, '842161eb0afa57c6e95117958cb1fb848a3fc2e7')
        self.assertNotEqual(gate.REVIEW70_BASE, 'a48842a3e4284abe28fe3ec1afb94da9e790f5ca')


class RestoredNode70GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 70 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW70_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta70(self.inputs, {})

    def test_specific_70_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 70-parent check.
        with patch.object(gate, 'REVIEW70_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()


class Historical69SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '69'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW69_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW69, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc69_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review69_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


class Review71SealTests(ReviewSealTests):
    """Run all original seal negatives against the current 71 verifier."""
    def setUp(self):
        super().setUp()
        self.build = {'build': '71', 'version': '1.0.3', 'branch': 'minis/readcc71-feedback-20271101'}
        self.review.update(candidate_baseline=gate.REVIEW71_BASE, build_identity=self.build)
        self.paths = {'product.swift': copy.deepcopy(self.record), gate.REVIEW71: {}}
        self.delta = {'product.swift', gate.REVIEW71, 'COMBINED_SOURCE_MANIFEST.json'}
        self.historical = Path(self.temp.name) / 'historical.json'
        self.historical.write_bytes(b'frozen historical review')

    def check(self):
        historical = b'frozen historical review'
        def git_output(args, **kwargs):
            if 'ls-tree' in args:
                return ('100755 blob ' + gate.NODE24_GIT_BLOB + '\t' + gate.NODE24 + '\0').encode()
            return historical
        with patch.object(gate, 'native', side_effect=lambda n: self.evidence if n == gate.REVIEW71 else self.historical), \
             patch.object(gate, 'read', return_value=self.build), \
             patch.object(gate, 'source_delta', return_value=self.delta), \
             patch.object(gate, 'record', return_value=self.actual), \
             patch.object(gate.subprocess, 'check_output', side_effect=git_output):
            gate.verify_review71(self.manifest, self.paths)

    def test_edited_historical_review_is_rejected(self):
        self.seal()
        self.historical.write_bytes(b'changed historical review')
        with self.assertRaisesRegex(ValueError, 'historical ReadCC70 source review changed'):
            self.check()

    def test_main_requires_both_historical_and_current_seals(self):
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text().split('def main():', 1)[1]
        for number in range(61, 71):
            self.assertIn(f'verify_review{number}_historical(m,paths)', text)
        self.assertIn('verify_review71(m,paths)', text)
        self.assertEqual(gate.REVIEW71_BASE, '7240cf0de4ed5e36a50757434c947015fdd6dd1c')
        self.assertNotEqual(gate.REVIEW71_BASE, 'a48842a3e4284abe28fe3ec1afb94da9e790f5ca')


class RestoredNode71GitDeltaTests(RestoredNodeGitDeltaTests):
    """Same real Git negative cases, using the new 71 normalization path."""
    def setUp(self):
        super().setUp()
        self.enterContext(patch.object(gate, 'REVIEW71_BASE', gate.REVIEW61_BASE))

    def reviewed_delta(self):
        return gate.reviewed_delta71(self.inputs, {})

    def test_specific_71_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        self.node.write_bytes(b'another raw representation')
        # Keep HEAD/source guard valid and isolate the extra 71-parent check.
        with patch.object(gate, 'REVIEW71_BASE', changed), \
             patch.object(gate, 'verify_node_transport_source'):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                self.reviewed_delta()




class Historical70SealTests(unittest.TestCase):
    """Synthetic historical records; real frozen Git verification runs in the full gate."""
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.json'
        self.entry = {'sha256': 'a' * 64, 'bytes': 3, 'mode': 420}
        self.inputs = {'old.swift': copy.deepcopy(self.entry)}
        self.build = {'build': '70'}
        self.review = dict(status='ACCEPTED_FOR_NATIVE_VALIDATION', reviewer='test',
                           candidate_baseline=gate.REVIEW70_BASE,
                           native_validation='PENDING_REQUIRED_IN_WORKFLOW',
                           build_identity=self.build, inputs=self.inputs)
        self.delta = {'old.swift', gate.REVIEW70, 'COMBINED_SOURCE_MANIFEST.json'}

    def check(self, mutate_current=False, actual=None, evidence=None):
        self.review['input_delta_sha256'] = gate.sha(json.dumps(self.inputs, sort_keys=True, separators=(',', ':')).encode())
        raw = json.dumps(self.review).encode()
        self.path.write_bytes(raw + (b' ' if mutate_current else b''))
        def output(args, **kwargs):
            if 'diff' in args:
                return ('\0'.join(sorted(self.delta)) + '\0').encode()
            if args[-1].endswith('BUILD_METADATA.json'):
                return json.dumps(self.build).encode()
            return raw
        manifest = {'acceptance': {'historical_readcc70_review_sha256': evidence or gate.sha(raw)}}
        with patch.object(gate, 'native', return_value=self.path), \
             patch.object(gate.subprocess, 'check_output', side_effect=output), \
             patch.object(gate, 'historical_record', return_value=actual or self.entry):
            gate.verify_review70_historical(manifest, self.inputs)

    def test_exact_history_passes(self):
        self.check()

    def test_current_history_edit_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'source review changed'):
            self.check(mutate_current=True)

    def test_unreviewed_historical_input_is_rejected(self):
        self.delta.add('extra.swift')
        with self.assertRaisesRegex(ValueError, 'historical input set mismatch'):
            self.check()

    def test_wrong_historical_record_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'historical input drift'):
            self.check(actual=dict(self.entry, mode=493))

    def test_historical_evidence_digest_is_checked(self):
        with self.assertRaisesRegex(ValueError, 'historical evidence digest drift'):
            self.check(evidence='b' * 64)

    def test_historical_native_pass_cannot_be_invented(self):
        self.review['native_validation'] = 'PASSED'
        with self.assertRaisesRegex(ValueError, 'native validation must remain pending'):
            self.check()


if __name__ == '__main__':
    unittest.main(verbosity=2)
