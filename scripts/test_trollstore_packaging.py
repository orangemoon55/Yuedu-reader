"""Portable regressions; Apple tool calls are mocked, no cloud or signing required."""
import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import stat
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import prepare_trollstore_test as packaging
from test_ipa_compatibility import macho


class BuildSettingsTests(unittest.TestCase):
    def test_shell_flags_match_both_configuration_guards(self):
        script = (packaging.ROOT / 'scripts/build_trollstore_test.sh').read_text()
        self.assertIn('-configuration Debug', script)
        for key, value in packaging.BUILD_REQUIREMENTS.items():
            if key != 'CONFIGURATION':
                self.assertIn(f'  {key}={value}\n', script)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            app = root / 'Products/Test.app'
            actual = dict(packaging.BUILD_REQUIREMENTS, PRODUCT_BUNDLE_IDENTIFIER='com.local.qingyun',
                          WRAPPER_EXTENSION='app', BUILT_PRODUCTS_DIR=str(app.parent), WRAPPER_NAME=app.name)
            settings = root / 'settings.json'
            settings.write_text(json.dumps([{'buildSettings': actual}]))
            path = root / 'app-path.txt'
            with patch.dict(os.environ, TROLLSTORE_PRIVATE_DIR=str(root), TEST_BUNDLE_ID='com.local.qingyun'):
                packaging.locate(settings, path)
            self.assertEqual(path.read_text(), str(app))
            # The same guard is invoked by package() before staging or signing.
            packaging.check_build_settings([actual])
        for key in packaging.BUILD_REQUIREMENTS:
            changed = dict(actual, **{key: 'incorrect'})
            with self.subTest(key=key), self.assertRaises(ValueError):
                packaging.check_build_settings([changed])

    def test_branding_still_verifies_and_detects_tampering(self):
        packaging.verify_brand_icon()
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'scripts').mkdir()
            (root / 'scripts/qingyun_branding.json').write_text('{"name":"wrong"}')
            with patch.object(packaging, 'ROOT', root), self.assertRaises(ValueError):
                packaging.verify_brand_icon()

    def test_cloud_guard_still_rejects_non_cloud(self):
        with patch.dict(os.environ, GITHUB_ACTIONS='false'), self.assertRaises(ValueError):
            packaging.cloud_only()


