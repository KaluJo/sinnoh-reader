import Foundation

private typealias Object = [String: Any]
private let game = "Harbor.nds"
private let first = "Siehst du das Boot?"
private let second = "Es ist schon da."
private let other = "Gehen wir zum Bahnhof."
private let testKey = "offline-check"

private struct Call: Equatable {
    let text: String
    let previous: String?
    let aligned: Bool
    init(_ text: String, after previous: String? = nil, aligned: Bool = true) {
        self.text = text
        self.previous = previous
        self.aligned = aligned
    }
}

// Intercept every host. A delayed reply can be canceled or adopted by the live
// line. Voice requests always remain pending, so the player never gets audio.
private final class Stub: URLProtocol {
    enum Action { case respond, delay, fail, privateReply }
    private static let lock = NSLock()
    private static var plan: [String: Action] = [:]
    private static var log: [Call] = []
    private static var pending: [String: Stub] = [:]
    private static var stopped: [String] = []
    static var calls: [Call] { lock.withLock { log } }
    static var canceled: [String] { lock.withLock { stopped } }
    static var waiting: Set<String> { lock.withLock { Set(pending.keys) } }
    static func configure(_ actions: [String: Action]) {
        lock.withLock {
            precondition(pending.isEmpty, "A test left a request running.")
            plan = actions
            log = []
            stopped = []
        }
    }

    private var call: Call!
    static func release(_ text: String) {
        let handler = lock.withLock { pending.removeValue(forKey: text) }
        precondition(handler?.request.url?.path == "/v1/responses")
        handler!.respond()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {
        Self.lock.withLock {
            guard let call, Self.pending[call.text] === self else { return }
            Self.pending.removeValue(forKey: call.text)
            Self.stopped.append(call.text)
        }
    }

    private func body() -> Data {
        if let body = request.httpBody { return body }
        let stream = request.httpBodyStream!
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 2048)
        while true {
            let n = stream.read(&buffer, maxLength: buffer.count)
            precondition(n >= 0)
            if n == 0 { return data }
            data.append(contentsOf: buffer.prefix(n))
        }
    }

    override func startLoading() {
        precondition(request.url?.host == "api.openai.com" && request.httpMethod == "POST")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + testKey)
        let payload = try! JSONSerialization.jsonObject(with: body()) as! Object
        precondition(payload["store"] as? Bool == false)
        let voice = request.url!.path == "/v1/chat/completions"
        if voice {
            let messages = payload["messages"] as! [[String: String]]
            call = Call(messages.last!["content"]!, aligned: false)
        } else {
            precondition(request.url!.path == "/v1/responses")
            let input = payload["input"] as! String
            let instructions = payload["instructions"] as! String
            let pair = try? JSONDecoder().decode([String: String].self, from: Data(input.utf8))
            if let pair {
                precondition(Set(pair.keys) == ["previous", "current"])
                precondition(instructions.contains("previous") && instructions.contains("current"))
            }
            call = Call(pair?["current"] ?? input, after: pair?["previous"], aligned: instructions.contains("originalGroups"))
        }
        let action = Self.lock.withLock { () -> Action in
            Self.log.append(call)
            let action: Action = voice ? .delay : Self.plan.removeValue(forKey: call.text) ?? .respond
            if action == .delay {
                precondition(Self.pending[call.text] == nil, "Duplicate request for an unfinished line.")
                Self.pending[call.text] = self
            }
            return action
        }
        if action != .delay { respond(failed: action == .fail, privateReply: action == .privateReply) }
    }

    private func respond(failed: Bool = false, privateReply: Bool = false) {
        let text = call.text
        let translation = privateReply ? "password: example" : "SV " + text
        let aligned: Object = ["translation": translation, "english": "EN " + text,
                               "originalGroups": [text], "targetGroups": [translation], "englishGroups": ["EN " + text]]
        let raw = try! JSONSerialization.data(withJSONObject: aligned)
        let content = ["type": "output_text", "text": call.aligned ? String(decoding: raw, as: UTF8.self) : translation]
        let message: Object = ["type": "message", "content": [content]]
        let reply: Object = ["status": "completed", "output": [message]]
        let response = HTTPURLResponse(url: request.url!, statusCode: failed ? 503 : 200,
                                       httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply))
        client!.urlProtocolDidFinishLoading(self)
    }
}

private struct Feed {
    let url: URL
    func write(_ text: String, in title: String = game, battle: Bool = false,
               translations: [String: String] = [:]) throws {
        let data: Object = ["version": 1, "id": UUID().uuidString, "game": title, "text": text,
                            "speaker": "Guide", "names": ["Liv"], "battle": battle, "translations": translations]
        try JSONSerialization.data(withJSONObject: data).write(to: url, options: .atomic)
    }
}

