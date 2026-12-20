import Foundation

// No URLSession, credentials, microphone or audio hardware is used here.
private final class TestWire: StudioScribeWire {
    var request: URLRequest?
    var packets: [[String: Any]] = []
    var closed = 0
    private var messages: [Data] = []
    private var read: CheckedContinuation<Data, Error>?

    @MainActor func receive() async throws -> Data {
        if !messages.isEmpty { return messages.removeFirst() }
        return try await withCheckedThrowingContinuation { read = $0 }
    }

    @MainActor func send(_ message: String) async throws {
        await Task.yield()
        packets.append(try JSONSerialization.jsonObject(with: Data(message.utf8)) as! [String: Any])
    }

    @MainActor func event(_ type: String, _ text: String = "") {
        let data = try! JSONSerialization.data(withJSONObject: ["message_type": type, "text": text])
        if let current = read {
            read = nil
            current.resume(returning: data)
        } else { messages.append(data) }
    }

    func close() {
        closed += 1
        read?.resume(throwing: CancellationError())
        read = nil
    }
}

@main
struct RealtimeChecks {
    @MainActor static func until(_ condition: () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        preconditionFailure("Expected simulated Scribe event")
    }

    @MainActor static func main() async {
        var results: [(String, Bool)] = []
        var errors: [String] = []
        func make(_ channel: TestWire, _ locale: String = "sv-SE",
                  _ model: String = "scribe_v2_realtime") -> StudioRealtime {
            StudioRealtime(key: "fake-test-value", locale: locale, model: model,
                           onText: { results.append(($0, $1)) }, onError: { errors.append($0) },
                           connect: { channel.request = $0; return channel })
        }
        let wire = TestWire()
        let client = make(wire)
        client.start()
        let url = wire.request!.url!
        precondition(url.scheme == "wss" && url.host == "api.elevenlabs.io" && url.path == "/v1/speech-to-text/realtime")
        precondition(wire.request?.value(forHTTPHeaderField: "xi-api-key") == "fake-test-value")
        precondition(!url.absoluteString.contains("fake-test-value"))
        let params = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        let query = Dictionary(uniqueKeysWithValues: params.map { ($0.name, $0.value!) })
        precondition(query == ["model_id": "scribe_v2_realtime", "audio_format": "pcm_16000",
                               "language_code": "sv", "commit_strategy": "manual"])
        let pcm = Data((0..<36_012).map { UInt8(truncatingIfNeeded: $0) })
        client.send(pcm)
        precondition(wire.packets.isEmpty)
        wire.event("session_started")
        await until { wire.packets.count == 3 }
        wire.event("partial_transcript", "Jag")
        wire.event("partial_transcript", "Jag hör")
        wire.event("committed_transcript", "Jag hör")
        wire.event("committed_transcript_with_timestamps", "Jag hör")
        wire.event("partial_transcript", "något")
        await until { results.last?.0 == "Jag hör något" }
        precondition(!results.contains { $0.1 })
        client.finish()
        client.finish()
        client.send(pcm)
        await until { wire.packets.count == 4 }
        var replay = Data()
        for (index,p) in wire.packets.enumerated() {
            precondition(Set(p.keys) == ["message_type","audio_base_64","commit","sample_rate"])
            precondition(p["sample_rate"] as? Int == 16000 && p["message_type"] as? String == "input_audio_chunk")
            precondition(p["commit"] as? Bool == (index == 3))
            replay.append(Data(base64Encoded: p["audio_base_64"] as! String)!)
        }
        precondition(replay == pcm)
        wire.event("committed_transcript", "något.")
        wire.event("committed_transcript", "något.")
        await until { wire.closed == 1 }
        precondition(results.map(\.0) == ["Jag","Jag hör","Jag hör något","Jag hör något."])
        precondition(results.filter(\.1).count == 1 && errors.isEmpty)

        let short = TestWire()
        let japanese = make(short, "ja_JP", "scribe_v3_live")
        japanese.start()
        japanese.send(pcm.prefix(201))
        japanese.send(pcm.dropFirst(201).prefix(201))
        japanese.finish()
        short.event("session_started")
        await until { short.packets.count == 1 }
        precondition(short.packets.first?["commit"] as? Bool == true)
        precondition(short.request!.url!.query!.contains("scribe_v3_live"))
        short.event("committed_transcript", "大丈夫。")
        await until { short.closed == 1 }
        precondition(results.last?.0 == "大丈夫。" && results.last!.1)

        let cancelled = TestWire()
        let cancelledClient = make(cancelled, "invalid")
        cancelledClient.start()
        precondition(!cancelled.request!.url!.query!.contains("language_code"))
        cancelledClient.cancel()
        cancelled.event("session_started")
        cancelled.event("committed_transcript","stale")
        cancelledClient.cancel()
        precondition(cancelled.closed == 1)
        let failed = TestWire()
        let failing = make(failed, "nb-NO")
        failing.start()
        precondition(failed.request!.url!.query!.contains("language_code=no"))
        failed.event("auth_error", "fake-test-value")
        await until { !errors.isEmpty }
        precondition(errors.count == 1 && !errors[0].contains("fake-test-value") && failed.closed == 1)
        let invalid = TestWire()
        make(invalid, "en", "arbitrary").start()
        precondition(invalid.request == nil && errors.count == 2)
        precondition(results.count == 5)

        // A correction replaces the preview, even when temporarily empty.
        // Only committed sections survive a new partial.
        let revision = TestWire()
        let revising = make(revision, "ko-KR")
        revising.start()
        revising.send(pcm.prefix(3_840))
        revision.event("session_started")
        await until { revision.packets.count == 1 }
        revision.event("partial_transcript", "여기 있어")
        revision.event("partial_transcript", "")
        revision.event("committed_transcript", "여기")
        revision.event("partial_transcript", "있어")
        revision.event("partial_transcript", "")
        await until { results.count == 10 }
        precondition(results.suffix(5).map(\.0) == ["여기 있어", "", "여기", "여기 있어", "여기"])
        revising.finish()
        await until { revision.packets.count == 2 }
        revision.event("committed_transcript", "있어요.")
        await until { revision.closed == 1 }
        precondition(results.last!.0 == "여기 있어요." && results.last!.1)
        print("Realtime transcription checks passed")
    }
}
