#!/usr/bin/env python3
"""ReadCC61 offline regression gate. No network, package resolution or UI claims.

Default/--require-swift: executable swiftc, all 14 suites, zero skips and all
required production Swift fixture IDs must pass. --allow-missing-swift is LOCAL
ONLY, permits only the known Swift skips when swiftc is missing, never native PASS.
Suite logs preserve child stdout/stderr except mandatory URL/secret redaction.
"""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timezone

SUITES = (
    ('rex-search', 'scripts/test_rex_search_ui.py'),
    ('channel-search', 'scripts/test_channel_panel_search.py'),
    ('book-search', 'scripts/tests/book_search_layout_contract_test.py'),
    ('discover-page', 'scripts/test_discover_page_ui.py'),
    ('source-navigation', 'scripts/test_film_source_navigation.py'),
    ('html-settings-removal', 'scripts/test_html_settings_removal.py'),
    ('html-history-removal', 'scripts/test_html_history_removal.py'),
    ('film-search', 'scripts/test_film_search_ui.py'),
    ('film-resolution', 'scripts/test_film_resource_resolution.py'),
    ('metadata-safety', 'scripts/test_film_metadata_safety.py'),
    ('media-feedback', 'scripts/test_media_feedback_fixes.py'),
    ('player-all', 'discover:test_player*.py'),
    ('reading-player', 'scripts/test_reading_player_ui.py'),
    ('drama-player', 'scripts/test_shortdrama_player_ui.py'),
)
REQUIRED_SWIFT = {
    'rex-search': ('test_rex_search_ui.RexSearchContracts.test_production_swift_policy_fixture',),
    'discover-page': ('test_discover_page_ui.DiscoverPageUITests.test_production_policy_executable',),
    'source-navigation': ('test_film_source_navigation.FilmSourceNavigationTests.test_real_owner_lifecycle_fixture',),
    'html-settings-removal': ('test_html_settings_removal.HTMLSettingsRemovalTests.test_real_startup_enum_and_legacy_dto_fixture',),
    'film-search': ('test_film_search_ui.FilmSearchUISourceTests.test_cloud_drive_route_policy_executable',),
    'film-resolution': ('test_film_resource_resolution.ResolutionPolicyTests.test_production_swift_resolution_index_fixture',),
    'metadata-safety': ('test_film_metadata_safety.MetadataSafetyContracts.test_real_swift_numeric_and_identity_fixtures',),
    'media-feedback': ('test_media_feedback_fixes.FeedbackContracts.test_actual_aggregation_declaration_with_identity_fixtures',),
    'player-all': (
        'test_player_decoder_policy.PlayerDecoderContracts.test_production_swift_fixture',
        'test_player_decoder_policy.PlayerDecoderContracts.test_real_native_wrapper_swift_fixture',
    ),
    'reading-player': ('test_reading_player_ui.ReadingPlayerUIRegression.test_swift_fixture',),
}
SECRET_NAME = re.compile(r'(TOKEN|SECRET|PASSWORD|PASSWD|API_KEY|PRIVATE_KEY|CREDENTIAL|AUTHORIZATION|GOOGLE_SERVICE_INFO)', re.I)


def scrub(text):
    for key, value in os.environ.items():
        if SECRET_NAME.search(key) and len(value) >= 4:
            text = text.replace(value, '[SECRET REDACTED]')
    text = re.sub(r'[A-Za-z][A-Za-z0-9+.-]*://[^\s\"\'<>]+', '[URL REDACTED]', text)
    return re.sub(r'(?i)((?:api[_-]?key|password|secret|authorization|access[_-]?token)\s*[=:]\s*)[^\s,;]+', r'\1[SECRET REDACTED]', text)


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def clean_value(value):
    if isinstance(value, str):
        return scrub(value)
    if isinstance(value, list):
        return [clean_value(item) for item in value]
    if isinstance(value, dict):
        return {scrub(key): clean_value(item) for key, item in value.items()}
    return value


def save_json(path, data):
    # Sanitize values BEFORE JSON encoding so quoted URLs cannot corrupt JSON.
    Path(path).write_text(json.dumps(clean_value(data), indent=2, ensure_ascii=False) + '\n', encoding='utf-8')


