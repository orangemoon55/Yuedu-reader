#!/usr/bin/env python3
"""Local-only metadata contracts; static checks are NOT Swift/iOS execution.

If an EXISTING swiftc is available, compile the real pure episode/merge sources,
real extracted catalog/group declarations, and exact runtime guards from views.
No dependency resolution, install, network, or Python behavior simulation.
"""
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore'
UI = ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
FIXTURES = ROOT / 'scripts/fixtures/film_metadata_safety'


def declaration(text, marker):
    """Extract a balanced declaration, without rewriting production behavior."""
    start = text.index(marker)
    cursor = text.index('{', start) + 1
    depth = 1
    while depth:
        depth += (text[cursor] == '{') - (text[cursor] == '}')
        cursor += 1
    return text[start:cursor]


def runtime_guard(text, marker, function):
    condition = text.split(marker, 1)[1].split('{', 1)[0].strip()
    if not re.fullmatch(r'runtime\.isFinite,\s*runtime > 0,\s*let minutes = Int\(exactly: runtime\.rounded\(\.(?:towardZero|toNearestOrAwayFromZero)\)\)', condition):
        raise AssertionError('Production runtime guard changed; review fixture extraction')
    return f'func {function}(_ runtime: Double) -> Int? {{ if {condition} {{ return minutes }}; return nil }}\n'


def native_source():
    catalog = (CORE / 'TMDBCatalog.swift').read_text()
    search = (CORE / 'TMDBCatalogSearch.swift').read_text()
    match = (CORE / 'TMDBMatch.swift').read_text()
    views = (UI / 'TMDBViews.swift').read_text()
    episodes = (UI / 'LocalCatalogEpisodes.swift').read_text()
    model = (UI / 'DiscoverSearchView.swift').read_text()
    types = ['public enum TMDBMatch {', declaration(match, 'public enum MediaType:'), '}',
             'public enum TMDBCatalog {', declaration(catalog, 'public enum Feed:'),
             declaration(catalog, 'public struct Item:'),
             declaration(catalog, 'public struct Person:'), declaration(catalog, 'public struct Brand:'),
             declaration(catalog, 'public struct Collections:'),
             declaration(search, 'public struct SearchPerson:'), declaration(search, 'public struct Keyword:'),
             declaration(search, 'public struct SearchPage:'), '}']
    guards = runtime_guard(episodes, 'if let runtime = value.info?.runtime,', 'localEpisodeMinutes')
    guards += runtime_guard(views, 'else if let runtime,', 'tmdbFactsMinutes')
    guards += runtime_guard(views, 'if let runtime = info?.runtime,', 'tmdbEpisodeMinutes')
    return '\n'.join(['import Foundation', *types, (CORE / 'TMDBDomesticPeoplePolicy.swift').read_text(),
                      (UI / 'LocalCatalogSearchResults.swift').read_text(),
                      declaration(model, 'struct DiscoverSearchGroup {'), guards,
                      (FIXTURES / 'main.swift').read_text()])


class MetadataSafetyContracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.numbers = (CORE / 'LocalDetailEpisodeNumbers.swift').read_text()
        cls.model = (UI / 'DiscoverSearchView.swift').read_text()
        cls.helper = (UI / 'LocalCatalogSearchResults.swift').read_text()
        cls.episodes = (UI / 'LocalCatalogEpisodes.swift').read_text()
        cls.views = (UI / 'TMDBViews.swift').read_text()
        cls.cases = json.loads((FIXTURES / 'cases.json').read_text())

    def test_mapping_checks_remote_offset_sum_subtraction_and_bounds(self):
        mapping = declaration(self.numbers, 'public static func mappedNumbers(')
        for checked in ('episode.addingReportingOverflow(offset)', 'before.addingReportingOverflow(count)',
                        'number.subtractingReportingOverflow(before)', 'before.addingReportingOverflow(1)',
                        'guard count >= 0', 'guard !overflow', 'guard !firstOverflow, !lastOverflow'):
            self.assertIn(checked, mapping)
        for unsafe in ('$0 + offset', 'reduce(0, +)', '$0 - before', 'before + 1', 'before + count', '&+', '&-'):
            self.assertNotIn(unsafe, mapping)
        self.assertIn('if absolute { return parsed.map(relative) }', mapping)
        self.assertIn('known.min() == first', mapping)
        self.assertIn('known.allSatisfy({ $0 <= last })', mapping)

    def test_tmdb_call_still_uses_checked_mapper_and_duplicate_safe_lookup(self):
        match = (CORE / 'TMDBMatch.swift').read_text()
        call = declaration(match, 'func episodes(for names:')
        self.assertIn('LocalDetailEpisodeNumbers.mappedNumbers(names', call)
        self.assertIn('absolute: numbering == .absolute, offset: offset)', call)
        self.assertEqual(call.count('uniquingKeysWith:'), 2)

    def test_all_three_runtime_guards_use_exact_conversion_and_original_rounding(self):
        self.assertNotRegex(self.episodes + self.views, r'Int\(runtime(?:\.rounded\(\))?\)')
        self.assertEqual(self.episodes.count('Int(exactly: runtime.rounded(.towardZero))'), 1)
        self.assertEqual(self.views.count('Int(exactly: runtime.rounded(.towardZero))'), 1)
        self.assertEqual(self.views.count('Int(exactly: runtime.rounded(.toNearestOrAwayFromZero))'), 1)
        native_source()  # Also checks exact extraction of the production guards.

    def test_first_page_and_pagination_share_the_same_group_merge(self):
        load = declaration(self.model, 'private func first(_ kind:')
        self.assertIn('async let movies = first(.movie', self.model)
        self.assertIn('async let series = first(.tv', self.model)
        self.assertIn('async let people = first(.person', self.model)
        more = declaration(self.model, 'func more(_ kind:')
        group = declaration(self.model, 'struct DiscoverSearchGroup {')
        self.assertIn('result.merge(page)', load)
        self.assertLess(load.index('result.merge(page)'), load.index('groups[kind] = result'))
        self.assertIn('group.merge(page)', more)
        self.assertNotIn('page.items.filter', more)
        self.assertNotIn('DiscoverSearchGroup(items: page.items', load)
        self.assertIn('merging(items, result.items, by: \\.key)', group)
        self.assertIn('merging(people, result.people, by: \\.id)', group)
        self.assertIn('page = result.page; totalPages = result.totalPages', group)

    def test_pure_helper_preserves_real_identity_without_position_substitution(self):
        self.assertIn('[existing, incoming].joined().filter', self.helper)
        self.assertIn('seen.insert($0[keyPath: id]).inserted', self.helper)
        self.assertNotIn('SwiftUI', self.helper)
        self.assertNotIn('uniqueKeysWithValues', self.helper)
        self.assertNotRegex(self.helper, r'enumerated|indices|offset|sorted')
        self.assertIn('ForEach(group.people)', self.model)
        self.assertIn('ForEach(group.items, id: \\.key)', self.model)
        self.assertNotIn('ForEach(group.items.indices', self.model)
        self.assertNotIn('ForEach(group.people.indices', self.model)

    def test_global_recommendations_do_not_trigger_legacy_birthplace_lookup(self):
        discover = (UI / 'DiscoverView.swift').read_text()
        policy = (CORE / 'TMDBDomesticPeoplePolicy.swift').read_text()
        catalog = (CORE / 'TMDBCatalog.swift').read_text()
        custom = (CORE / 'CustomTMDBService.swift').read_text()
        search = (CORE / 'TMDBCatalogSearch.swift').read_text()
        self.assertIn('peopleFailed', discover)
        self.assertNotIn('resolveMainlandPeople', discover + self.model)
        self.assertIn('FilmPeoplePool.shared.home(', discover)
        # Retain the safety checks on the unused Core utility itself.
        self.assertIn('resolveMainlandPeople', catalog)
        self.assertIn('private actor BirthplaceCache', catalog)
        self.assertIn('for _ in 0..<min(4, candidates.count)', catalog)
        self.assertIn('TMDBDomesticPeoplePolicy.filter(candidates, birthplaces: birthplaces.0)', catalog)
        self.assertIn('TMDBCatalog.builtInPerson(id, language: language, session: session, timeoutInterval: 8)', catalog)
        self.assertIn('URLQueryItem(name: "mode", value: "profile")', search)
        self.assertIn('URLQueryItem(name: "id", value: String(id))', search)
        self.assertIn('timeoutInterval: timeout', search)
        self.assertIn('settings.serviceIdentity + "|" + language', catalog)
        self.assertIn('fetchBirthplace(candidate.id, settings: settings, service: service', catalog)
        self.assertIn('"中国香港"', (ROOT / 'scripts/fixtures/film_metadata_safety/main.swift').read_text())
        self.assertIn('guard !outsideMainland.contains(where: { value.contains($0) }) else { return false }', policy)
        self.assertIn('"中国"', policy)
        self.assertIn('"beijing"', policy)
        self.assertIn('"北京"', policy)
        self.assertIn('birthplace: json["place_of_birth"] as? String ?? ""', custom)

    def test_fixtures_cover_numeric_boundaries_and_duplicate_first_page(self):
        names = {case['name'] for case in self.cases['mapping']}
        self.assertTrue({'ordinary-relative', 'ordinary-absolute', 'max-offset-rejected',
                         'sum-overflow-absolute', 'first-boundary-overflow', 'last-boundary-overflow',
                         'subtraction-underflow', 'mixed-offset-boundary'} <= names)
        values = {case['value'] for case in self.cases['runtime']}
        self.assertTrue({'1e30', 'nan', 'infinity', 'intMaxRounded', 'intMaxNextDown', '42.5'} <= values)
        for name in ('firstPage', 'nextPage'):
            page = self.cases[name]
            keys = [(item['mediaType'], item['id']) for item in page['items']]
            self.assertLess(len(set(keys)), len(keys), name)
            people = [person['id'] for person in page['people']]
            self.assertLess(len(set(people)), len(people), name)
        self.assertIn('movie:7', self.cases['expectedFirstItemKeys'])
        self.assertIn('tv:7', self.cases['expectedFirstItemKeys'])

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc not installed: real Swift numeric/identity fixture NOT executed')
    def test_real_swift_numeric_and_identity_fixtures(self):
        with tempfile.TemporaryDirectory(prefix='readcc-metadata-') as tmp:
            source = Path(tmp) / 'Fixture.swift'
            source.write_text(native_source())
            executable = Path(tmp) / 'metadata-fixture'
            subprocess.run(['swiftc', '-swift-version', '5', '-parse-as-library',
                            str(CORE / 'LocalDetailEpisodeNumbers.swift'), str(source), '-o', str(executable)], check=True)
            result = subprocess.run([str(executable), str(FIXTURES / 'cases.json')], check=True, text=True, capture_output=True)
            self.assertIn('PASS:', result.stdout)
            print(result.stdout.strip())


if __name__ == '__main__':
    unittest.main(verbosity=2)
