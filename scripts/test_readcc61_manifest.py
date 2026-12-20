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
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text()
        for guard in ('node_transport(paths)', 'reviewed Music_CURRENT hash drift',
                      'preserved music/prerequisite baseline drift', 'exact BASE28 delta mismatch',
                      "m.get('distribution')=='UNSIGNED_NO_TEAM'", 'verify_review61(m,paths)'):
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

    def restore_representation(self):
        self.node.write_bytes(b'fixture-raw-representation')
        self.node.chmod(0o755)

    def test_real_gzip_checkout_has_no_extra_node_delta(self):
        self.assertEqual(gate.reviewed_delta61(self.inputs, {}), {'product.swift'})
        self.validate.assert_not_called()

    def test_real_restored_delta_normalizes_only_validated_node(self):
        self.restore_representation()
        self.assertIn(gate.NODE24, gate.source_delta(gate.REVIEW61_BASE))
        self.assertEqual(gate.reviewed_delta61(self.inputs, {}), {'product.swift'})
        self.validate.assert_called_once()

    def test_real_untracked_source_remains_visible(self):
        self.restore_representation()
        (self.root / 'unowned.swift').write_text('not reviewed')
        self.assertEqual(gate.reviewed_delta61(self.inputs, {}), {'product.swift', 'unowned.swift'})

    def test_real_missing_source_delta_is_not_invented(self):
        self.restore_representation()
        self.product.write_text('baseline')
        self.assertEqual(gate.reviewed_delta61(self.inputs, {}), set())

    def test_real_index_blob_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        with self.assertRaisesRegex(ValueError, 'index drift'):
            gate.reviewed_delta61(self.inputs, {})

    def test_real_head_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        self.node.write_bytes(b'fixture-another-raw-representation')
        with self.assertRaisesRegex(ValueError, 'source drift: HEAD'):
            gate.reviewed_delta61(self.inputs, {})

    def test_real_baseline_node_drift_is_rejected(self):
        self.restore_representation()
        self.git('add', '--', gate.NODE24)
        self.commit()
        self.node.write_bytes(b'fixture-another-raw-representation')
        changed = self.git('rev-parse', 'HEAD').decode().strip()
        with patch.object(gate, 'REVIEW61_BASE', changed):
            with self.assertRaisesRegex(ValueError, 'source drift: ' + changed):
                gate.reviewed_delta61(self.inputs, {})

    def test_real_nonexecutable_index_is_rejected(self):
        self.restore_representation()
        self.git('update-index', '--chmod=-x', '--', gate.NODE24)
        with self.assertRaisesRegex(ValueError, 'index drift'):
            gate.reviewed_delta61(self.inputs, {})


if __name__ == '__main__':
    unittest.main(verbosity=2)