def identity(root):
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    manifest = root / 'COMBINED_SOURCE_MANIFEST.json'
    if not re.fullmatch(r'[0-9a-f]{40}', head):
        raise ValueError('invalid HEAD')
    result = {'head_sha': head, 'manifest_sha256': digest(manifest),
              'run_id': os.environ.get('GITHUB_RUN_ID'),
              'run_attempt': os.environ.get('GITHUB_RUN_ATTEMPT')}
    if os.environ.get('GITHUB_ACTIONS') == 'true':
        if (os.environ.get('GITHUB_SHA') != head or
                not re.fullmatch(r'[1-9][0-9]*', result['run_id'] or '') or
                not re.fullmatch(r'[1-9][0-9]*', result['run_attempt'] or '')):
            raise ValueError('CI run/head identity missing or mismatched')
    return result


def swift_available():
    compiler = shutil.which('swiftc')
    if not compiler or not os.access(compiler, os.X_OK):
        return False
    try:
        return subprocess.run([compiler, '--version'], stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, timeout=20).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


class RecordingResult(unittest.TextTestResult):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.cases = {}

    def record(self, test, status, reason=None):
        case = self.cases.setdefault(test.id(), {'id': test.id()})
        case['status'] = status
        if reason is not None:
            case['reason'] = str(reason)

    def startTest(self, test):
        super().startTest(test)
        self.record(test, 'started')

    def addSuccess(self, test):
        super().addSuccess(test)
        if self.cases[test.id()]['status'] == 'started':
            self.record(test, 'passed')

    def addFailure(self, test, err):
        super().addFailure(test, err)
        self.record(test, 'failed')

    def addError(self, test, err):
        super().addError(test, err)
        self.record(test, 'error')

    def addSkip(self, test, reason):
        super().addSkip(test, reason)
        self.record(test, 'skipped', reason)

    def addExpectedFailure(self, test, err):
        super().addExpectedFailure(test, err)
        self.record(test, 'expected_failure')

    def addUnexpectedSuccess(self, test):
        super().addUnexpectedSuccess(test)
        self.record(test, 'unexpected_success')

    def addSubTest(self, test, subtest, err):
        super().addSubTest(test, subtest, err)
        if err:
            self.record(test, 'failed')
            self.record(subtest, 'failed')


def child_suite(root, target, result_path):
    # Import exactly the existing tests, with no assertion rewriting or skip patching.
    sys.argv = [target]
    sys.path[:0] = [str(root / 'scripts'), str(root / 'scripts/tests')]
    loader = unittest.TestLoader()
    if target.startswith('discover:'):
        suite = loader.discover(str(root / 'scripts'), pattern=target.split(':', 1)[1])
    else:
        path = root / target
        spec = importlib.util.spec_from_file_location(path.stem, path)
        module = importlib.util.module_from_spec(spec)
        sys.modules[path.stem] = module
        spec.loader.exec_module(module)
        suite = loader.loadTestsFromModule(module)
    result = unittest.TextTestRunner(verbosity=2, resultclass=RecordingResult).run(suite)
    save_json(result_path, {'tests_run': result.testsRun, 'cases': list(result.cases.values()),
                            'unittest_success': result.wasSuccessful()})
    return 0 if result.wasSuccessful() else 1


def run_suite(root, out, name, target, timeout=600):
    # Unsanitized diagnostics/results remain outside the uploaded artifact tree.
    with tempfile.TemporaryDirectory(prefix='readcc61-private-') as private:
        private = Path(private)
        result_path = private / 'cases.json'
        command = [sys.executable, '-B', str(Path(__file__).resolve()), '--root', str(root),
                   '--_child-target', target, '--_child-result', str(result_path)]
        env = {k: v for k, v in os.environ.items() if not SECRET_NAME.search(k)}
        env['PYTHONDONTWRITEBYTECODE'] = '1'
        timed_out = False
        with (private / 'suite.log').open('wb') as stream:
            try:
                proc = subprocess.run(command, cwd=root, env=env, stdout=stream,
                                      stderr=subprocess.STDOUT, timeout=timeout)
                code = proc.returncode
            except subprocess.TimeoutExpired:
                timed_out, code = True, 124
        log = out / (name + '.log')
        log.write_text(scrub((private / 'suite.log').read_text(errors='replace')), encoding='utf-8')
        try:
            data = json.loads(result_path.read_text())
        except (OSError, ValueError):
            data = {'tests_run': 0, 'cases': [], 'unittest_success': False}
        data.update({'suite': name, 'target': target, 'exit_code': code, 'timed_out': timed_out,
                     'log': log.name, 'log_sha256': digest(log)})
        save_json(out / (name + '.json'), data)
        return data


