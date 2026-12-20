import AppKit
import SwiftUI

// Every request stays in this process. A nil reply lets the test cancel a
// request after it starts, without guessing how fast the network would be.
private final class GameReply: URLProtocol {
    private static let lock = NSLock()
    private static var planned: (CGSize, String?)?
    private static var held: GameReply?
    static var waiting: Bool { lock.withLock { held != nil } }

    static func expect(_ size: CGSize, answer: String?) {
        lock.withLock {
            precondition(planned == nil && held == nil)
            planned = (size, answer)
        }
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let (size, answer) = Self.lock.withLock {
            guard let planned = Self.planned else { preconditionFailure("Unexpected game request") }
            Self.planned = nil
            if planned.1 == nil { Self.held = self }
            return planned
        }
        precondition(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        precondition(request.httpMethod == "POST" && request.value(forHTTPHeaderField: "x-api-key") == "offline")
        // Inspect the actual encoded request, not just the local crop.
        typealias Object = [String: Any]
        let body = try! JSONSerialization.jsonObject(with: requestData()) as! Object
        let message = (body["messages"] as! [Object])[0]
        let parts = message["content"] as! [Object]
        let source = parts[0]["source"] as! Object
        precondition(parts.count == 2 && source["media_type"] as? String == "image/png")
        let data = Data(base64Encoded: source["data"] as! String)!
        let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil)!
        precondition(CGSize(width: image.width, height: image.height) == size)
        guard let answer else { return }
        let reply: Object = ["stop_reason": "end_turn", "content": [["type": "text", "text": answer]]]
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {
        Self.lock.withLock { if Self.held === self { Self.held = nil } }
    }
    private func requestData() -> Data {
        if let body = request.httpBody { return body }
        let stream = request.httpBodyStream!
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = stream.read(&buffer, maxLength: buffer.count)
            precondition(n >= 0)
            if n == 0 { return data }
            data.append(contentsOf: buffer.prefix(n))
        }
    }
}

@MainActor private final class SilentVoices: StudioAudioDevice {
    var playbackPosition: Double? { nil }
    var playbackDuration: Double? { nil }
    var spoken: [String] = []
    func say(_ text: String, locale: String, voice: String, rate: Double, volume: Double, finished: @escaping () -> Void) {
        spoken.append(text)
        finished()
    }
    func play(_ data: Data, rate: Double, volume: Double, finished: @escaping () -> Void) { preconditionFailure() }
    func requestInput() async -> Bool { preconditionFailure() }
    func startRecording() { preconditionFailure() }
    func startRecording(onPCM: @escaping (Data) -> Void) { preconditionFailure() }
    func recording() -> Data { preconditionFailure() }
    func stop() {}
}

