#!/usr/bin/env python3
"""Portable negative tests of the 61 review seal; NOT Swift/native acceptance."""
import copy
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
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

    def test_original_base_music_and_node_guards_still_exist(self):
        self.assertEqual(gate.BASE, '28d590a6813d2df7f8cc78389ec9f5e710349381')
        text = (ROOT / 'scripts/verify_combined_manifest.py').read_text()
        for guard in ('node_transport(paths)', 'reviewed Music_CURRENT hash drift',
                      'preserved music/prerequisite baseline drift', 'exact BASE28 delta mismatch',
                      "m.get('distribution')=='UNSIGNED_NO_TEAM'", 'verify_review61(m,paths)'):
            self.assertIn(guard, text)

if __name__ == '__main__':
    unittest.main(verbosity=2)
