"""ReadCC 67: production hero wiring; UIKit/device feedback is not simulated."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

UI = Path(__file__).resolve().parents[1] / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream'
HOME = (UI / 'DiscoverView.swift').read_text()
PAGER = (UI / 'DiscoverHeroPager.swift').read_text()
ART = (UI / 'DiscoverArtwork.swift').read_text()
DETAIL = (UI / 'DiscoverDetailView.swift').read_text()


class Hero67(unittest.TestCase):
    def test_manual_settlement_only(self):
        end = HOME.split('onEnd: { page in', 1)[1].split('onTap:', 1)[0]
        self.assertIn('state.dragging, items.indices.contains(page)', end)
        self.assertLess(end.index('state.id = items[page].key'), end.index('state.finishManualPage('))
        self.assertEqual(HOME.count('state.finishManualPage('), 2)  # swipe + dot
        self.assertEqual(HOME.count('feedback.selectionChanged()'), 1)
        self.assertIn('previous != requested && selected == requested', PAGER)
        self.assertIn('target ?? model.selection', PAGER)
        self.assertIn('guard moving, !view.isDragging', PAGER)
        self.assertIn('state == .cancelled || state == .failed', PAGER)
        self.assertNotIn('sensoryFeedback(', HOME)

    def test_window_and_reuse(self):
        for token in ('[index + 1, index - 1]', 'paints.filter { keep.contains',
                      'priority: .userInitiated', 'priority: .utility', 'window == request',
                      'DiscoverPainter.shared.poster(fallback)', 'DiscoverPainter.shared.poster(preferred)'):
            self.assertIn(token, HOME)
        self.assertIn('DiscoverPainter.shared.poster(url)', DETAIL)
        self.assertIn('anchor: .center', ART)
        self.assertIn('CGImageSourceThumbnailMaxPixelSize: maxPixels', ART)
        self.assertIn('maxPixels : 1920', ART)

    def test_scoped_bounded_validated_cache(self):
        for token in ('settings.serviceIdentity', 'session.identity', 'MediaCache.shared.revision',
                      'session.current', 'ticket: ticket', 'resource.cacheKey', 'pending[key]?.id == request.id',
                      'request.waiters.isEmpty', 'order.count > 3', 'bytes > 32 * 1024 * 1024',
                      'TMDBServiceSettings.artworkURL(source, settings: settings)', 'preferred != configured'):
            self.assertIn(token, ART)
        disk = ART.split('let ticket = disk.ticket()', 1)[1]
        sequence = [disk.index(t) for t in ('disk.data(', 'TMDBServiceSettings.artworkData(',
                    'let paint = await renderer.decode', 'disk.store(')]
        self.assertEqual(sequence, sorted(sequence))
        self.assertNotIn('URLSession', ART)

    @unittest.skipUnless(shutil.which('swiftc'), 'Swift compiler unavailable')
    def test_production_swift_policies(self):
        size = ART[ART.index('enum DiscoverPosterSize'):ART.index('private struct DiscoverPosterSession')]
        code = PAGER.split('#if os(iOS)', 1)[0] + size + '''
let feedback = DiscoverHeroPaging.shouldNotify
precondition(!feedback(nil, "a", "a") && !feedback("a", "a", "a"))
precondition(feedback("a", "b", "b") && feedback("b", "a", "a"))
precondition(!feedback("a", "b", "c"))
let target = DiscoverHeroPaging.target
precondition(target(0, 0, -1, 4) == 0 && target(3, 3, 1, 4) == 3)
precondition(target(1, 1.08, 0, 4) == 1 && target(1, 2.6, 1, 4) == 2)
let prefix = "https://image.tmdb.org/t/p/"
let preferred = DiscoverPosterSize.preferred
precondition(preferred(URL(string: prefix + "w500/x.jpg")!) == URL(string: prefix + "w780/x.jpg")!)
for address in [prefix + "original/x.jpg", prefix + "w500/x.jpg?q=1", "https://mirror.invalid/t/p/w500/x.jpg"] {
    let url = URL(string: address)!
    precondition(preferred(url) == url)
}
'''
        with tempfile.TemporaryDirectory() as directory:
            src = Path(directory) / 'main.swift'
            exe = Path(directory) / 'hero'
            src.write_text(code)
            subprocess.run(['swiftc', str(src), '-o', str(exe)], check=True)
            subprocess.run([str(exe)], check=True)


if __name__ == '__main__':
    unittest.main()