class PackageTests(unittest.TestCase):
    def test_optimized_debug_reaches_archive_and_strips_before_first_signature(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            bid = 'com.local.qingyun'
            app = root / 'Products/Test.app'
            settings = root / 'settings.json'
            path_file = root / 'app-path.txt'
            entries = []
            for suffix, relative in [('', ''), ('.shareextension', 'PlugIns/Share.appex'),
                                     ('.widget', 'PlugIns/Widget.appex')]:
                bundle = app / relative
                bundle.mkdir(parents=True)
                packaging.save(bundle / 'Info.plist', {
                    'CFBundleIdentifier': bid + suffix, 'CFBundleExecutable': 'Binary',
                    'CFBundlePackageType': 'XPC!' if suffix else 'APPL',
                    'CFBundleInfoDictionaryVersion': '6.0', 'MinimumOSVersion': '17.0',
                    'ReaderStandalone': True,
                })
                (bundle / 'Binary').write_bytes(macho(kind=2, text_size=16))
                ent = root / packaging.ENTITLEMENTS[suffix]
                ent.parent.mkdir(parents=True, exist_ok=True)
                packaging.save(ent, {'com.apple.security.application-groups': ['group.' + bid]})
                entries.append({'buildSettings': dict(packaging.BUILD_REQUIREMENTS,
                                                      PRODUCT_BUNDLE_IDENTIFIER=bid + suffix)})
            packaging.save(app / 'GoogleService-Info.plist', {'BUNDLE_ID': bid})
            settings.write_text(json.dumps(entries))
            path_file.write_text(str(app))
            calls = []

            def apple_tool(*args):
                calls.append(args)
                if args[0] == '/usr/bin/ditto':
                    shutil.copytree(args[-2], args[-1], symlinks=True)
                return ''

            output = root / 'Qingyun-v8.ipa'
            with patch.dict(os.environ, TROLLSTORE_PRIVATE_DIR=str(root), TEST_BUNDLE_ID=bid), \
                    patch.object(packaging, 'ROOT', root), \
                    patch.object(packaging, 'cloud_only'), \
                    patch.object(packaging, 'check_binary'), \
                    patch.object(packaging, 'run', side_effect=apple_tool), \
                    contextlib.redirect_stdout(io.StringIO()):
                packaging.package(settings, path_file, output)
            strips = [i for i, call in enumerate(calls) if call[:3] == ('xcrun', 'strip', '-S')]
            signatures = [i for i, call in enumerate(calls) if call[:2] == ('/usr/bin/codesign', '--force')]
            self.assertEqual(len(strips), 3)
            self.assertTrue(all(calls[index][:4] == ('xcrun', 'strip', '-S', '-x') for index in strips))
            self.assertEqual(len(signatures), 0)
            self.assertEqual(len([c for c in calls if c[:2] == ('/usr/bin/codesign', '--remove-signature')]), 0)
            self.assertFalse(any('--sign' in call for call in calls))
            signature_report = json.loads((root / 'SIGNATURE_REPORT.json').read_text())
            self.assertEqual(signature_report['policy'], 'UNSIGNED_NO_TEAM')
            self.assertFalse(signature_report['ad_hoc_signature'])
            self.assertEqual(len(signature_report['images']), 3)
            with zipfile.ZipFile(output) as archive:
                self.assertIsNone(archive.testzip())
                self.assertIn('Payload/Test.app/Info.plist', archive.namelist())


class StripTests(unittest.TestCase):
    def test_all_real_linked_images_stripped_once_before_signing(self):
        with tempfile.TemporaryDirectory() as temporary:
            app = Path(temporary) / 'Test.app'
            app.mkdir()
            images = []
            for name, kind in [('Test', 2), ('Frameworks/A.framework/A', 6),
                               ('PlugIns/Share.appex/Share', 2), ('Code.bundle/Code', 8)]:
                path = app / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(macho(kind=kind, text_size=32) + b'debug padding')
                images.append(path)
            (app / 'Alias').symlink_to('Test')
            resource = app / 'real.js'
            resource.write_bytes(b'real business resource')
            calls = []

            def strip(*args):
                self.assertEqual(args[:4], ('xcrun', 'strip', '-S', '-x'))
                path = args[4]
                calls.append(path)
                path.write_bytes(path.read_bytes().removesuffix(b'debug padding'))
                return ''

            with patch.object(packaging, 'run', side_effect=strip):
                before, after = packaging.strip_debug_symbols(app)
            self.assertCountEqual(calls, images)
            self.assertEqual(before - after, len(images) * len(b'debug padding'))
            self.assertEqual(resource.read_bytes(), b'real business resource')

    def test_unknown_macho_type_fails_before_any_strip(self):
        with tempfile.TemporaryDirectory() as temporary:
            app = Path(temporary)
            (app / 'Binary').write_bytes(macho(kind=1))
            with patch.object(packaging, 'run') as run, self.assertRaises(ValueError):
                packaging.strip_debug_symbols(app)
            run.assert_not_called()


class ArchiveTests(unittest.TestCase):
    def fixture(self, root):
        payload = root / 'Payload'
        app = payload / '轻云出岫.app'
        app.mkdir(parents=True)
        (app / 'Test').write_bytes(b'code' * 4096)
        (app / 'Test').chmod(0o755)
        (app / 'Info.plist').write_bytes(b'<plist/>')
        (app / 'Info.plist').chmod(0o644)
        resources = app / 'Versions/A/Resources'
        resources.mkdir(parents=True)
        (resources / 'zh-Hans.js').write_bytes('业务资源'.encode() * 500)
        (app / 'Versions/Current').symlink_to('A', target_is_directory=True)
        (app / 'Resources').symlink_to('Versions/Current/Resources', target_is_directory=True)
        return payload, app

    def test_exact_tree_permissions_symlinks_level9_and_crc(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            payload, app = self.fixture(root)
            output = root / 'Qingyun-v8.ipa'
            with patch.object(zipfile.ZipFile, 'write', autospec=True,
                              side_effect=zipfile.ZipFile.write) as write:
                before, after = packaging.write_ipa(payload, output)
                self.assertTrue(write.called)
                self.assertTrue(all(call.args[0].compresslevel == 9 for call in write.call_args_list))
            self.assertLess(after, before)
            with zipfile.ZipFile(output) as archive:
                self.assertIsNone(archive.testzip())
                prefix = f'Payload/{app.name}/'
                executable = archive.getinfo(prefix + 'Test')
                self.assertEqual(stat.S_IMODE(executable.external_attr >> 16), 0o755)
                for item in archive.infolist():
                    self.assertTrue(item.filename == 'Payload/' or item.filename.startswith(prefix))
                    self.assertEqual(item.compress_type, zipfile.ZIP_DEFLATED)
                for name, target in [('Resources', 'Versions/Current/Resources'), ('Versions/Current', 'A')]:
                    link = archive.getinfo(prefix + name)
                    self.assertTrue(stat.S_ISLNK(link.external_attr >> 16))
                    self.assertEqual(archive.read(link), target.encode())
                # Symlink directories must not be traversed or duplicated.
                self.assertNotIn(prefix + 'Resources/zh-Hans.js', archive.namelist())
                resource = prefix + 'Versions/A/Resources/zh-Hans.js'
                self.assertEqual(archive.read(resource), (app / 'Versions/A/Resources/zh-Hans.js').read_bytes())

    def test_reject_unsafe_links_or_metadata_before_creating_ipa(self):
        for target in ['/etc/passwd', '../../../outside', 'missing', 'Link']:
            with self.subTest(target=target), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                payload, app = self.fixture(root)
                (app / 'Link').symlink_to(target)
                output = root / 'Test.ipa'
                with self.assertRaises(ValueError):
                    packaging.write_ipa(payload, output)
                self.assertFalse(output.exists())
        for name in ['._Info.plist', '__MACOSX/junk']:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temporary:
                root = Path(temporary)
                payload, app = self.fixture(root)
                path = app / name
                path.parent.mkdir(exist_ok=True)
                path.write_bytes(b'metadata')
                with self.assertRaises(ValueError):
                    packaging.write_ipa(payload, root / 'Test.ipa')


class SigningSettingsRegressionTests(unittest.TestCase):
    EMPTY = ('CODE_SIGN_IDENTITY', 'DEVELOPMENT_TEAM', 'PROVISIONING_PROFILE_SPECIFIER')

    def guard(self, items):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            packaging.check_build_settings(items)
        return output.getvalue()

    def test_all_eight_absence_combinations_across_three_targets(self):
        for mask in range(8):
            targets = []
            for index in range(3):
                item = dict(packaging.BUILD_REQUIREMENTS)
                for bit, key in enumerate(self.EMPTY):
                    if mask & (1 << bit):
                        item.pop(key)
                targets.append(item)
            with self.subTest(mask=mask):
                self.guard(targets)

    def test_present_identity_team_profile_are_strict_empty_strings(self):
        for key in self.EMPTY:
            for value in (None, False, True, 0, 1, 0.0, [], {}, ' ', '\t', '\n',
                          '-', 'Apple Development: PRIVATE_SENTINEL', 'PRIVATE_TEAM', 'PRIVATE_PROFILE'):
                for index in range(3):
                    items = [dict(packaging.BUILD_REQUIREMENTS) for _ in range(3)]
                    items[index][key] = value
                    with self.subTest(key=key, value=value, target=index), self.assertRaises(ValueError):
                        self.guard(items)

    def test_other_requirements_missing_or_wrong_type_still_fail(self):
        for key in packaging.BUILD_REQUIREMENTS:
            if key in self.EMPTY:
                continue
            for index in range(3):
                items = [dict(packaging.BUILD_REQUIREMENTS) for _ in range(3)]
                del items[index][key]
                with self.subTest(key=key, target=index, missing=True), self.assertRaises(ValueError):
                    self.guard(items)
                for value in (None, False, 0, [], {}, '', 'incorrect'):
                    items[index][key] = value
                    with self.subTest(key=key, target=index, value=value), self.assertRaises(ValueError):
                        self.guard(items)

    def test_signing_flags_never_accept_non_no(self):
        for key in ('CODE_SIGNING_ALLOWED', 'CODE_SIGNING_REQUIRED'):
            for value in ('YES', 'NO ', 'no', 'Automatic', None, False, 0):
                item = dict(packaging.BUILD_REQUIREMENTS, **{key: value})
                with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                    self.guard([item])
        for value in ('Automatic', '', 'Manual ', None):
            with self.subTest(style=value), self.assertRaises(ValueError):
                self.guard([dict(packaging.BUILD_REQUIREMENTS, CODE_SIGN_STYLE=value)])

    def test_empty_or_malformed_target_list_rejected(self):
        for items in ([], [None], [dict(packaging.BUILD_REQUIREMENTS), False]):
            with self.subTest(items=items), self.assertRaises(ValueError):
                self.guard(items)

    def test_diagnostics_allowlist_states_types_and_fixed_enums_only(self):
        first = dict(packaging.BUILD_REQUIREMENTS)
        first.pop('CODE_SIGN_IDENTITY')
        first['DEVELOPMENT_TEAM'] = None
        first['UNRELATED_SECRET'] = 'PRIVATE_SENTINEL_UNRELATED'
        second = dict(packaging.BUILD_REQUIREMENTS, CODE_SIGN_IDENTITY='PRIVATE_SENTINEL_IDENTITY',
                      DEVELOPMENT_TEAM='PRIVATE_SENTINEL_TEAM',
                      PROVISIONING_PROFILE_SPECIFIER='PRIVATE_SENTINEL_PROFILE',
                      CODE_SIGNING_ALLOWED='PRIVATE_SENTINEL_FLAG')
        output = io.StringIO()
        with contextlib.redirect_stdout(output), self.assertRaises(ValueError):
            packaging.check_build_settings([first, second])
        text = output.getvalue()
        self.assertNotIn('PRIVATE_SENTINEL', text)
        self.assertNotIn('UNRELATED_SECRET', text)
        report = json.loads(text.removeprefix('SIGN_SETTINGS_DIAGNOSTIC '))
        self.assertEqual(len(report['targets']), 2)  # all targets before the first failure
        states = report['targets'][0]['settings']
        self.assertEqual(set(states), set(self.EMPTY) | {
            'CODE_SIGNING_ALLOWED', 'CODE_SIGNING_REQUIRED', 'CODE_SIGN_STYLE'})
        self.assertEqual(states['CODE_SIGN_IDENTITY'], {'state': 'absent'})
        self.assertEqual(states['DEVELOPMENT_TEAM'], {'state': 'type', 'type': 'null'})
        self.assertEqual(states['PROVISIONING_PROFILE_SPECIFIER'], {'state': 'empty'})
        self.assertEqual(states['CODE_SIGNING_ALLOWED'], {'state': 'nonempty', 'value': 'NO'})
        self.assertEqual(report['targets'][1]['settings']['CODE_SIGN_IDENTITY'], {'state': 'nonempty'})
        self.assertEqual(report['targets'][1]['settings']['CODE_SIGNING_ALLOWED'], {'state': 'nonempty'})

    def test_locate_handles_three_targets_with_omitted_empty_keys(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            app = root / 'Products/Test.app'
            bid = 'com.local.readcc'
            entries = []
            for suffix in ('', '.shareextension', '.widget'):
                item = dict(packaging.BUILD_REQUIREMENTS, PRODUCT_BUNDLE_IDENTIFIER=bid + suffix,
                            WRAPPER_EXTENSION='appex' if suffix else 'app',
                            BUILT_PRODUCTS_DIR=str(app.parent), WRAPPER_NAME=app.name)
                for key in self.EMPTY:
                    item.pop(key)
                entries.append({'buildSettings': item})
            source = root / 'settings.json'
            source.write_text(json.dumps(entries))
            destination = root / 'path.txt'
            with patch.dict(os.environ, TROLLSTORE_PRIVATE_DIR=str(root), TEST_BUNDLE_ID=bid), \
                    contextlib.redirect_stdout(io.StringIO()):
                packaging.locate(source, destination)
            self.assertEqual(destination.read_text(), str(app))
            for index in range(3):
                entries[index]['buildSettings']['DEVELOPMENT_TEAM'] = 'PRIVATE_SENTINEL'
                source.write_text(json.dumps(entries))
                with patch.dict(os.environ, TROLLSTORE_PRIVATE_DIR=str(root), TEST_BUNDLE_ID=bid), \
                        contextlib.redirect_stdout(io.StringIO()), self.assertRaises(ValueError):
                    packaging.locate(source, destination)
                entries[index]['buildSettings'].pop('DEVELOPMENT_TEAM')

    def test_diagnostics_reach_existing_always_archived_redacted_build_log(self):
        shell = (packaging.ROOT / 'scripts/build_trollstore_test.sh').read_text()
        workflow = (packaging.ROOT / '.github/workflows/trollstore-test.yml').read_text()
        self.assertIn('exec >"$PRIVATE/raw.log" 2>&1', shell)
        self.assertIn('redact "$PRIVATE/raw.log" "$OUT/build.log"', shell)
        self.assertIn('trap finish EXIT', shell)
        self.assertIn('if: always()', workflow)
        self.assertIn('trollstore-output/build.log', workflow)
        report = self.guard([dict(packaging.BUILD_REQUIREMENTS)])
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source, destination = root / 'raw.log', root / 'build.log'
            source.write_text(report)
            with patch.dict(os.environ, TROLLSTORE_PRIVATE_DIR=str(root)):
                packaging.redact(source, destination)
            self.assertIn('SIGN_SETTINGS_DIAGNOSTIC', destination.read_text())


if __name__ == '__main__':
    unittest.main()