private func image(_ shade: UInt8, width: Int = 256, height: Int = 192) -> CGImage {
    let pixels = Data(repeating: shade, count: width * height)
    return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: CGDataProvider(data: pixels as CFData)!,
                   decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

@main @MainActor
struct GameChecks {
    private static func until(line: UInt = #line, _ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(8)
        while !ready() && .now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        precondition(ready(), "Timed out waiting for game", line: line)
    }

    static func main() async throws {
        let id = "studio.game.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: id)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GameReply.self]
        let offline = URLSession(configuration: config)
        let audio = SilentVoices()
        let session = StudioSession(defaults: defaults, audio: audio, credential: { _ in "offline" })
        defer {
            session.closeGame()
            offline.invalidateAndCancel()
            defaults.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: folder)
        }
        try await crops()
        try await StudioProviders.$session.withValue(offline) {
            try await profiles(session, audio, folder)
            try await follow(session)
        }
        precondition(!session.playing && !session.listening && !GameReply.waiting)
        print("Passed seven game profiles, crop limits, voices, scoring, dialogue changes, checkpoints and cancellation.")
    }

    private static func crops() async throws {
        let frame = image(80)
        let window = StudioGameWindow()
        window.close()
        do { _ = try await window.nextFrame(); preconditionFailure("Captured without a window") } catch {}
        let corners = CGRect(x: 0.126, y: 0.751, width: 0.75, height: 0.249)
        let bounds = try StudioGameWindow.pixelArea(frame, region: corners)
        precondition(bounds == CGRect(x: 33, y: 145, width: 191, height: 47))
        let invalid: [CGRect] = [
            .null, .zero, .infinite, CGRect(x: 0, y: 0, width: 1, height: 1),
            CGRect(x: -0.01, y: 0, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0, width: 0.51, height: 0.5),
            CGRect(x: 0, y: 0.5, width: 0.5, height: 0.51), CGRect(x: 0, y: 0.5, width: 0.5, height: -0.1),
            CGRect(x: CGFloat.nan, y: 0.5, width: 0.2, height: 0.2), CGRect(x: 0, y: 0, width: 0.01, height: 0.5)
        ]
        for region in invalid {
            do { _ = try StudioGameWindow.crop(frame, region: region); preconditionFailure("Accepted \(region)") } catch {}
        }
        do {
            _ = try StudioGameWindow.crop(image(0, width: 2100, height: 2200),
                                          region: CGRect(x: 0, y: 0, width: 1, height: 0.95))
            preconditionFailure("Accepted an oversized image")
        } catch {}
    }

    private static func profiles(_ session: StudioSession, _ audio: SilentVoices, _ folder: URL) async throws {
        let profiles: [(StudioGameProfile, String, String, String, String)] = [
            (.black, "IRBJ", "nds", "ja", "en"), (.silver, "IPGE", "nds", "en", "ko"),
            (.white, "IRAJ", "nds", "ja", "en"), (.platinum, "CPUJ", "nds", "ja", "en"),
            (.fire, "BPRE", "gba", "en", "it"), (.emerald, "BPEE", "gba", "en", "es"),
            (.sky, "C2SE", "nds", "en", "es")
        ]
        // Only the four-byte identifier is populated. These files contain no game data.
        func file(_ code: String, _ ext: String) throws -> URL {
            let url = folder.appendingPathComponent("sample.\(ext)")
            let padding = Data(count: ext == "gba" ? 0xac : 12)
            try (padding + Data(code.utf8)).write(to: url)
            return url
        }
        let frame = image(80)
        session.openGame(sample: { frame })
        let game = session.game!
        for (profile, code, ext, source, target) in profiles {
            game.identify(try file(code, ext))
            precondition(game.profile == profile && game.source == source && game.target == target)
            precondition(game.profile.dualScreen == (ext == "nds") && game.original == (source == "ja"))
            precondition(game.region == profile.region && !game.configured && !game.active)
            if let alternate = profile.alternateRegion {
                game.resetRegion(alternate: true)
                precondition(game.region == alternate)
                _ = try StudioGameWindow.crop(frame, region: alternate)
                game.resetRegion()
            }
            let sample = StudioSample.all[2]
            let original = sample.line(source), translation = sample.line(target)
            let reply: [String: Any] = ["original": original, "translation": translation, "speaker": "Scout",
                                        "battle": false, "names": []]
            let data = try JSONSerialization.data(withJSONObject: reply)
            let size = try StudioGameWindow.pixelArea(frame, region: game.region).size
            GameReply.expect(size, answer: String(decoding: data, as: UTF8.self))
            audio.spoken = []
            game.start(continuous: false)
            try await until { !game.reading && !session.playing }
            precondition(!game.active && game.configured && session.errorMessage.isEmpty)
            precondition(audio.spoken == [original, translation])
            precondition(session.current?.speaker == "Scout" && session.practiceLanguage == (source == "ja" ? source : target))
            session.check(source == "ja" ? original : translation)
            precondition(session.passed && session.match?.percent == 100)
        }
        precondition(session.requestCount == profiles.count)
        for (code, ext) in [("XX99", "nds"), ("IR", "nds"), ("BPRE", "nds"), ("CPUJ", "gba"), ("CPU!", "nds")] {
            let found = try StudioGameProfile.identify(file(code, ext))
            precondition(found == nil)
        }
        game.manual("My line", translation: "Mi frase")
        precondition(session.current?.translation == "Mi frase" && session.requestCount == profiles.count && !session.playing)
        session.closeGame()
    }

    private static func follow(_ session: StudioSession) async throws {
        var preferences = session.preferences
        preferences.settle = 0
        preferences.checkpointInterval = 2
        preferences.skipBattles = true
        session.apply(preferences)
        let previous = session.current
        var frame = image(0)
        var samples = 0
        session.openGame(sample: { samples += 1; return frame })
        let game = session.game!
        game.select(.emerald)
        game.aloud = false
        let size = try StudioGameWindow.pixelArea(frame, region: game.region).size
        GameReply.expect(size, answer: #"{"original":"Look!","translation":"¡Mira!","speaker":"","names":[],"battle":false}"#)
        game.start(continuous: true)
        try await until { session.current?.original == "Look!" }
        let requests = session.requestCount, first = samples
        // Stay on the same image beyond the automatic reader's one-second cooldown.
        try await until { samples >= first + 9 }
        precondition(session.requestCount == requests && game.active && !session.checkpoint)
        GameReply.expect(size, answer: #"{"original":"Go!","translation":"¡Vamos!","speaker":"","names":[],"battle":true}"#)
        frame = image(100)
        try await until { game.status == "Skipping battle text" }
        precondition(game.active && !session.checkpoint && session.current == nil)
        GameReply.expect(size, answer: #"{"original":"Here.","translation":"Aquí.","speaker":"","names":[],"battle":false}"#)
        frame = image(200)
        try await until { session.checkpoint }
        precondition(!game.active && !game.reading && session.current?.translation == "Aquí.")
        session.check("Aquí.")
        precondition(session.passed)
        session.continuePlaying()
        precondition(game.active && !session.checkpoint)
        GameReply.expect(size, answer: nil)
        frame = image(60)
        try await until { GameReply.waiting }
        game.stop()
        try await until { !GameReply.waiting }
        precondition(!game.active && !game.reading && session.current?.translation == "Aquí.")
        GameReply.expect(size, answer: nil)
        game.start(continuous: false)
        try await until { GameReply.waiting }
        session.closeGame()
        try await until { !GameReply.waiting }
        precondition(session.game == nil && game.frame == nil && !game.reading && !game.active)
        precondition(session.current == previous && session.errorMessage.isEmpty)
    }
}
