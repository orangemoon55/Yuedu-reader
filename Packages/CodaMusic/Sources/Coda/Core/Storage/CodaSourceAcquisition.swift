import Foundation
import ImageIO
import AVFoundation

/// Volatile acquisition; retains the downloaded file, immutable source/provider
/// binding and authority all the way through asynchronous deck installation.
final class CodaSourceAcquisition: @unchecked Sendable, Equatable {
    static func == (lhs: CodaSourceAcquisition, rhs: CodaSourceAcquisition) -> Bool { lhs === rhs }
    let reference: CodaCustomTrackReference
    let lease: CodaSourceLease
    let media: CodaEphemeralAudio
    let quality: AudioQuality?
    let bitrate: Int?
    let title: String?
    private let validate: @MainActor () throws -> Void
    @MainActor
    init(reference: CodaCustomTrackReference, lease: CodaSourceLease, media: CodaEphemeralAudio,
         durationMS: Int, validate: @escaping @MainActor () throws -> Void) throws {
        self.reference = reference; self.lease = lease; self.media = media; self.validate = validate
        try validate()
        try CodaMediaPolicy.regularFile(media.url)
        let file = try FileHandle(forReadingFrom: media.url)
        defer { try? file.close() }
        let header = try file.read(upToCount: 42) ?? Data()
        let size = try media.url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= 256 * 1024 * 1024 else { throw CodaDeviceMediaError.unsafeMetadata }
        // A plausible URL, extension or FLAC header alone is not playable media.
        // Decode a bounded first block and reject encrypted/DRM, empty, HTML and
        // preview-length payloads before any candidate can win automatic routing.
        let audio = try AVAudioFile(forReading: media.url)
        guard audio.length > 0, audio.processingFormat.sampleRate.isFinite,
              audio.processingFormat.sampleRate > 0, audio.processingFormat.channelCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat,
                  frameCapacity: AVAudioFrameCount(min(audio.length, 4096))) else { throw CodaDeviceMediaError.invalidFile }
        try audio.read(into: buffer)
        guard buffer.frameLength > 0 else { throw CodaDeviceMediaError.invalidFile }
        let seconds = Double(audio.length) / audio.processingFormat.sampleRate
        if durationMS > 0, abs(seconds * 1000 - Double(durationMS)) > Double(AudioSourceTrackMatcher.maximumDurationDifferenceMS) {
            throw CodaDeviceMediaError.unavailable
        }
        let rate = AudioQualityOption.estimatedBitrate(byteCount: Double(size), durationSeconds: seconds)
        if let rate, rate < Self.minimumBitrate { throw CodaDeviceMediaError.unavailable }
        // Classify the actual local encoding: WAV/AIFF PCM and ALAC are lossless.
        // Unknown or unreadable non-FLAC data is not evidence of lossy encoding.
        quality = AudioQualityCheck.localTier(url: media.url, bitrate: rate, fallback: .standard)
            ?? AudioQualityCheck.flacTier(header: header)
        bitrate = rate.map { Int($0) }
        title = quality.map { AudioQualityOption.unifiedTitle(quality: $0, reportedBitrate: nil,
            byteCount: Double(size), durationSeconds: Double(durationMS) / 1000) }
        try check()
    }
    static let minimumBitrate: Double = 96_000
    @MainActor func check() throws { try Task.checkCancellation(); try validate() }
}

/// No remote URL/header enters Track. Lyrics remain bounded display text only.
struct CodaSourceSupplement {
    let identity: String
    let lease: CodaSourceLease
    let lyric: String?
    let artworkData: Data?
    static func validatedArtwork(_ data: Data) throws -> Data {
        guard !data.isEmpty, data.count <= 2 * 1024 * 1024,
              let image = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(image) == 1,
              let type = CGImageSourceGetType(image) as String?, ["public.png", "public.jpeg"].contains(type),
              let info = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 4096, height <= 4096,
              width * height <= 16_777_216 else { throw CodaDeviceMediaError.unsafeMetadata }
        return data
    }
    static func lyricText(_ raw: String) throws -> String? {
        guard raw.utf8.count <= 256 * 1024 else { throw CodaDeviceMediaError.unsafeMetadata }
        let value = try JSONSerialization.jsonObject(with: Data(raw.utf8), options: [.fragmentsAllowed])
        let text = value as? String ?? (value as? [String: Any])?["lyric"] as? String
        guard let text else { return nil }
        guard text.utf8.count <= 128 * 1024, text.split(separator: "\n", omittingEmptySubsequences: false).count <= 5000,
              !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\r" && $0 != "\t" }),
              !text.lowercased().contains("://"), !text.contains("\u{0000}") else { throw CodaDeviceMediaError.unsafeMetadata }
        return text
    }
}
