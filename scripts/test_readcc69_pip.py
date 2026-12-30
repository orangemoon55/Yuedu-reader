"""PiP route contracts plus an actual pixel fixture on Swift-equipped Macs."""
from pathlib import Path
import platform, shutil, subprocess, tempfile, unittest

FILM = Path(__file__).resolve().parents[1] / 'Packages/YingxiaFilmUI'
UI = FILM / 'Sources/YingxiaFilmUI/Upstream'
SRC = (UI / 'KSCompositedPictureInPicture.swift').read_text()
DRAW = SRC[SRC.index('private final class PiPSDRTransfer'):SRC.index('/// Owns presentation')]
SUBMIT = SRC[SRC.index('    func submit('):SRC.index('    func refresh(')]

class PiP69(unittest.TestCase):
    def test_linked_output(self):
        self.assertIn('path: "Vendor/KSPlayer/Sources/KSPlayer"', (FILM / 'Package.swift').read_text())
        self.assertIn('let engine = KSPlaybackEngine()', (UI / 'IOSPlaybackSession.swift').read_text())
        engine = (UI / 'KSPlaybackEngine.swift').read_text()
        for key in ('KSCompositedPictureInPicture(engine: self', 'return presenter.submit(', 'active: output.pictureInPictureActive'):
            self.assertIn(key, engine)
        metal = (FILM / 'Vendor/KSPlayer/Sources/KSPlayer/MEPlayer/MetalPlayView.swift').read_text()
        self.assertIn('guard pictureInPictureFrame(pixelBuffer, cmtime) else { return false }', metal)
        self.assertIn('pictureInPictureActive && outputPlaying && !outputInvalidated', metal)

    def test_routes(self):
        self.assertIn('if active, !toneMapToSDR, let pixel = original.cvPixelBuffer', SUBMIT)
        branch = SUBMIT.split('switch CVPixelBufferGetPixelFormatType(pixel)')[1].split('default: break')[0]
        self.assertEqual(branch.count('kCVPixelFormatType_'), 3)
        for key in ('420YpCbCr8BiPlanarVideoRange','420YpCbCr8BiPlanarFullRange','32BGRA'):
            self.assertIn(key, branch)
        self.assertIn('transfer.draw(pixel, into: buffer, overlay: overlay)', branch)
        self.assertIn('if let overlay { rendered = CIImage(cgImage: overlay)', SUBMIT)
        self.assertEqual(SUBMIT.count('pictureInPictureSubtitles(at: time)'), 1)

    def test_no_unchecked_sample(self):
        checks = ['layer.isReadyForMoreMediaData','makeBuffer(size: size)', 'CVBufferRemoveAllAttachments(buffer)', 'transfer.draw(', 'if !transferred', 'try context.startTask', 'try task.waitUntilCompleted()', 'catch { return false }', 'CMVideoFormatDescriptionMatchesImageBuffer', 'CMSampleBufferCreateReadyWithImageBuffer', 'layer.enqueue(sample)', 'guard layer.status != .failed', 'accepted &+= 1']
        pos = [SUBMIT.index(s) for s in checks]
        self.assertEqual(pos, sorted(pos))
        self.assertEqual(SUBMIT.count('layer.enqueue('), 1)
        self.assertNotIn('context.render(', SUBMIT)
        self.assertIn('kCVPixelBufferPoolAllocationThresholdKey as String: 4', SRC)

    def test_read_only_input_and_release(self):
        self.assertIn('source !== target', DRAW)
        self.assertIn('from: source, to: target) == noErr', DRAW)
        self.assertIn('defer { CVPixelBufferUnlockBaseAddress(target, []) }', DRAW)
        self.assertNotIn('LockBaseAddress(source', DRAW)
        self.assertIn('CVPixelBufferGetBytesPerRow(target)', DRAW)
        self.assertIn('now + 5', SRC)

    @unittest.skipUnless(platform.system() == 'Darwin' and shutil.which('swiftc'), 'requires Mac Swift/VideoToolbox')
    def test_real_pixels(self):
        with tempfile.TemporaryDirectory() as folder:
            src = Path(folder) / 'main.swift'
            exe = Path(folder) / 'pixels'
            src.write_text('import Foundation\nimport VideoToolbox\nimport CoreGraphics\n' + DRAW + PIXELS)
            subprocess.run(['swiftc', str(src), '-o', str(exe)], check=True)
            subprocess.run([str(exe)], check=True)

PIXELS = r'''
func make(_ side: Int) -> CVPixelBuffer {
    var b: CVPixelBuffer?
    let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
    precondition(CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &b) == 0)
    return b!
}
func bytes(_ b: CVPixelBuffer, fill: Bool = false) -> [UInt8] {
    precondition(CVPixelBufferLockBaseAddress(b, []) == 0)
    defer { CVPixelBufferUnlockBaseAddress(b, []) }
    let p = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)
    var result = [UInt8]()
    for y in 0..<CVPixelBufferGetHeight(b) {
        for x in 0..<CVPixelBufferGetWidth(b) {
            let i = y * CVPixelBufferGetBytesPerRow(b) + x * 4
            if fill { p[i] = 255; p[i+1] = 0; p[i+2] = 0; p[i+3] = 255 }
            result += [p[i],p[i+1],p[i+2]]
        }
    }
    return result
}
private let transfer = PiPSDRTransfer()
let source = make(128), target = make(64), before = bytes(source, fill: true)
precondition(!transfer.draw(source, into: source, overlay: nil))
precondition(transfer.draw(source, into: target, overlay: nil))
let base = bytes(target)
precondition(base[0] > 220 && base[2] < 30)
let ctx = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.clear(CGRect(x: 0,y: 0,width: 64,height: 64))
ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
ctx.fill(CGRect(x: 0,y: 0,width: 64,height: 16))
precondition(transfer.draw(source, into: target, overlay: ctx.makeImage()!))
let over = bytes(target)
precondition(over[0] > 220 && over[over.count-1] > 220)
precondition(transfer.draw(source, into: target, overlay: nil))
precondition(bytes(target) == base && bytes(source) == before)
'''

if __name__ == '__main__': unittest.main()
