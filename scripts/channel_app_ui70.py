#!/usr/bin/env python3
"""Run the real app through the channel UI, NOT the isolated control harness."""
from pathlib import Path
import subprocess as sp, sys, re, json, shutil, tempfile

EXPECTED = {'testColdChannelSearchSurvivesRepeatedOpenWithoutFocusAssistance',
            'testSingleScreenTapAfterOrdinarySearchAndAcrossSheetReopen',
            'testCompactEditorSurvivesTypingClearScrollRotationAndClose'}


def validate(summary, tree):
    """Fail closed on incomplete, retried or contradictory XCTest evidence.

    Assumed shape for these non-parameterized XCTest methods: one leaf case
    per method. No real test-results/tests fixture is present locally yet;
    an expanded/repeated/unknown shape must be reviewed, never silently counted
    as the successful final attempt.
    """
    if not isinstance(summary, dict) or not isinstance(tree, dict):
        raise ValueError('Summary and tree must be objects')
    expected_counts = dict(passedTests=len(EXPECTED), totalTestCount=len(EXPECTED),
                           failedTests=0, skippedTests=0, expectedFailures=0)
    if (summary.get('result') != 'Passed' or
            any(type(summary.get(key)) is not int or summary[key] != count
                for key, count in expected_counts.items())):
        raise ValueError('Unexpected summary, non-integer counts or skipped tests')
    # A contradictory failure list is not overruled by an aggregate Passed.
    if 'testFailures' in summary and summary['testFailures'] != []:
        raise ValueError('Summary contains failures or an invalid failure list')
    roots = tree.get('testNodes')
    if not isinstance(roots, list) or not roots:
        raise ValueError('Missing test nodes')
    cases = []
    suite = 'ChannelPanelSearchUITests'

    def suite_parts(value):
        if not isinstance(value, str) or not value or value.split('.')[-1] != suite:
            raise ValueError('Malformed or wrong suite identity')
        return value.rpartition('.')[0]

    def identity_check(parent, case):
        modules = [suite_parts(parent['name'])]
        targets = []
        for owner, is_case in ((parent, False), (case, True)):
            if 'nodeIdentifier' not in owner:
                continue
            identifier = owner['nodeIdentifier']
            if not isinstance(identifier, str):
                raise ValueError('Malformed test identifier')
            parts = identifier.split('/')
            if is_case:
                name = case['name'].split('.')[-1].removesuffix('()')
                if len(parts) not in (2, 3) or parts[-1] not in (name, name + '()'):
                    raise ValueError('Case identifier disagrees with method')
                parts = parts[:-1]
            if len(parts) not in (1, 2):
                raise ValueError('Malformed suite identifier')
            modules.append(suite_parts(parts[-1]))
            if len(parts) == 2:
                target = parts[0].replace(' ', '_')
                if target != 'yuedu_appUITests':
                    raise ValueError('Wrong test target')
                targets.append(target)
        if len(set(filter(None, modules))) > 1 or len(set(targets)) > 1:
            raise ValueError('Conflicting module or target identities')

    def walk(node, parent=None):
        if (not isinstance(node, dict) or not isinstance(node.get('name'), str)
                or not isinstance(node.get('nodeType'), str) or not node['nodeType']):
            raise ValueError('Malformed test node')
        if 'result' in node and node['result'] != 'Passed':
            raise ValueError('Failed, skipped or unknown result anywhere in tree')
        children = node.get('children', [])
        if not isinstance(children, list):
            raise ValueError('Malformed test children')
        if node.get('nodeType') == 'Test Case':
            if parent is None or parent.get('name', '').split('.')[-1] != suite:
                raise ValueError('Wrong test suite')
            if parent.get('nodeType') != 'Test Suite' or node.get('result') != 'Passed':
                raise ValueError('Missing suite or case result')
            match = re.fullmatch(r'(?:ChannelPanelSearchUITests\.)?(test\w+)(?:\(\))?', node['name'])
            if not match or match[1] not in EXPECTED or children:
                raise ValueError('Unrelated, expanded or repeated case')
            identity_check(parent, node)
            cases.append(match[1])
        elif node.get('nodeType') in ('Test Case Run', 'Repetition', 'Test Repetition'):
            raise ValueError('Unexpected test execution or repetition node')
        for item in children:
            walk(item, node)

    for node in roots:
        walk(node)
    if sorted(cases) != sorted(EXPECTED):
        raise ValueError('Missing, repeated or unrelated cases')


def read_result(out, bundle, kind):
    if kind not in ('summary', 'tests'):
        raise ValueError('Unexpected xcresult export kind')
    raw = sp.check_output(['xcrun', 'xcresulttool', 'get', 'test-results', kind,
                           '--path', str(bundle)])
    # Preserve exact tool output before parsing or validation, including bad JSON.
    # These are future format fixtures, not synthesized evidence of a passed run.
    with (out / (kind + '.json')).open('xb') as stream:
        stream.write(raw)
    return json.loads(raw)


def main():
    if len(sys.argv)!=2 or not re.fullmatch('[A-Fa-f0-9-]{36}',sys.argv[1]):
        sys.exit('Usage: python3 scripts/channel_app_ui70.py IPHONE_SIMULATOR_UDID (software keyboard required)')
    if sys.platform != 'darwin' or not all(shutil.which(x) for x in ('xcodebuild','xcrun')):
        sys.exit('NOT RUN: macOS with Xcode and prepared simulator dependencies required')
    root=Path(__file__).resolve().parents[1]
    devices=json.loads(sp.check_output(['xcrun','simctl','list','devices','available','-j']))['devices']
    if not any(d['udid']==sys.argv[1] and 'iPhone' in d.get('deviceTypeIdentifier','') and d.get('isAvailable') for runtime,ds in devices.items() if '.iOS-' in runtime for d in ds):
        sys.exit('NOT RUN: select an available iPhone simulator')
    out=Path(tempfile.mkdtemp(prefix='ReadCC-channel-UI-'))
    result=out/'app.xcresult'
    print('Full app test output:',out,flush=True)
    cmd=['xcodebuild','test','-project','Yuedu-Reader.xcodeproj','-scheme','Yuedu-Reader','-configuration','Debug',
         '-destination','platform=iOS Simulator,id='+sys.argv[1],'-parallel-testing-enabled','NO',
         '-only-testing:yuedu appUITests/ChannelPanelSearchUITests','-resultBundlePath',str(result)]
    (out / 'command.json').write_text(json.dumps(cmd, ensure_ascii=False, indent=2) + '\n')
    (out / 'xcodebuild-version.txt').write_bytes(sp.check_output(['xcodebuild', '-version']))
    with (out/'app.log').open('xb') as log: sp.run(cmd,cwd=root,stdout=log,stderr=sp.STDOUT,check=True)
    summary = read_result(out, result, 'summary')
    tests = read_result(out, result, 'tests')
    validate(summary, tests)
    print('PASS: three full app UI tests. Physical Chinese keypad acceptance still required.')

if __name__=='__main__': main()
