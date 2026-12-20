import AVFoundation
import Foundation

@MainActor protocol StudioAudioDevice: AnyObject {
    var inputLabel: String? { get }
    var playbackPosition: Double? { get }
    var playbackDuration: Double? { get }
    var playbackRange: Range<Int>? { get }
    func say(_ text: String, locale: String, voice: String, rate: Double, volume: Double, finished: @escaping () -> Void) throws
    func play(_ data: Data, rate: Double, volume: Double, finished: @escaping () -> Void) throws
    func requestInput() async -> Bool
    func startRecording() throws
    func startRecording(onPCM: @escaping (Data) -> Void) throws
    func onInputFailure(_ handler: @escaping (String) -> Void)
    func recording() throws -> Data
    func stop()
}

extension StudioAudioDevice {
    var inputLabel: String? { nil }
    var playbackRange: Range<Int>? { nil }
    func onInputFailure(_ handler: @escaping (String) -> Void) {}
}

@MainActor
final class StudioAudio: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate, StudioAudioDevice {
    func requestInput() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }
    private let speaker = AVSpeechSynthesizer()
    private var utterance: AVSpeechUtterance?
    private var player: AVAudioPlayer?
    var playbackPosition: Double? { player?.currentTime }
    var playbackDuration: Double? { player?.duration }
    private(set) var playbackRange: Range<Int>?
    private var recorder: AVAudioRecorder?
    private var input: StudioAudioInput?
    private var completion: (() -> Void)?

    override init() {
        super.init()
        speaker.delegate = self
    }

    static func voices(for locale: String) -> [AVSpeechSynthesisVoice] {
        let tag = locale.lowercased()
        let family = tag.split(separator: "-").first
        return AVSpeechSynthesisVoice.speechVoices().filter {
            let candidate = $0.language.lowercased().replacingOccurrences(of: "_", with: "-")
            return candidate.split(separator: "-").first == family
        }.sorted { left, right in
            let lhs = left.language.lowercased() == tag
            let rhs = right.language.lowercased() == tag
            return lhs != rhs ? lhs : left.name < right.name
        }
    }

    func say(_ text: String, locale: String, voice: String, rate: Double, volume: Double,
             finished: @escaping () -> Void) throws {
        stop()
        let available = Self.voices(for: locale)
        let selected = voice.isEmpty ? available.first : available.first { $0.identifier == voice }
        guard let selected else {
            throw StudioIssue("Choose another voice in Settings or install one in System Settings → Accessibility → Spoken Content.")
        }
        let speech = AVSpeechUtterance(string: text)
        speech.voice = selected
        speech.rate = Float(rate) * AVSpeechUtteranceDefaultSpeechRate
        speech.volume = Float(volume)
        completion = finished
        utterance = speech
        speaker.speak(speech)
    }

    func play(_ data: Data, rate: Double, volume: Double, finished: @escaping () -> Void) throws {
        stop()
        let next = try AVAudioPlayer(data: data)
        next.delegate = self
        next.enableRate = true
        next.rate = Float(rate)
        next.volume = Float(volume)
        guard next.play() else { throw StudioIssue("Playback failed. Check your Mac’s sound output.") }
        player = next
        completion = finished
    }

    // AVSpeech reports UTF-16 offsets. The reader indexes Swift characters.
    static func characterRange(_ range: NSRange, in text: String) -> Range<Int>? {
        guard let span = Range(range, in: text), !span.isEmpty else { return nil }
        let start = text.distance(from: text.startIndex, to: span.lowerBound)
        let end = text.distance(from: text.startIndex, to: span.upperBound)
        return start..<end
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
                                       utterance speech: AVSpeechUtterance) {
        let id = ObjectIdentifier(speech)
        Task { @MainActor [weak self] in
            guard let self, let current = self.utterance, ObjectIdentifier(current) == id else { return }
            self.playbackRange = Self.characterRange(range, in: current.speechString)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish speech: AVSpeechUtterance) {
        let id = ObjectIdentifier(speech)
        Task { @MainActor [weak self] in
            guard let self, let current = self.utterance, ObjectIdentifier(current) == id else { return }
            self.utterance = nil
            self.playbackRange = nil
            self.finish()
        }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == id else { return }
            self.player = nil
            self.finish()
        }
    }
    private func finish() {
        let callback = completion
        completion = nil
        callback?()
    }

    func startRecording(onPCM: @escaping (Data) -> Void) throws {
        stop()
        input = try StudioAudioInput.start(onPCM: onPCM)
    }

    func onInputFailure(_ handler: @escaping (String) -> Void) {
        input?.onFailure = handler
    }

    func startRecording() throws {
        stop()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sinnoh-\(UUID().uuidString).wav")
        let config: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false
        ]
        do {
            let next = try AVAudioRecorder(url: url, settings: config)
            guard next.record(forDuration: 55) else {
                throw StudioIssue("No sound input. Check System Settings → Sound → Input.")
            }
            recorder = next
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    func recording() throws -> Data {
        if let input {
            defer { if self.input === input { self.input = nil } }
            return try input.recording()
        }
        guard let mic = recorder else { throw StudioIssue("Start recording first.") }
        mic.stop()
        recorder = nil
        defer { try? FileManager.default.removeItem(at: mic.url) }
        let data = try Data(contentsOf: mic.url)
        guard data.count > 4800 else { throw StudioIssue("That was too short. Try saying the line again.") }
        return data
    }

    func stop() {
        input?.cancel()
        input = nil
        completion = nil
        utterance = nil
        playbackRange = nil
        speaker.stopSpeaking(at: .immediate)
        player?.stop()
        player = nil
        if let recorder {
            recorder.stop()
            try? FileManager.default.removeItem(at: recorder.url)
            self.recorder = nil
        }
    }
}
