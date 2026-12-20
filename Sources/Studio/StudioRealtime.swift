import Foundation

// One connection per speaking attempt. Tests replace the wire, never the endpoint.
protocol StudioScribeWire: AnyObject {
    func receive() async throws -> Data
    func send(_ message: String) async throws
    func close()
}

private final class ScribeRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private final class ScribeSocket: StudioScribeWire {
    private let session: URLSession
    private let task: URLSessionWebSocketTask

    init(_ request: URLRequest) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 90
        session = URLSession(configuration: config, delegate: ScribeRedirectGuard(), delegateQueue: nil)
        task = session.webSocketTask(with: request)
        task.maximumMessageSize = 128 * 1024
        task.resume()
    }

    func receive() async throws -> Data {
        switch try await task.receive() {
        case .string(let text): return Data(text.utf8)
        case .data(let data): return data
        @unknown default: throw URLError(.cannotParseResponse)
        }
    }

    func send(_ message: String) async throws { try await task.send(.string(message)) }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }
}

@MainActor
final class StudioRealtime {
    @TaskLocal static var wireFactory: (URLRequest) -> StudioScribeWire = { ScribeSocket($0) }
    private enum Phase { case idle, listening, draining, committing, closed }
    private var phase = Phase.idle
    private var key: String
    private let locale: String
    private let model: String
    private let onText: (String, Bool) -> Void
    private let onError: (String) -> Void
    private let connect: (URLRequest) -> StudioScribeWire
    private var wire: StudioScribeWire?
    private var reader: Task<Void, Never>?
    private var writer: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var ready = false
    private var queue = Data()
    private var hasAudio = false
    private var committed = ""
    private var preview = ""
    private static let disconnected = "Lost the connection to ElevenLabs. Try again."
    private static let noSpeech = "I couldn’t hear any words. Check your microphone and try again."

    init(key: String, locale: String, model: String = "scribe_v2_realtime",
         onText: @escaping (String, Bool) -> Void, onError: @escaping (String) -> Void,
         connect: ((URLRequest) -> StudioScribeWire)? = nil) {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.locale = locale
        self.model = model
        self.onText = onText
        self.onError = onError
        self.connect = connect ?? Self.wireFactory
    }

    deinit {
        timer?.cancel()
        reader?.cancel()
        writer?.cancel()
        wire?.close()
    }

    // Restrict hints to supported languages in the Studio catalog. Unknown locales
    // use Scribe's automatic detection. Never send prompt text or expected words.
    private var language: String? {
        let code = String(locale.lowercased().prefix { $0 != "-" && $0 != "_" })
        switch code {
        case "gsw": return "de"
        case "nb": return "no"
        case "en","de","sv","ja","ko","zh","fr","it","es","pt","nl","id","th","vi",
             "ar","tr","hi","pl","da","no","fi","uk","el","ru": return code
        default: return nil
        }
    }

