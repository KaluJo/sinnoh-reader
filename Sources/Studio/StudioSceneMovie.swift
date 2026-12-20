import AppKit
import AVFoundation
import Combine
import VideoToolbox

/// Reads frames directly from the player so the scene also works offscreen.
@MainActor
final class StudioSceneMovie: ObservableObject {
    @Published private(set) var frame: NSImage?
    @Published private(set) var seconds: Double = 0
    @Published private(set) var running = false
    private(set) var duration: Double = 0

    var volume: Double {
        get { level }
        set {
            level = newValue.isFinite ? min(1, max(0, newValue)) : 0
            player?.volume = Float(level)
        }
    }

    private var level = 1.0
    private var player: AVPlayer?
    private var output: AVPlayerItemVideoOutput?
    private var stills: AVAssetImageGenerator?
    private var clock: Task<Void, Never>?
    private var revision = 0
    private var seeking = false

    private enum MovieError: String, LocalizedError {
        case invalid = "Choose a local MP4 video."
        case missing = "This file doesn’t contain a playable video."
        var errorDescription: String? { rawValue }
    }

    func load(_ url: URL, muted: Bool = false) async throws {
        close()
        let version = revision
        guard url.isFileURL, (url.host ?? "").isEmpty, url.pathExtension.lowercased() == "mp4" else {
            throw MovieError.invalid
        }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .volumeIsLocalKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, info.volumeIsLocal == true else {
            throw MovieError.invalid
        }
        let file = try FileHandle(forReadingFrom: url)
        let header = try file.read(upToCount: 12)
        try file.close()
        guard header?.dropFirst(4).prefix(4) == Data("ftyp".utf8) else { throw MovieError.invalid }

        let asset = AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue,
            AVURLAssetPreferPreciseDurationAndTimingKey: true
        ])
        let length = try await asset.load(.duration)
        guard length.seconds.isFinite, length.seconds > 0,
              let track = try await asset.loadTracks(withMediaType: .video).first else { throw MovieError.missing }
        let source: AVAsset
        if muted {
            // A silent preview never sends an audio track to the player.
            let video = AVMutableComposition()
            guard let dest = video.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw MovieError.missing }
            try dest.insertTimeRange(try await track.load(.timeRange), of: track, at: .zero)
            source = video
        } else {
            source = asset
        }
        let generator = AVAssetImageGenerator(asset: source)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let first = try await generator.image(at: .zero)
        try Task.checkCancellation()
        guard revision == version else { throw CancellationError() }

        let frames = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        frames.suppressesPlayerRendering = true
        let item = AVPlayerItem(asset: source)
        item.add(frames)
        let next = AVPlayer()
        next.isMuted = muted
        next.volume = Float(level)
        next.actionAtItemEnd = .pause
        next.replaceCurrentItem(with: item)
        duration = length.seconds
        output = frames
        stills = generator
        player = next
        frame = NSImage(cgImage: first.image, size: .zero)
    }

    func seek(_ time: Double) async {
        guard let player, let stills, time.isFinite else { return }
        revision &+= 1
        let version = revision
        seeking = true
        player.pause()
        player.currentItem?.cancelPendingSeeks()
        stills.cancelAllCGImageGeneration()
        let value = max(0, min(duration, time))
        let target = CMTime(seconds: value, preferredTimescale: 60_000)
        let last = CMTime(seconds: min(value, max(0, duration - 0.001)), preferredTimescale: 60_000)
        let finished = await player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        guard revision == version else { return }
        let still = try? await stills.image(at: last)
        guard revision == version else { return }
        seeking = false
        if finished {
            if let still { frame = NSImage(cgImage: still.image, size: .zero) }
            seconds = value
        }
        if running {
            if value >= duration { pause() } else { player.play() }
        }
    }

    func play() {
        guard let player, !running else { return }
        if !seeking && seconds >= duration {
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            seconds = 0
        }
        running = true
        if !seeking { player.play() }
        clock = Task { @MainActor [weak self] in
            while !Task.isCancelled, let self, self.running {
                self.tick()
                try? await Task.sleep(for: .milliseconds(14))
            }
        }
    }

    func pause() {
        player?.pause()
        clock?.cancel()
        clock = nil
        running = false
        tick()
    }

    private func tick() {
        guard let player, !seeking else { return }
        let time = player.currentTime()
        guard time.isNumeric else { return }
        if let output, output.hasNewPixelBuffer(forItemTime: time),
           let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
            var cg: CGImage?
            if VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &cg) == noErr, let cg {
                frame = NSImage(cgImage: cg, size: .zero)
            }
        }
        seconds = min(duration, max(0, time.seconds))
        if running && (seconds >= duration - 0.001 || player.currentItem?.status == .failed) {
            player.pause()
            clock?.cancel()
            clock = nil
            running = false
        }
    }

    func close() {
        revision &+= 1
        clock?.cancel()
        clock = nil
        player?.pause()
        player?.currentItem?.cancelPendingSeeks()
        player?.replaceCurrentItem(with: nil)
        stills?.cancelAllCGImageGeneration()
        player = nil
        output = nil
        stills = nil
        seeking = false
        duration = 0
        seconds = 0
        frame = nil
        running = false
    }

    deinit { clock?.cancel() }
}
