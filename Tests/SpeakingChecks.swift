import Foundation
import AVFoundation
import SwiftUI

// Capture all traffic locally. A nil transcript holds the request until the
// session cancels it, without racing a timer against the network stack.
private final class Transcript: URLProtocol {
    private static let lock = NSLock()
    private static var replies: [String?] = []
    private static var held: Transcript?
    private static var stops = 0
    static var waiting: Bool { lock.withLock { held != nil } }
    static var cancellations: Int { lock.withLock { stops } }
    static func plan(_ reply: String?) {
        lock.withLock {
            precondition(held == nil && replies.isEmpty)
            replies.append(reply)
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        precondition(request.url?.absoluteString == "https://api.elevenlabs.io/v1/speech-to-text")
        precondition(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "xi-api-key") == "offline-check")
        let reply = Self.lock.withLock { () -> String? in
            let result = Self.replies.removeFirst()
            if result == nil { Self.held = self }
            return result
        }
        guard let reply else { return }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: ["text": reply]))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {
        Self.lock.withLock {
            if Self.held === self { Self.held = nil; Self.stops += 1 }
        }
    }
}

private final class LiveReplies: StudioScribeWire {
    private let events = AsyncStream.makeStream(of: Data.self)
    private var queue: AsyncStream<Data>.Iterator
    private(set) var committed = false

    init() { queue = events.stream.makeAsyncIterator() }
    func receive() async throws -> Data {
        guard let message = await queue.next() else { throw CancellationError() }
        return message
    }
    @MainActor func send(_ message: String) async throws {
        let packet = try JSONSerialization.jsonObject(with: Data(message.utf8)) as! [String: Any]
        committed = packet["commit"] as! Bool
    }
    func event(_ type: String, _ text: String = "") {
        events.continuation.yield(try! JSONSerialization.data(withJSONObject: ["message_type": type, "text": text]))
    }
    func close() { events.continuation.finish() }
}

@MainActor private final class SilentAudio: StudioAudioDevice {
    enum Sound: Equatable {
        case example(String, String, Double, Double)
        case recording(Data)
    }
    var playbackPosition: Double? { nil }
    var playbackDuration: Double? { nil }
    private(set) var sound: Sound?
    private(set) var takes: [Data] = []
    private var completion: (() -> Void)?
    private var recordingNow = false
    var packet: ((Data) -> Void)?
    var interrupt: ((String) -> Void)?

    func say(_ text: String, locale: String, voice: String, rate: Double, volume: Double, finished: @escaping () -> Void) {
        precondition(sound == nil && !recordingNow)
        sound = .example(text, locale, rate, volume)
        completion = finished
    }
    func play(_ data: Data, rate: Double, volume: Double, finished: @escaping () -> Void) {
        precondition(sound == nil && !recordingNow && rate == 1 && volume == 1)
        sound = .recording(data)
        completion = finished
    }
    func finish() {
        let done = completion!
        stop()
        done()
    }
    func requestInput() async -> Bool { true }
    func startRecording() {
        precondition(sound == nil && !recordingNow)
        recordingNow = true
    }
    func startRecording(onPCM: @escaping (Data) -> Void) {
        startRecording()
        packet = onPCM
    }
    func onInputFailure(_ handler: @escaping (String) -> Void) { interrupt = handler }
    func recording() -> Data {
        precondition(recordingNow)
        recordingNow = false
        // A mono WAV with a different sample value for each take.
        let wav = Data("RIFF".utf8) + Data([40, 0, 0, 0]) + Data("WAVEfmt ".utf8)
            + Data([16,0,0,0, 1,0,1,0, 128,62,0,0, 0,125,0,0, 2,0,16,0])
            + Data("data".utf8) + Data([4,0,0,0, UInt8(takes.count),0,0,0])
        takes.append(wav)
        return wav
    }
    func stop() {
        completion = nil
        packet = nil
        interrupt = nil
        sound = nil
        recordingNow = false
    }
}

