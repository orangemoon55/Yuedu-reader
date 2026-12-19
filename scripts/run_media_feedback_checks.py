#!/usr/bin/env python3
"""Run bounded offline regressions; does NOT build the app, change manifests or use CI."""
from pathlib import Path
from datetime import datetime, timezone
import hashlib
import json
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'reports/media-feedback-validation'
SUITES = [
    'scripts/test_media_feedback_fixes.py',
    'scripts/test_reading_player_ui.py',
    'scripts/test_reading_video_danmaku.py',
    'scripts/test_shortdrama_player_ui.py',
    'scripts/test_film_search_ui.py',
    'scripts/test_player_ui59.py',
    'scripts/test_film_source_navigation.py',
    'scripts/test_local_catalog_presentation.py',
    'scripts/test_idj_source_search.py',
    'scripts/test_coda_daily_recommendation.py',
    'scripts/test_coda_pending_resolution.py',
    'scripts/test_coda_device_media_offline.py',
    'scripts/test_book_source_file_import.py',
    'scripts/verify_coda_integration.py',
    'Packages/YingxiaFilmUI/Tests/PlaybackRegression/test_ffmpeg_packet_submission.py',
]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    report = {'at_utc': datetime.now(timezone.utc).isoformat(),
              'base': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
              'native_compilation': False, 'device_or_simulator': False, 'network_requests': False,
              'note': 'Source contracts / explicit mocks only; native fixtures may SKIP. No release gate claim.',
              'suites': []}
    for script in SUITES + ['scripts/check_media_fixes_syntax.py']:
        log = OUT / (Path(script).stem + '.log')
        try:
            args = [sys.executable, str(ROOT / script)]
            if script == 'scripts/test_coda_pending_resolution.py':
                args.extend([str(ROOT), '--mutations'])
            run = subprocess.run(args, cwd=ROOT,
                                 capture_output=True, text=True, timeout=180)
            output = run.stdout + '\n' + run.stderr
            code = run.returncode
        except subprocess.TimeoutExpired as error:
            output = 'TIMEOUT: no passing result claimed\n' + str(error)
            code = 124
        log.write_text(output)
        item = {'path': script, 'exit_code': code, 'log': str(log.relative_to(ROOT)),
                'log_sha256': hashlib.sha256(log.read_bytes()).hexdigest()}
        count = re.search(r'Ran (\d+) tests?', output)
        skips = re.search(r'OK \(skipped=(\d+)\)', output)
        if count:
            item['unittest_count'] = int(count[1])
            item['unittest_skipped'] = int(skips[1]) if skips else 0
        report['suites'].append(item)
        print(f'{"PASS" if code == 0 else "FAIL"}: {script}', flush=True)
    report['all_offline_suites_exit_zero'] = all(x['exit_code'] == 0 for x in report['suites'])
    # The old build-60 exact manifest is intentionally not rewritten/loosened for WIP.
    gate = subprocess.run([sys.executable, 'scripts/verify_combined_manifest.py'], cwd=ROOT,
                          capture_output=True, text=True, timeout=120)
    (OUT / 'release-source-gate.log').write_text(gate.stdout + gate.stderr)
    report['release_source_gate_exit'] = gate.returncode
    report['release_source_gate_note'] = 'Separate release blocker, not counted as a passing offline suite. The build-60 pinned source manifest remains unchanged.'
    (OUT / 'results.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({'offline_suites': len(report['suites']),
                      'all_exit_zero': report['all_offline_suites_exit_zero'],
                      'release_source_gate_exit': gate.returncode,
                      'native_compilation': False}, indent=2))
    return 0 if report['all_offline_suites_exit_zero'] else 1


if __name__ == '__main__':
    sys.exit(main())
