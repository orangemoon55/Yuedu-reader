"""Resource library → module: bounded previews and pager lifecycle, offline."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

UI = Path(__file__).resolve().parents[1] / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
BOARD = (UI / 'FilmModuleBoard.swift').read_text()
LAYOUT = (UI / 'FilmModuleLayout.swift').read_text()
HERO = (UI / 'FilmModuleCards.swift').read_text().split('struct FilmModuleHero: View {')[1].split('struct FilmModuleNetwork:')[0]


class LibraryModule(unittest.TestCase):
    def test_first_page_is_consumed_once_after_cancellation_check(self):
        fetch = BOARD.split('func fetch(_ category:')[1].split('struct FilmModuleBoard:')[0]
        self.assertNotIn('.lazy.filter', fetch)
        self.assertLess(fetch.index('await client.list('), fetch.index('try Task.checkCancellation()'))
        self.assertLess(fetch.index('try Task.checkCancellation()'),
                        fetch.index('videos[key] = FilmModuleLayout.preview(page.videos)'))
        self.assertIn('for item in items where seen.insert(item.id).inserted', LAYOUT)
        self.assertIn('if result.count == 14 { break }', LAYOUT)

    def test_transient_geometry_does_not_mount_pager(self):
        reader = BOARD.split('GeometryReader { geo in')[1].split('board(width: geo.size.width')[0]
        for dimension in ('width', 'height'):
            self.assertIn(f'geo.size.{dimension}.isFinite', reader)
            self.assertIn(f'geo.size.{dimension} > 0', reader)

    def test_shrinking_or_replaced_rail_invalidates_timer_and_selection(self):
        self.assertIn('TabView(selection: selection)', HERO)
        self.assertIn('Binding(get: { current }', HERO)
        self.assertIn('videos.indices.contains(value)', HERO)
        self.assertIn(r'let ids = videos.map(\.id)', HERO)
        self.assertIn('Advance(ids: ids, index: current)', HERO)
        self.assertIn('? advance : nil', HERO)
        self.assertIn('Task.sleep(for: .milliseconds(4500))', HERO)
        self.assertLess(HERO.index('Task.sleep'), HERO.index('guard !Task.isCancelled, !touching, current == advance.index'))

    @unittest.skipUnless(shutil.which('swiftc'), 'native Swift unavailable')
    def test_production_preview_and_binding(self):
        # Exercise the production policy and the two pager accessors without an iOS host.
        accessors = HERO[HERO.index('private var current:'):HERO.index('private struct Advance:')]
        source = LAYOUT + '''
struct Row: Identifiable {
    let key: Int, ordinal: Int
    var id: Int { precondition(ordinal >= 0, "read beyond 14 unique items"); return key }
}
for count in [0, 1, 13, 14, 15, 40] {
    let input: [Row] = (0..<(2 * count)).map { Row(key: $0 / 2, ordinal: $0) }
    let output = FilmModuleLayout.preview(input)
    let expected = (0..<min(count, 14)).map { 2 * $0 }
    precondition(output.map { $0.ordinal } == expected)
}
let first = (0..<14).map { Row(key: $0, ordinal: $0) }
precondition(FilmModuleLayout.preview(first + [Row(key: 14, ordinal: -1)]).count == 14)
struct Binding<T> { let get: () -> T; let set: (T) -> Void }
final class Page { var value = 9 }
struct Pager {
    var videos = Array(0..<10)
    let state = Page()
    var page: Int { get { state.value } nonmutating set { state.value = newValue } }
''' + accessors + '''
    mutating func check() {
        precondition(selection.get() == 9)
        videos = [0, 1]
        precondition(videos.indices.contains(selection.get()))
        selection.set(1); selection.set(9); selection.set(-1)
        precondition(page == 1)
        videos = [0]
        precondition(selection.get() == 0)
    }
}
var pager = Pager()
pager.check()
'''
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'main.swift'
            exe = Path(tmp) / 'module'
            path.write_text(source)
            subprocess.run(['swiftc', str(path), '-o', str(exe)], check=True, timeout=90)
            subprocess.run([str(exe)], check=True, timeout=10)


if __name__ == '__main__':
    unittest.main()