    func start() {
        guard phase == .idle else { return }
        guard !key.isEmpty, key.utf8.count <= 4096, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            return fail("Check your ElevenLabs key in Settings.")
        }
        guard model == "scribe_v2_realtime" || model == "scribe_v3_live" else {
            return fail("Choose a live Scribe model in Settings.")
        }
        var parts = URLComponents()
        parts.scheme = "wss"
        parts.host = "api.elevenlabs.io"
        parts.path = "/v1/speech-to-text/realtime"
        parts.queryItems = [
            URLQueryItem(name: "model_id", value: model),
            URLQueryItem(name: "audio_format", value: "pcm_16000"),
            URLQueryItem(name: "commit_strategy", value: "manual")
        ]
        if let language { parts.queryItems?.append(URLQueryItem(name: "language_code", value: language)) }
        guard let url = parts.url else { return fail(Self.disconnected) }
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        key = ""
        phase = .listening
        let channel = connect(request)
        wire = channel
        timeout(10)
        reader = Task { [weak self] in
            do {
                while !Task.isCancelled {
                    let data = try await channel.receive()
                    guard let self, self.phase != .closed else { return }
                    self.handle(data)
                }
            } catch {
                self?.fail(Self.disconnected)
            }
        }
    }

    func send(_ pcm: Data) {
        guard phase == .listening, !pcm.isEmpty else { return }
        // Bound the backlog if the network stalls. Dropping samples would
        // silently change the learner's answer.
        guard pcm.count <= 320_000 - queue.count else {
            return fail("The connection can’t keep up with the microphone. Try again.")
        }
        hasAudio = true
        queue.append(pcm)
        pump()
    }

    func finish() {
        guard phase == .listening else { return }
        guard hasAudio else { return fail(Self.noSpeech) }
        guard queue.count.isMultiple(of: 2) else { return fail("The recording ended early. Try again.") }
        phase = .draining
        timeout(12)
        pump()
    }

    // Only one write may be in flight. Commit the last audio (or an empty
    // chunk if it has already been sent) after all earlier writes complete.
    private func pump() {
        guard ready, writer == nil, let wire, phase == .listening || phase == .draining else { return }
        let count = min(16_000, queue.count & ~1)
        let final = phase == .draining && count == queue.count
        guard final || count >= 3_200 else { return } // 100–500 ms of mono PCM16
        let packet: [String: Any] = [
            "message_type": "input_audio_chunk", "sample_rate": 16_000,
            "audio_base_64": queue.prefix(count).base64EncodedString(), "commit": final
        ]
        queue.removeFirst(count)
        guard let data = try? JSONSerialization.data(withJSONObject: packet) else {
            return fail("Couldn’t send this recording. Try again.")
        }
        writer = Task { [weak self] in
            do {
                try Task.checkCancellation()
                // An automatically finalized segment can arrive while this
                // task is waiting to start. Don't treat it as our final reply.
                if final { self?.phase = .committing }
                try await wire.send(String(decoding: data, as: UTF8.self))
                guard let self else { return }
                self.writer = nil
                self.pump()
            } catch {
                self?.fail(Self.disconnected)
            }
        }
    }

    private func handle(_ data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["message_type"] as? String else { return fail(Self.disconnected) }
        switch type {
        case "session_started":
            guard !ready else { return }
            ready = true
            if phase == .listening { timeout(75) }
            pump()
        case "partial_transcript", "committed_transcript":
            guard ready && hasAudio else { return }
            guard let raw = object["text"] as? String else { return fail(Self.disconnected) }
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let isCommit = type == "committed_transcript"
            // Partials replace the current segment. Only a commit extends the
            // prefix. An empty partial explicitly retracts the last preview.
            let joiner = committed.isEmpty || text.isEmpty || language == "ja" || language == "zh" || language == "th" ? "" : " "
            let full = committed + joiner + text
            guard full.utf8.count <= 32_000 else { return fail("Try a shorter answer.") }
            if isCommit {
                committed = full
                if phase == .committing {
                    guard !full.isEmpty else { return fail(Self.noSpeech) }
                    cancel()
                    onText(full, true)
                    return
                }
            }
            if full != preview {
                preview = full
                onText(full, false)
            }
        case "auth_error", "unaccepted_terms":
            fail("Check your ElevenLabs key and Scribe access in Settings.")
        case "rate_limited", "quota_exceeded", "resource_exhausted", "queue_overflow", "commit_throttled":
            fail("ElevenLabs reached a usage limit. Check your account or try again later.")
        case "insufficient_audio_activity": fail(Self.noSpeech)
        default:
            // Ignore optional events such as timestamp copies. Never display
            // raw service messages, close reasons or URL errors.
            if object["error"] != nil || type.hasSuffix("error") ||
                ["invalid_request","session_time_limit_exceeded","chunk_size_exceeded"].contains(type) {
                fail("ElevenLabs couldn’t transcribe this recording. Try again.")
            }
        }
    }

    private func timeout(_ seconds: UInt64) {
        timer?.cancel()
        timer = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) } catch { return }
            self?.fail("ElevenLabs took too long to respond. Try again.")
        }
    }

    private func fail(_ message: String) {
        guard phase != .closed else { return }
        cancel()
        onError(message)
    }

    func cancel() {
        guard phase != .closed else { return }
        phase = .closed
        key = ""
        queue = Data()
        preview = ""
        committed = ""
        reader?.cancel()
        writer?.cancel()
        timer?.cancel()
        wire?.close()
        wire = nil
    }
}
