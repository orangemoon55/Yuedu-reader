#!/usr/bin/env python3
"""70 source contracts + real Swift fixtures. Never App/UI/device acceptance.

CI/default requires executable swiftc, exactly the selected suites, required
production fixture IDs and zero skips. Local missing-Swift mode is not PASS.
Uses the established child-process/log-redaction engine; no network or builds.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import sys
import run_readcc61_validation as engine

SUITES = (
    ('import', 'scripts/test_book_source_file_import.py'),
    ('interface', 'scripts/test_readcc70_interface.py'),
    ('episodes', 'scripts/test_readcc70_episodes.py'),
    ('title', 'scripts/test_readcc70_title.py'),
    ('pop', 'scripts/test_readcc70_pop.py'),
    ('drama', 'scripts/test_readcc70_drama.py'),
    ('reading', 'scripts/test_readcc70_reading.py'),
    ('reading-gestures', 'scripts/test_reading_player_ui.py'),
    ('danmaku', 'scripts/test_reading_video_danmaku.py'),
    ('channel-receipt', 'scripts/test_channel_app_ui70.py'),
    ('channel-source', 'scripts/test_channel_panel_search.py'),
)
REQUIRED = {
    'import': ('test_book_source_file_import.ReadOnlySourceImportTests.test_native_production_reader',),
    'episodes': ('test_readcc70_episodes.Episodes70.test_native',),
    'title': ('test_readcc70_title.PlayerTitle70.test_production_title_on_channel_changes',),
    'reading': ('test_readcc70_reading.Reading70ProductionSwift.test_identity_hold_and_controller_rate_members',),
    'reading-gestures': ('test_reading_player_ui.ReadingPlayerUIRegression.test_swift_fixture',),
    'danmaku': ('test_reading_video_danmaku.RealSwiftRuntime.test_production_value_clock',),
}


def snapshot(root):
    manifest = root / 'COMBINED_SOURCE_MANIFEST.json'
    data = json.loads(manifest.read_text())
    paths = set(data['paths']) | {'COMBINED_SOURCE_MANIFEST.json'}
    # Also bind new scripts before the release seal is written locally.
    paths.update(path for _, path in SUITES)
    paths.update(('scripts/run_readcc70_validation.py', 'scripts/run_readcc61_validation.py'))
    h = hashlib.sha256()
    for name in sorted(paths):
        path = root / name
        if path.is_symlink() or not path.is_file():
            raise ValueError('Source is not a regular file: ' + name)
        h.update(name.encode()); h.update(b'\0')
        h.update(path.stat().st_mode.to_bytes(4, 'big'))
        h.update(bytes.fromhex(engine.digest(path)))
    return h.hexdigest()


def evaluate_suite(data, name, allow_missing):
    errors, skipped = engine.evaluate(data, REQUIRED.get(name, ()), allow_missing)
    cases = data.get('cases', [])
    ids = [case.get('id') for case in cases]
    if len(ids) != len(set(ids)) or any(not isinstance(value, str) or not value for value in ids):
        errors.append('duplicate or malformed test identity')
    if type(data.get('tests_run')) is not int or data['tests_run'] != len(cases):
        errors.append('test/case count mismatch')
    return errors, skipped


def run(root, out, allow_missing=False):
    root, out = Path(root).resolve(), Path(out).resolve()
    # A fresh directory prevents stale summaries from being mistaken for this run.
    out.mkdir(parents=True, exist_ok=False)
    report = dict(schema=1, kind='READCC70_PRODUCTION_SWIFT_FIXTURE_GATE',
                  acceptance='FAIL', native_fixture_pass=False, device_tested=False,
                  uikit_tested=False, full_app_ui_tested=False, tests_run=0,
                  suites=[], errors=[], skips=[],
                  started_at=datetime.now(timezone.utc).isoformat())
    try:
        if allow_missing and os.environ.get('GITHUB_ACTIONS') == 'true':
            raise ValueError('missing-Swift mode is forbidden in CI')
        report.update(engine.identity(root))
        report['source_snapshot_sha256'] = before = snapshot(root)
        available = engine.swift_available()
        report['swiftc_executable'] = available
        if not available and not allow_missing:
            raise ValueError('required executable swiftc unavailable; no suites executed')
        permit_skips = allow_missing and not available
        for name, target in SUITES:
            data = engine.run_suite(root, out, name, target)
            errors, skipped = evaluate_suite(data, name, permit_skips)
            report['tests_run'] += data.get('tests_run', 0)
            report['suites'].append(dict(suite=name, errors=errors,
                                         result=name + '.json', log=name + '.log'))
            report['skips'].extend(skipped)
            report['errors'].extend(name + ': ' + error for error in errors)
        if snapshot(root) != before:
            report['errors'].append('source inputs changed during validation')
        if engine.identity(root) != {k: report[k] for k in
                ('head_sha', 'manifest_sha256', 'run_id', 'run_attempt')}:
            report['errors'].append('run, commit or manifest identity changed')
        if not report['errors']:
            report['acceptance'] = 'LOCAL_ONLY' if permit_skips else 'PASS'
            report['native_fixture_pass'] = not permit_skips
    except Exception as exc:
        report['errors'].append(str(exc))
    report['finished_at'] = datetime.now(timezone.utc).isoformat()
    engine.save_json(out / 'summary.json', report)
    print(json.dumps(engine.clean_value(report), ensure_ascii=False, indent=2))
    return 0 if report['acceptance'] in ('PASS', 'LOCAL_ONLY') else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--output', type=Path, required=True)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument('--require-swift', action='store_true')
    modes.add_argument('--allow-missing-swift', action='store_true')
    args = parser.parse_args()
    return run(args.root, args.output, args.allow_missing_swift)


if __name__ == '__main__':
    sys.exit(main())