@main @MainActor
struct LookAheadChecks {
    private static func until(_ note: String, _ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw StudioIssue("Timed out waiting for " + note) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private static func trial(script: Bool = true, scene: [String] = [first, second], plan: [String: Stub.Action] = [:],
                              configure: (inout StudioPreferences) -> Void = { _ in },
                              check: (StudioSession, Feed) async throws -> Void) async throws {
        Stub.configure(plan)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "studio.lookahead." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = StudioPreferences()
        settings.source = "de"
        settings.target = "sv"
        settings.settle = 0
        settings.translator = .openai
        settings.prepareNext = true
        settings.speech = .openai
        configure(&settings)
        precondition(settings.validated)
        var keyReads: Set<StudioService> = []
        let session = StudioSession(defaults: defaults, initial: settings, credential: { service in
            precondition(keyReads.insert(service).inserted, "Repeated access while following a scene")
            precondition(service == .openai)
            return testKey
        })
        defer { session.pause() }
        session.changePage(.live)
        let feed = Feed(url: root.appendingPathComponent("live.json"))
        session.chooseFeed(feed.url)
        if script {
            let file = root.appendingPathComponent("scenes.json")
            let doc: Object = ["version": 1, "game": game, "scenes": [scene]]
            try JSONSerialization.data(withJSONObject: doc).write(to: file, options: .atomic)
            session.chooseGame(file)
        }
        precondition(!session.following && session.requestCount == 0)
        session.follow()
        try await check(session, feed)
        session.pause()
        try await until("all requests to stop") { Stub.waiting.isEmpty }
        precondition(session.requestCount == Stub.calls.count)
        precondition(!session.listening && !session.playing && !session.transcribing)
    }

    private static func readyAndHit() async throws {
        try await trial { session, feed in
            try feed.write(first)
            try await until("a prepared line") { session.lookAheadStatus == "Next line ready" }
            precondition(Stub.calls == [.init(first), .init(second, after: first)])
            precondition(session.sessionLines.map(\.original) == [first] && session.current?.original == first)
            precondition(session.preparedHits == 0 && session.current?.translation == "SV " + first)
            try feed.write(second)
            try await until("a prepared hit") { session.preparedHits == 1 }
            let line = session.current!
            precondition(line.original == second && line.translation == "SV " + second && line.english == "EN " + second)
            precondition(line.names == ["Liv"] && line.speaker == "Guide")
            precondition(line.phrases == ["de": [second], "sv": ["SV " + second], "en": ["EN " + second]])
            precondition(session.sessionLines.map(\.original) == [first, second] && session.requestCount == 2)
            precondition(session.following && session.errorMessage.isEmpty)
        }
        try await trial(plan: [second: .delay]) { session, feed in
            try feed.write(first)
            try await until("a delayed prediction") { Stub.waiting.contains(second) }
            try feed.write(second, translations: ["en": "Already here."])
            try await until("the live line to take over") { session.current?.original == second && session.translating }
            precondition(session.requestCount == 2 && Stub.canceled.isEmpty)
            Stub.release(second)
            try await until("the adopted result") { session.sessionLines.count == 2 }
            precondition(session.current?.translation == "SV " + second && session.current?.english == "Already here.")
            precondition(session.current?.phrases?["en"] == nil && session.requestCount == 2)
        }
    }

    private static func changeOfPlan() async throws {
        try await trial(plan: [second: .delay]) { session, feed in
            try feed.write(first)
            try await until("the next request to start") { Stub.waiting.contains(second) }
            try feed.write(other)
            try await until("a different line to replace the prediction") {
                Stub.canceled == [second] && session.sessionLines.count == 2
            }
            precondition(Stub.calls == [.init(first), .init(second, after: first), .init(other, after: first)])
            precondition(session.current?.original == other && session.preparedHits == 0)
            precondition(session.following && session.errorMessage.isEmpty)
        }
        try await trial(plan: [second: .delay]) { session, feed in
            try feed.write(first)
            try await until("the pending prediction") { Stub.waiting.contains(second) }
            session.pause()
            try await until("pause to cancel preparation") { Stub.canceled == [second] }
            precondition(!session.following && session.sessionLines.count == 1 && session.errorMessage.isEmpty)
        }
        try await trial(plan: [second: .fail]) { session, feed in
            try feed.write(first)
            try await until("a failed background request") { session.lookAheadStatus == "Waiting for live dialogue" }
            precondition(session.following && session.errorMessage.isEmpty && session.current?.original == first)
            try feed.write(second)
            try await until("a foreground retry") { session.sessionLines.count == 2 }
            precondition(Stub.calls == [.init(first), .init(second, after: first), .init(second, after: first)])
            precondition(session.current?.translation == "SV " + second && session.preparedHits == 0)
        }
    }

    private static func boundaries() async throws {
        try await trial { session, feed in
            try feed.write(first)
            try await until("the first game's forecast") { session.lookAheadStatus == "Next line ready" }
            try feed.write(second, in: "Railway.nds")
            try await until("a new game's translation") { session.sessionLines.count == 2 }
            try feed.write(first, in: "Railway.nds")
            try await until("a fresh context for this game") { session.sessionLines.count == 3 }
            precondition(Stub.calls == [.init(first), .init(second, after: first), .init(second), .init(first, after: second)])
            precondition(session.preparedHits == 0 && session.lookAheadStatus != "Next line ready")
        }
        try await trial(plan: [second: .delay]) { session, feed in
            try feed.write(first)
            try await until("an unfinished forecast") { Stub.waiting.contains(second) }
            try feed.write(second, battle: true)
            try await until("the battle to interrupt preparation") {
                session.liveStatus == "Skipping battle dialogue" && Stub.canceled == [second]
            }
            precondition(session.requestCount == 2 && session.sessionLines.count == 1)
            try feed.write(other)
            try await until("the first post-battle line") { session.sessionLines.count == 2 }
            precondition(Stub.calls.last == .init(other) && session.preparedHits == 0)
        }
        try await trial(configure: { $0.skipBattles = false }) { session, feed in
            try feed.write(first, battle: true)
            try await until("the visible battle line") { session.sessionLines.count == 1 }
            precondition(Stub.calls == [.init(first, aligned: false)] && session.lookAheadStatus == "Off in battle")
        }
    }

    private static func controls() async throws {
        precondition(StudioPreferences().prepareNext != true)
        for value: Bool? in [nil, false] {
            try await trial(configure: { $0.prepareNext = value }) { session, feed in
                try feed.write(first)
                try await until("a visible line without prediction") { session.sessionLines.count == 1 }
                try feed.write(second)
                try await until("the second visible line") { session.sessionLines.count == 2 }
                precondition(Stub.calls == [.init(first), .init(second)] && session.preparedHits == 0)
            }
        }
        try await trial(configure: { $0.translator = .manual }) { session, feed in
            try feed.write(first)
            try await until("a manual line") { session.sessionLines.count == 1 }
            precondition(session.current?.translation == "" && session.requestCount == 0)
        }
        try await trial { session, feed in
            try feed.write(first, translations: ["sv": "Ser du båten?"])
            try await until("a supplied translation") { session.sessionLines.count == 1 }
            precondition(session.current?.translation == "Ser du båten?" && session.requestCount == 0)
            try feed.write(other)
            try await until("a live line after a supplied translation") { session.sessionLines.count == 2 }
            precondition(Stub.calls == [.init(other)])
            session.changePage(.custom)
            session.draft = first
            session.useDraft()
            try await until("a single custom translation") { session.current?.translation == "SV " + first }
            precondition(!session.following && Stub.calls == [.init(other), .init(first)])
        }
        try await trial { session, feed in
            try feed.write(first)
            try await until("a prepared translation") { session.lookAheadStatus == "Next line ready" }
            try feed.write(second, translations: ["sv": "Den är redan här."])
            try await until("a supplied replacement") { session.sessionLines.count == 2 }
            precondition(session.current?.translation == "Den är redan här." && session.preparedHits == 0)
            precondition(session.requestCount == 2)
        }
        try await trial(configure: { $0.phraseMatches = false }) { session, feed in
            try feed.write(first)
            try await until("a plain translation") { session.lookAheadStatus == "Next line ready" }
            try feed.write(second)
            try await until("a plain hit") { session.preparedHits == 1 }
            precondition(Stub.calls == [.init(first, aligned: false), .init(second, aligned: false)])
            precondition(session.current?.phrases?.isEmpty != false)
        }
    }

    private static func limitsAndReplay() async throws {
        try await trial(configure: { $0.requestLimit = 2 }) { session, feed in
            try feed.write(first)
            try await until("the budget reserve") { session.lookAheadStatus == "Saving requests for live lines" }
            precondition(session.requestCount == 1)
            try feed.write(second)
            try await until("the last available translation") { session.sessionLines.count == 2 }
            try feed.write(other)
            try await until("the request limit") { !session.following && !session.errorMessage.isEmpty }
            precondition(session.requestCount == 2 && session.preparedHits == 0)
        }
        try await trial(script: false) { session, feed in
            try feed.write(first)
            try await until("a new conversation") { session.sessionLines.count == 1 }
            try feed.write(second)
            try await until("a learned continuation") { session.sessionLines.count == 2 }
            try feed.write(other, battle: true)
            try await until("a break in the conversation") { session.liveStatus == "Skipping battle dialogue" }
            try feed.write(first)
            try await until("a repeat forecast") { session.lookAheadStatus == "Next line ready" }
            try feed.write(second)
            try await until("a repeat hit") { session.preparedHits == 1 }
            precondition(session.requestCount == 2 && session.sessionLines.count == 4)
        }
        try await trial(configure: { $0.autoPlay = true }) { session, feed in
            try feed.write(first)
            try await until("two simulated voice requests") { Stub.waiting == ["SV " + first, "SV " + second] }
            try feed.write(second)
            try await until("the second voice to become current") {
                session.preparedHits == 1 && Stub.canceled == ["SV " + first]
            }
            precondition(session.requestCount == 4 && Stub.waiting == ["SV " + second])
            session.pause()
            try await until("the voice requests to stop") { Stub.canceled.count == 2 }
        }
        // This phrase matches the next line exactly. Adopt its pending voice
        // and pause in the same turn, before the playback task can start.
        let longer = first + " " + second
        try await trial(scene: [longer, first], configure: { $0.autoPlay = true }) { session, feed in
            try feed.write(longer)
            let voices: Set<String> = ["SV " + longer, "SV " + first]
            try await until("a prepared phrase") { Stub.waiting == voices }
            session.play(language: "sv", phrase: "SV " + first)
            session.pause()
            try await until("the adopted voice to stop before playback") {
                Stub.waiting.isEmpty && Set(Stub.canceled) == voices
            }
            precondition(session.requestCount == 4)
        }
    }

    private static func inputPrivacy() async throws {
        let privateLine = "api_key: example"
        try await trial(script: false) { session, feed in
            try feed.write(privateLine)
            try await until("a private line to stop following") { !session.following }
            precondition(session.errorMessage == StudioInputPrivacy.warning && Stub.calls.isEmpty)
            precondition(session.current == nil && session.sessionLines.isEmpty)
            try feed.write(other)
            session.follow()
            try await until("the first safe line") { session.sessionLines.count == 1 }
            precondition(Stub.calls == [.init(other)]) // No private context.
        }
        try await trial(plan: [second: .delay]) { session, feed in
            try feed.write(first)
            try await until("preparation in progress") { Stub.waiting.contains(second) }
            try feed.write(privateLine)
            try await until("the private input to cancel preparation") {
                !session.following && Stub.canceled == [second]
            }
            precondition(session.requestCount == 2 && session.sessionLines.count == 1)
        }
        try await trial(configure: { $0.autoPlay = true }) { session, feed in
            try feed.write(first, translations: ["sv": privateLine])
            try await until("a supplied key to be rejected") { !session.following }
            precondition(Stub.calls.isEmpty && session.errorMessage == StudioInputPrivacy.warning)
            session.changePage(.custom)
            for (text, provided) in [(privateLine, ""), (first, privateLine)] {
                session.draft = text
                session.manual = provided
                session.useDraft()
                precondition(session.current == nil && session.errorMessage == StudioInputPrivacy.warning)
            }
            let old = StudioLine(original: first, translation: privateLine, source: "de",
                                 target: "sv", speaker: "", names: [])
            session.review(old)
            session.play(language: "sv", phrase: "example")
            precondition(!session.playing && session.errorMessage == StudioInputPrivacy.warning)
            precondition(Stub.calls.isEmpty && session.requestCount == 0)
        }
        try await trial(plan: [first: .privateReply], configure: { $0.autoPlay = true }) { session, feed in
            try feed.write(first)
            try await until("a private service reply to be rejected") { !session.following }
            precondition(session.errorMessage == StudioInputPrivacy.warning)
            precondition(Stub.calls == [.init(first)] && session.sessionLines.isEmpty)
        }
    }

    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        let service = URLSession(configuration: config)
        defer { service.invalidateAndCancel() }
        try await StudioProviders.$session.withValue(service) {
            try await readyAndHit()
            try await changeOfPlan()
            try await boundaries()
            try await controls()
            try await limitsAndReplay()
            try await inputPrivacy()
        }
        print("Passed offline live look-ahead, context, handoff, cancellation, budget and replay checks.")
    }
}