def evaluate(data, required, allow_missing):
    cases = data.get('cases', [])
    statuses = {c['id']: c['status'] for c in cases}
    skipped = [c for c in cases if c['status'] == 'skipped']
    errors = []
    if data.get('exit_code') != 0 or not data.get('unittest_success'):
        errors.append('child suite failed, timed out or produced no result')
    if data.get('tests_run', 0) <= 0 or not cases:
        errors.append('empty suite')
    if any(c['status'] not in ('passed', 'skipped') for c in cases):
        errors.append('failed/error/expected-failure/incomplete case')
    allowed = set(required) if allow_missing else set()
    if any(c['id'] not in allowed for c in skipped):
        errors.append('SKIP is not acceptance')
    for test_id in required:
        accepted = ('passed', 'skipped') if allow_missing else ('passed',)
        if statuses.get(test_id) not in accepted:
            errors.append('required Swift fixture not passed: ' + test_id)
    return errors, skipped


def run_validation(root, out, allow_missing_swift=False, suites=SUITES):
    root, out = Path(root).resolve(), Path(out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    report = {'schema': 1, 'kind': 'READCC61_REAL_SWIFT_FIXTURE_REGRESSIONS',
              'started_at': datetime.now(timezone.utc).isoformat(),
              'mode': 'allow-missing-swift' if allow_missing_swift else 'require-swift',
              'acceptance': 'FAIL', 'native_fixture_pass': False,
              'device_tested': False, 'uikit_tested': False,
              'scope': '14 source-contract suites plus actual production Swift fixtures; not app/device/UI acceptance',
              'suites': [], 'skips': [], 'errors': [], 'tests_run': 0,
              'log_policy': 'literal child output with URL/secret redaction; raw private files are not uploaded'}
    try:
        report.update(identity(root))
        if allow_missing_swift and os.environ.get('GITHUB_ACTIONS') == 'true':
            raise ValueError('--allow-missing-swift is forbidden in CI')
        available = swift_available()
        report['swiftc_executable'] = available
        if not available and not allow_missing_swift:
            raise ValueError('required swiftc missing, non-executable or --version failed; no suites executed')
        for name, target in suites:
            data = run_suite(root, out, name, target)
            data.update({key: report[key] for key in ('head_sha', 'manifest_sha256', 'run_id', 'run_attempt')})
            save_json(out / (name + '.json'), data)
            errors, skips = evaluate(data, REQUIRED_SWIFT.get(name, ()),
                                     allow_missing_swift and not available)
            report['suites'].append({**data, 'errors': errors,
                                    'result_sha256': digest(out / (name + '.json'))})
            report['skips'].extend({'suite': name, **case} for case in skips)
            report['tests_run'] += data['tests_run']
            report['errors'].extend(name + ': ' + error for error in errors)
            print(f'{name}: tests={data["tests_run"]} skips={len(skips)} ' + ('FAIL' if errors else 'complete'))
            for case in skips:
                print(scrub('  SKIP ' + case['id'] + ': ' + case.get('reason', '')))
        if identity(root) != {key: report[key] for key in ('head_sha', 'manifest_sha256', 'run_id', 'run_attempt')}:
            raise ValueError('run/head/manifest changed during execution')
        if not report['errors']:
            if allow_missing_swift or not available or report['skips']:
                report['acceptance'] = 'LOCAL_PARTIAL_NOT_NATIVE_PASS'
            else:
                report['acceptance'] = 'PASS'
                report['native_fixture_pass'] = True
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        report['errors'].append(scrub(str(error)))
    report['finished_at'] = datetime.now(timezone.utc).isoformat()
    save_json(out / 'summary.json', report)
    print('ReadCC61 acceptance: ' + report['acceptance'])
    return 1 if report['errors'] else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--output', type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--require-swift', action='store_true')
    mode.add_argument('--allow-missing-swift', action='store_true')
    parser.add_argument('--_child-target', help=argparse.SUPPRESS)
    parser.add_argument('--_child-result', type=Path, help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args._child_target:
        return child_suite(args.root.resolve(), args._child_target, args._child_result)
    return run_validation(args.root, args.output or args.root / 'trollstore-output/readcc61-validation',
                          args.allow_missing_swift)


if __name__ == '__main__':
    sys.exit(main())
