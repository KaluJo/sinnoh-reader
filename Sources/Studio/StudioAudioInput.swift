import AVFoundation
import Foundation

// The tap and the final drain can run on different threads. Keep the converter,
// its filter history, and the bytes for this one take under the same lock.
final class StudioPCMStream: @unchecked Sendable {
    static let sampleRate = 16_000
    static let chunkBytes = 3_840 // 120 ms of mono Int16
    private static let limit = 55 * sampleRate * 2
    private let lock = NSLock()
    private let converter: AVAudioConverter
    private var pcm = Data()
    private var sent = 0
    private var closed = false
    private var failure: Error?

    init(format: AVAudioFormat) throws {
        guard format.sampleRate.isFinite, format.sampleRate >= 8_000, format.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(Self.sampleRate),
                                         channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: format, to: output) else {
            throw StudioIssue("Choose another microphone in System Settings → Sound → Input.")
        }
        converter.downmix = format.channelCount > 1
        self.converter = converter
        pcm.reserveCapacity(Self.limit)
    }

    // Consume the tap buffer before AVAudioEngine reuses it. nil flushes the
    // sample-rate converter's final frames when the user finishes speaking.
    private func convert(_ input: AVAudioPCMBuffer?) throws {
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 4096) else {
            throw StudioIssue("Couldn’t prepare the microphone audio. Try again.")
        }
        var source = input
        while pcm.count < Self.limit {
            var error: NSError?
            output.frameLength = 0
            let result = converter.convert(to: output, error: &error) { _, status in
                if let buffer = source {
                    source = nil
                    status.pointee = .haveData
                    return buffer
                }
                status.pointee = input == nil ? .endOfStream : .noDataNow
                return nil
            }
            if let error { throw error }
            guard result != .error, let samples = output.int16ChannelData else {
                throw StudioIssue("Couldn’t read the microphone audio. Try recording again.")
            }
            let count = min(Int(output.frameLength) * 2, Self.limit - pcm.count)
            if count > 0 {
                // macOS is little-endian. Copy only the valid samples, never the buffer capacity.
                pcm.append(UnsafeRawPointer(samples[0]).assumingMemoryBound(to: UInt8.self), count: count)
            }
            if result != .haveData || count == 0 { return }
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return false }
        do {
            guard buffer.format == converter.inputFormat else {
                throw StudioIssue("The microphone changed. Start a new recording.")
            }
            try convert(buffer)
            closed = pcm.count == Self.limit
        } catch {
            closed = true
            failure = error
        }
        return closed || pcm.count - sent >= Self.chunkBytes
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        closed = true
        do { try convert(nil) } catch { failure = error }
    }

    func next() throws -> (data: Data?, ended: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if let failure { throw failure }
        let end = min(sent + Self.chunkBytes, pcm.count)
        guard end > sent, closed || end - sent == Self.chunkBytes else { return (nil, closed) }
        defer { sent = end }
        return (pcm.subdata(in: sent..<end), closed)
    }

    func wav() throws -> Data {
        lock.lock()
        defer { lock.unlock() }
        if let failure { throw failure }
        guard closed, pcm.count > 4800 else {
            throw StudioIssue("That was too short. Try saying the line again.")
        }
        var data = Data("RIFF".utf8)
        func write<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        write(UInt32(pcm.count + 36))
        data.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))
        write(UInt16(1)) // PCM
        write(UInt16(1)) // mono
        write(UInt32(Self.sampleRate))
        write(UInt32(Self.sampleRate * 2))
        write(UInt16(2))
        write(UInt16(16))
        data.append(contentsOf: "data".utf8)
        write(UInt32(pcm.count))
        data.append(pcm)
        return data
    }
}

@MainActor
final class StudioAudioInput {
    private let stream: StudioPCMStream
    private var onPCM: ((Data) -> Void)?
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?
    private var error: Error?
    private var lastBuffer = ContinuousClock.now
    private var watchdog: Task<Void, Never>?
    var onFailure: ((String) -> Void)?

    init(stream: StudioPCMStream, onPCM: @escaping (Data) -> Void) {
        self.stream = stream
        self.onPCM = onPCM
    }

    static func start(onPCM: @escaping (Data) -> Void) throws -> StudioAudioInput {
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        let stream = try StudioPCMStream(format: format)
        let capture = StudioAudioInput(stream: stream, onPCM: onPCM)
        let tap: AVAudioNodeTapBlock = { @Sendable [weak capture] buffer, _ in
            guard stream.append(buffer) else { return }
            DispatchQueue.main.async { [weak capture] in capture?.deliver() }
        }
        node.installTap(onBus: 0, bufferSize: 1024, format: nil, block: tap)
        capture.engine = engine
        do {
            engine.prepare()
            try engine.start()
        } catch {
            capture.cancel()
            throw error
        }
        capture.observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak capture] _ in
            DispatchQueue.main.async { [weak capture] in
                guard let capture, capture.engine != nil else { return }
                capture.fail(StudioIssue("The microphone changed. Start a new recording."))
            }
        }
        // A disconnected device can leave the engine running without sending
        // any buffers. Quiet speech still sends buffers and should not time out.
        capture.watchdog = Task { [weak capture] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let capture, capture.engine != nil else { return }
                if ContinuousClock.now - capture.lastBuffer >= .seconds(3) {
                    capture.fail(StudioIssue("The microphone sent no audio. Check System Settings → Sound → Input."))
                    return
                }
            }
        }
        return capture
    }

    private func fail(_ reason: Error) {
        let notify = onFailure
        error = reason
        cancel()
        notify?(reason.localizedDescription)
    }

    private func detach() {
        onFailure = nil
        watchdog?.cancel()
        watchdog = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        guard let engine else { return }
        self.engine = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    func deliver() {
        do {
            while let onPCM {
                let next = try stream.next()
                if next.ended { detach() }
                guard let data = next.data else { return }
                lastBuffer = .now
                onPCM(data)
            }
        } catch {
            fail(error)
        }
    }

    func recording() throws -> Data {
        detach()
        stream.finish()
        deliver()
        defer { onPCM = nil }
        if let error { throw error }
        guard onPCM != nil else { throw CancellationError() }
        return try stream.wav()
    }

    func cancel() {
        onPCM = nil
        detach()
    }

    deinit {
        watchdog?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
    }
}