@main @MainActor
struct SpeakingChecks {
    private static func until(_ event: String, _ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw StudioIssue("Timed out waiting for " + event) }
            try await Task.sleep(for: .milliseconds(8))
        }
    }

    private static func playback(_ session: StudioSession, _ audio: SilentAudio) async throws {
        var settings = session.preferences
        let cases: [(StudioOrder, [String])] = [
            (.practice, ["sv"]), (.original, ["en"]), (.practiceFirst, ["sv", "en"]),
            (.originalFirst, ["en", "sv"]), (.echoPractice, ["sv", "en", "sv"]), (.echoOriginal, ["en", "sv", "en"])
        ]
        for (order, languages) in cases {
            settings.playbackOrder = order
            settings.repeatSpeed = order == .echoOriginal ? nil : 0.65
            session.apply(settings)
            precondition(session.order == languages)
            session.play()
            for (i, id) in languages.enumerated() {
                try await until("example \(i+1) in \(order)") { audio.sound != nil }
                let voice = settings.voice(id)
                let rate = i == 2 ? settings.repeatSpeed ?? voice.speed : voice.speed
                precondition(audio.sound == .example(session.current!.text(for: id), StudioLanguage.named(id).locale, rate, voice.volume))
                precondition(session.speakingLanguage == id && session.stage == i + 1 && session.playing)
                audio.finish()
            }
            precondition(!session.playing && session.stage == 0 && session.speakingLanguage == nil)
        }
        for original in [true, false] {
            settings.practiceOriginal = original
            session.apply(settings)
            let id = original ? "en" : "sv"
            precondition(session.practiceLanguage == id)
            session.play(slowly: true)
            try await until("slower example") { audio.sound != nil }
            let voice = settings.voice(id)
            precondition(audio.sound == .example(session.current!.text(for: id), StudioLanguage.named(id).locale,
                                                 voice.speed * 0.75, voice.volume))
            audio.finish()
        }
    }

    private static func speaking(_ session: StudioSession, _ audio: SilentAudio) async throws {
        let line = StudioLine(original: "We will take the train tomorrow.", translation: "Vi tar tåget i morgon.",
                              source: "en", target: "sv", speaker: "Guide", names: [])
        session.review(line)
        func submit(_ transcript: String?) async throws {
            Transcript.plan(transcript)
            let hadTake = session.hasTake
            session.beginRecording()
            try await until("recording") { session.listening }
            precondition(!session.passed && session.hasTake == hadTake)
            session.finishRecording()
            precondition(!session.listening && session.transcribing && !session.passed && session.hasTake == hadTake)
            guard let transcript else {
                try await until("delayed recognition") { Transcript.waiting }
                return
            }
            try await until("final transcript") { !session.transcribing }
            precondition(session.answer == transcript && session.errorMessage.isEmpty && session.hasTake)
        }

        try await submit("Hunden sover.")
        precondition(!session.passed && session.match?.percent == 0)
        session.playTake()
        precondition(session.playingTake && audio.sound == .recording(audio.takes[0]))
        audio.finish()
        precondition(!session.playing && !session.playingTake && session.hasTake)

        try await submit("Vi tar tåget")
        precondition(!session.passed && session.match?.percent == 60)
        session.playTake(compare: true)
        try await until("comparison example") { audio.sound != nil }
        let voice = session.preferences.voice("sv")
        precondition(audio.sound == .example(line.translation, StudioLanguage.named("sv").locale, voice.speed, voice.volume))
        precondition(!session.playingTake && session.playing)
        audio.finish()
        try await until("comparison recording") { session.playingTake }
        precondition(audio.sound == .recording(audio.takes[1]))
        audio.finish()
        precondition(!session.playing && session.hasTake && session.match?.percent == 60)

        try await submit("Vi tar tåget")
        precondition(!session.passed && session.match?.percent == 60)
        try await submit(nil)
        session.stopAudio()
        try await until("canceled recognition") { Transcript.cancellations == 1 }
        precondition(!session.passed && !session.transcribing && session.answer == "Vi tar tåget" && session.match?.percent == 60)
        session.playTake()
        precondition(audio.sound == .recording(audio.takes[2]))
        audio.finish()
        try await submit("i morgon")
        precondition(session.passed && session.match?.percent == 100)
        session.playTake()
        precondition(audio.sound == .recording(audio.takes.last!))
        audio.finish()
        session.beginRecording()
        try await until("another attempt") { session.listening }
        precondition(!session.passed && session.hasTake)
        session.stopAudio()
        precondition(session.passed && session.hasTake && !session.listening)
        try await submit(nil)
        session.changeTurn(1)
        try await until("cancellation on new line") { Transcript.cancellations == 2 }
        session.playTake()
        precondition(!session.hasTake && !session.playing && audio.sound == nil)
        precondition(!session.passed && session.match == nil && session.answer.isEmpty)

        // There are ten scored words. Omitting the speaker's name costs nothing.
        session.review(StudioLine(original: "Liv, take the train to the old station with us tomorrow.",
                                  translation: "Liv, ta tåget till den gamla stationen med oss i morgon.",
                                  source: "en", target: "sv", speaker: "Guide", names: ["Liv"]))
        var settings = session.preferences
        settings.practiceOriginal = true
        session.apply(settings)
        try await submit("Take the train to the old station with")
        precondition(!session.passed && session.match?.percent == 80)
        try await submit("us")
        precondition(session.passed && session.match?.percent == 90)
        settings.practiceOriginal = false
        session.apply(settings)
        precondition(!session.hasTake && !session.passed && session.match == nil)
    }

    private static func live(_ session: StudioSession, _ audio: SilentAudio) async throws {
        let feed = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: feed) }
        var settings = session.preferences
        settings.checkpointInterval = 2
        settings.skipBattles = false // Render the battle line to prove it never counts.
        settings.settle = 0
        settings.playbackOrder = .practice
        session.apply(settings)
        session.changePage(.live)
        session.chooseFeed(feed)
        session.follow()

        func show(_ text: String, _ translation: String, battle: Bool = false) async throws {
            let row: [String: Any] = ["version": 1, "id": UUID().uuidString, "game": "Harbor.nds", "text": text,
                                      "battle": battle, "translations": ["sv": translation]]
            try JSONSerialization.data(withJSONObject: row).write(to: feed, options: .atomic)
            try await until(text) { session.current?.original == text && !session.translating }
        }
        try await show("Look!", "Titta!")
        precondition(session.following && !session.checkpoint)
        try await show("A battle!", "En strid!", battle: true)
        precondition(session.following && !session.checkpoint)
        try await show("Where is the train?", "Var är tåget?")
        precondition(!session.following && session.checkpoint && session.practiceText == "Var är tåget?")
        session.continuePlaying()
        try await until("resuming on the same line") { session.current?.original == "Where is the train?" }
        try await show("There it is!", "Där är det!")
        precondition(session.following && !session.checkpoint)
        try await show("Let's go!", "Nu går vi!")
        precondition(!session.following && session.checkpoint)
        settings.checkpointInterval = 1
        settings.autoPlay = true
        session.apply(settings)
        session.follow()
        try await until("automatic example") { audio.sound != nil }
        precondition(session.playing && !session.checkpoint)
        audio.finish()
        precondition(session.checkpoint && !session.following)
    }

    private static func timingAndInput() throws {
        let s = "🍞が bridge"
        let range = (s as NSString).range(of: "bridge")
        precondition(StudioAudio.characterRange(range, in: s) == 3..<9)
        let starts = [0.15, 0.21, 0.3, 0.8, 0.91, 1, 1.1, 1.2, 1.3]
        func active(_ t: Double, system: Range<Int>? = nil) -> Range<Int>? {
            StudioSpokenRange.resolve(s, language: "en", system: system, starts: starts, seconds: t, fraction: 0.8)
        }
        precondition(active(0) == nil && active(0.4) == 0..<2 && active(1.25) == 3..<9)
        precondition(active(0.4, system: 3..<9) == 3..<9)
        precondition(StudioSpokenRange.resolve("見て", language: "ja", system: nil, starts: [0.1, 0.2],
                                               seconds: 0.2, fraction: 0.1) == 1..<2)

        // No device: convert generated two-channel buffers into the exact
        // bytes sent live and the local WAV used for replay.
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        input.frameLength = 1024
        for i in 0..<1024 {
            input.floatChannelData![0][i] = 0.25
            input.floatChannelData![1][i] = 0.25
        }
        let stream = try StudioPCMStream(format: format)
        var live = Data()
        let capture = StudioAudioInput(stream: stream) { live.append($0) }
        for _ in 0..<24 where stream.append(input) { capture.deliver() }
        precondition(live.count >= 3 * StudioPCMStream.chunkBytes)
        let wav = try capture.recording()
        precondition(wav.dropFirst(44) == live && live.contains(where: { $0 != 0 }))
        precondition(!stream.append(input))
    }

    private static func realtime(_ session: StudioSession, _ audio: SilentAudio) async throws {
        var settings = session.preferences
        settings.liveWords = true
        settings.practiceOriginal = false
        session.apply(settings)
        let target = "Mia, espera aquí."
        session.review(StudioLine(original: "Mia, wait here.", translation: target, source: "en",
                                  target: "es", speaker: "", names: ["Mia"]))
        func begin() async throws -> LiveReplies {
            let channel = LiveReplies()
            StudioRealtime.$wireFactory.withValue({ request in
                precondition(request.url!.query!.contains("language_code=es"))
                return channel
            }) { session.beginRecording() }
            try await until("live microphone") { session.listening }
            channel.event("session_started")
            audio.packet!(Data(repeating: 12, count: 3840))
            precondition(session.micLevel > 0)
            return channel
        }
        let first = try await begin()
        first.event("partial_transcript", target)
        try await until("live green words") { session.match?.percent == 100 }
        precondition(!session.passed && !session.hasTake)
        let colored = session.reading(AttributedString(target), language: "es", dark: true)
        let other = session.reading(AttributedString("Mia, wait here."), language: "en", dark: true)
        let green = Color(red: 0.24, green: 0.92, blue: 0.51)
        precondition(colored[colored.range(of: "espera")!].foregroundColor == green)
        precondition(other[other.range(of: "Mia")!].foregroundColor == green)
        first.event("partial_transcript", "")
        try await until("withdrawn words") { session.match == nil && session.answer.isEmpty }
        try await Task.sleep(for: .milliseconds(780))
        precondition(session.listening && !first.committed)
        session.finishRecording()
        try await until("manual finish") { first.committed }
        first.event("committed_transcript", "Espera.")
        try await until("partial credit") { session.match?.percent == 50 && !session.transcribing }
        let failed = try await begin()
        audio.interrupt!("Input changed")
        failed.event("committed_transcript", target)
        precondition(!session.listening && session.match?.percent == 50 && session.errorMessage == "Input changed")
        let final = try await begin()
        final.event("partial_transcript", "aquí")
        try await until("automatic finish") { final.committed }
        precondition(session.transcribing && !session.passed)
        final.event("committed_transcript", "Aquí.")
        try await until("confirmed pass") { session.passed && session.match?.percent == 100 }
    }

    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Transcript.self]
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        let service = URLSession(configuration: config)
        defer { service.invalidateAndCancel() }
        let suite = "studio.speaking." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = StudioPreferences()
        settings.target = "sv"
        settings.voices["sv"] = StudioVoice(speed: 0.95, volume: 0.65)
        settings.voices["en"] = StudioVoice(speed: 1.25, volume: 0.45)
        settings.recognition = .elevenlabs
        settings.liveWords = false
        settings.prepareNext = false
        let audio = SilentAudio()
        let session = StudioSession(defaults: defaults, initial: settings, audio: audio) { service in
            precondition(service == .elevenlabs)
            return "offline-check"
        }
        defer { session.pause() }
        try await StudioProviders.$session.withValue(service) {
            try await playback(session, audio)
            try await speaking(session, audio)
            try await live(session, audio)
            try timingAndInput()
            try await realtime(session, audio)
        }
        print("Passed offline playback, speaking attempts, cancellation and checkpoint checks.")
    }
}
