#!/usr/bin/env python3
"""Offline v64 contracts. On macOS compile the real models + decoder + matching policy."""
from pathlib import Path
import shutil, subprocess, tempfile, unittest
from test_film_metadata_safety import CORE, UI, declaration


def read(name):
    return (CORE / (name + '.swift')).read_text()


def fixture():
    match = read('TMDBMatch')
    catalog = read('TMDBCatalog') + read('TMDBCatalogSearch')
    douban = read('DoubanCatalog')
    types = ['import Foundation', 'public enum TMDBMatch {', declaration(match, 'static func normalizedLanguage('),
             match[match.index('public struct SearchResult:'):match.index('public struct Match:')],
             '}', 'public enum TMDBCatalog {']
    for kind in ('Item', 'SearchPerson', 'SearchPage', 'PersonWork', 'PersonProfile', 'Keyword'):
        types.append(declaration(catalog, 'public struct ' + kind + ':'))
    types += ['}', read('TMDBResponse'), 'public enum DoubanCatalog {', declaration(douban, 'public struct Item:'),
              douban[douban.index('public static func match('):], r'''
let decoder = JSONDecoder()
let d = try decoder.decode(TMDBMatch.Details.self, from: Data(#"{"mediaType":"tv","id":8,"name":"隐瞒之事","year":"2026","countries":["CN"],"cast":[null,{"name":"陈晓"}],"stills":[false],"season":{"number":1,"episodes":[null,{"number":1}]}}"#.utf8))
precondition(d.cast.count == 1 && d.season?.episodes.count == 1)
let page = try decoder.decode(TMDBCatalog.SearchPage.self, from: Data(#"{"people":[null,{"id":3,"name":"A"}]}"#.utf8))
precondition(page.people.count == 1 && page.items.isEmpty)
let item = DoubanCatalog.Item(id:"a", title:"隐瞒之事", year:2026, rating:nil, cover:nil, mediaType:.tv, subtitle:"2026 / 中国大陆 / 剧情 / 连奕琦 / 陈晓 杨子姗")
let results = try decoder.decode([TMDBMatch.SearchResult].self, from: Data(#"[{"id":1,"mediaType":"tv","name":"隐瞒之事","year":2020},{"id":2,"mediaType":"tv","name":"隐瞒之事","originalName":"かくしごと","year":2026},{"id":8,"mediaType":"tv","name":"隐瞒之事","year":2026}]"#.utf8))
// Two distinct IDs with the same kind, year and localized name are ambiguous.
precondition(DoubanCatalog.match(item,in:results) == nil)
precondition(DoubanCatalog.match(item,in:Array(results.prefix(2)))?.id == 2)
precondition(DoubanCatalog.match(item,in:[results[0]]) == nil)
precondition(DoubanCatalog.match(item,in:[results[2],results[2]])?.id == 8)
let other = DoubanCatalog.Item(id:"b",title:item.title,year:2026,rating:nil,cover:nil,mediaType:.tv,subtitle:"2026 / 日本 / 不同演职员")
precondition(DoubanCatalog.match(other,in:[results[2]])?.id == 8)
let movie = DoubanCatalog.Item(id:"a",title:item.title,year:2026,rating:nil,cover:nil,mediaType:.movie)
precondition(DoubanCatalog.match(movie,in:results) == nil)
precondition(TMDBMatch.normalizedLanguage("zh-hans_CN") == "zh-CN")
precondition(TMDBMatch.normalizedLanguage("zh-Hant-TW") == "zh-TW")
''']
    return '\n'.join(types)


class TMDBRecovery(unittest.TestCase):
    def test_fixture_extracts_real_models(self):
        self.assertIn('struct TMDBRow', fixture())

    def test_custom_degradation(self):
        service = read('CustomTMDBService')
        self.assertIn('let basic = try await object(path', service)
        self.assertIn('let data = try? await object("tv/', service)
        self.assertIn('title.id == id', service)

    def test_retry_and_cancellation(self):
        code = read('TMDBMatch')
        self.assertIn('attempt == 0, transient(error)', code)
        self.assertIn('value.mediaType == type, value.id == id', code)
        self.assertIn('try Task.checkCancellation()', declaration(code, 'static func get<T: Decodable>'))

    def test_ui_verifies_local_and_remote(self):
        self.assertIn('FilmTitleDestination(douban: item', (UI / 'DiscoverView.swift').read_text())
        code = (UI / 'FilmTitleDestination.swift').read_text()
        self.assertIn('DoubanCatalog.catalogMatches(item, in:', code)
        self.assertIn('hits.count == 1', code)
        for marker in ['mainlandEvidence', 'verifiedMatch', 'details.cast', 'details.countries', 'TMDBMatch.details(', 'Hiragana', 'Katakana']:
            self.assertNotIn(marker,read('DoubanCatalog'))
        self.assertIn('generation == attempt', code)
        self.assertNotIn('隐瞒之事', read('DoubanCatalog'))

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable')
    def test_swift(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'main.swift'
            path.write_text(fixture())
            binary = Path(tmp) / 'fixture'
            subprocess.run(['swiftc','-swift-version','6',str(path),'-o',str(binary)],check=True)
            subprocess.run([str(binary)],check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
