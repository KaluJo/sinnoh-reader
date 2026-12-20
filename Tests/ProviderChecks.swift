import Foundation

private typealias Object = [String: Any]
private let demoKey = "offline-test-key"
private let wav = Data("RIFF".utf8) + Data(count: 4) + Data("WAVE".utf8) + Data(count: 64)
private let mp3 = Data("ID3".utf8) + Data(count: 64)

// Intercept every URL, including unexpected hosts. No request leaves the test.
private final class ProviderStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    private func body() -> Data {
        if let data = request.httpBody { return data }
        let stream = request.httpBodyStream!
        stream.open()
        defer { stream.close() }
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 1024)
        while true {
            let count = stream.read(&bytes, maxLength: bytes.count)
            precondition(count >= 0)
            if count == 0 { return data }
            data.append(contentsOf: bytes.prefix(count))
        }
    }

    private func respond(_ data: Data, type: String = "application/json", status: Int = 200) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": type])!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: data)
        client!.urlProtocolDidFinishLoading(self)
    }

    private func send(_ object: Object) { respond(try! JSONSerialization.data(withJSONObject: object)) }

    private func translation(_ system: String, _ text: String) -> String {
        guard system.contains("originalGroups") else { return "おはよう。" }
        if text == "Bad format" { return "I have no translation" }
        if text == "No line" { return #"{"translation":"","english":"Missing"}"# }
        if text == "Markup" { return #"{"translation":"<tag>Hi</tag>","english":"Hi"}"# }
        if text == "No English" { return #"{"translation":"おはよう。"}"# }
        if text == "Hi Hi fox" { return #"{"translation":"やあ狐","english":"Hello fox","originalGroups":["Hi","fox"],"targetGroups":["やあ","狐"],"englishGroups":["Hello","fox"]}"# }
        if text == "Overlap" { return #"{"translation":"朝ですよ","english":"Morning","originalGroups":["Over","Overlap"],"targetGroups":["朝","ですよ"],"englishGroups":["Morn","ing"]}"# }
        if text == "Hi Hi" { return #"{"translation":"やあ","english":"Hello","originalGroups":["Hi"],"targetGroups":["やあ"],"englishGroups":["Hello"]}"# }
        if text == "Extra" { return #"{"translation":"猫","english":"Cat","originalGroups":["Extra"],"targetGroups":["猫"],"englishGroups":["Dog"]}"# }
        if text == "abcdefg" { return #"{"translation":"abcdefg","english":"abcdefg","originalGroups":["a","b","c","d","e","f","g"],"targetGroups":["a","b","c","d","e","f","g"],"englishGroups":["a","b","c","d","e","f","g"]}"# }
        if text == "See it?" {
            precondition(system.contains("pair already includes English"))
            return #"{"translation":"見える？","originalGroups":["See it"],"targetGroups":["見える"]}"#
        }
        precondition(text == "Ich sehe dich." && system.contains("Also translate into everyday English"))
        return """
        ```json
        {"translation":"君が見える。","english":"I see you.","originalGroups":["sehe","dich"],"targetGroups":["見える","君"],"englishGroups":["see","you"]}
        ```
        """
    }

    override func startLoading() {
        let url = request.url!
        precondition(url.scheme == "https" && request.httpMethod == "POST")
        precondition(!url.absoluteString.contains(demoKey))
        let data = body()
        let raw = String(decoding: data, as: UTF8.self)
        precondition(!raw.contains(demoKey))
        let fields = (try? JSONSerialization.jsonObject(with: data)) as? Object
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func arg(_ name: String) -> String? { query.first { $0.name == name }?.value }
        func header(_ name: String) -> String? { request.value(forHTTPHeaderField: name) }
        func checkUpload() {
            precondition(header("Content-Type")!.hasPrefix("multipart/form-data; boundary="))
            let boundary = header("Content-Type")!.split(separator: "=").last!
            precondition(raw.hasPrefix("--\(boundary)\r\n") && raw.hasSuffix("\r\n--\(boundary)--\r\n"))
            precondition(raw.contains("name=\"file\"; filename=\"practice.wav\"\r\nContent-Type: audio/wav\r\n\r\n"))
            precondition(data.range(of: wav) != nil)
        }
        switch url.host! {
        case "api.anthropic.com":
            precondition(url.path == "/v1/messages" && header("x-api-key") == demoKey)
            precondition(header("anthropic-version") == "2026-10-21")
            precondition((fields!["system"] as! String).contains("Japanese"))
            let model = fields!["model"] as! String
            if let status = Int(model) {
                respond(Data("Private message \(demoKey)".utf8), status: status)
            } else {
                precondition(model == "claude-haiku-5-5")
                let text = (fields!["messages"] as! [[String: String]])[0]["content"]!
                let output = translation(fields!["system"] as! String, text)
                send(["stop_reason": "end_turn", "content": [["type": "text", "text": output]]])
            }
        case "generativelanguage.googleapis.com":
            precondition(header("x-goog-api-key") == demoKey)
            precondition(url.path == "/v1beta/models/gemini-3.1-flash-lite:generateContent")
            let system = (fields!["systemInstruction"] as! Object)["parts"] as! [[String: String]]
            let input = (fields!["contents"] as! [Object])[0]["parts"] as! [[String: String]]
            let output = translation(system[0]["text"]!, input[0]["text"]!)
            let parts: [Object] = [["text": "reasoning", "thought": true], ["text": output]]
            send(["candidates": [["finishReason": "STOP", "content": ["parts": parts]]]])
        case "api.openai.com":
            precondition(header("Authorization") == "Bearer \(demoKey)")
            switch url.path {
            case "/v1/responses":
                precondition(fields?["store"] as? Bool == false)
                precondition(fields?["model"] as? String == "gpt-5-mini")
                let translation = translation(fields!["instructions"] as! String, fields!["input"] as! String)
                let answer = ["type": "output_text", "text": translation]
                let output: [Object] = [["type": "reasoning"], ["type": "message", "content": [answer]]]
                send(["status": "completed", "output": output])
            case "/v1/chat/completions":
                precondition(fields?["model"] as? String == "gpt-audio-1.5")
                precondition(fields?["audio"] as? [String: String] == ["format": "wav", "voice": "alloy"])
                let text = (fields!["messages"] as! [[String: String]]).last!["content"]!
                let transcript: String
                switch text {
                case "안녕하세요.": transcript = "안녕하세요!"
                case "見える": transcript = "見える。"
                default: transcript = "A different sentence"
                }
                let audio = ["data": wav.base64EncodedString(), "transcript": transcript]
                send(["choices": [["finish_reason": "stop", "message": ["audio": audio]]]])
            case "/v1/audio/transcriptions":
                checkUpload()
                if raw.contains("name=\"model\"\r\n\r\ngpt-transcribe\r\n") {
                    let expected = raw.contains("name=\"languages[]\"\r\n\r\nde\r\n") ? "de" : "zh-tw"
                    precondition(raw.contains("name=\"languages[]\"\r\n\r\n\(expected)\r\n"))
                    send(["text": expected])
                } else {
                    precondition(raw.contains("name=\"language\"\r\n\r\nde\r\n"))
                    send(["text": "Good morning"])
                }
            default: preconditionFailure("Unexpected OpenAI service")
            }
        case "api.elevenlabs.io":
            precondition(header("xi-api-key") == demoKey)
            if url.path == "/v1/speech-to-text" {
                checkUpload()
                if raw.contains("name=\"model_id\"\r\n\r\nscribe_v2\r\n") {
                    precondition(!raw.contains("numbers_format"))
                    precondition(raw.contains("name=\"language_code\"\r\n\r\nno\r\n"))
                    send(["text": "Good morning"])
                } else {
                    precondition(raw.contains("name=\"model_id\"\r\n\r\nscribe_v3\r\n"))
                    let language = raw.contains("name=\"language_code\"\r\n\r\nde\r\n") ? "de" : "zh"
                    precondition(raw.contains("name=\"language_code\"\r\n\r\n\(language)\r\n"))
                    let format = raw.contains("name=\"numbers_format\"\r\n\r\ndigits\r\n") ? "digits" : "words"
                    precondition(raw.contains("name=\"numbers_format\"\r\n\r\n\(format)\r\n"))
                    send(["text": "\(language) \(format)"])
                }
            } else {
                precondition(url.path.hasPrefix("/v1/text-to-speech/"))
                precondition(arg("output_format") == "mp3_44100_128")
                switch fields?["model_id"] as? String {
                case "eleven_flash_v2_5": precondition(fields?["language_code"] as? String == "ko")
                case "eleven_multilingual_v2": precondition(fields?["language_code"] == nil)
                case "eleven_v3": precondition(fields?["language_code"] as? String == "th")
                default: preconditionFailure("Wrong ElevenLabs model")
                }
                precondition(url.path.hasSuffix("/with-timestamps"))
                let chars = (fields!["text"] as! String).map(String.init)
                send(["audio_base64": mp3.base64EncodedString(),
                      "alignment": ["characters": chars, "character_start_times_seconds": chars.indices.map { Double($0) * 0.1 }]])
            }
        case "switzerlandnorth.tts.speech.microsoft.com":
            precondition(header("Ocp-Apim-Subscription-Key") == demoKey)
            precondition(header("Content-Type") == "application/ssml+xml")
            precondition(header("X-Microsoft-OutputFormat") == "audio-24khz-96kbitrate-mono-mp3")
            precondition(raw.contains("xml:lang=\"de-CH\"") && raw.contains("de-CH-LeniNeural"))
            precondition(raw.contains("A &amp; B &lt;break/&gt;") && !raw.contains("<break/>"))
            respond(mp3, type: "audio/mpeg")
        case "switzerlandnorth.stt.speech.microsoft.com":
            precondition(header("Ocp-Apim-Subscription-Key") == demoKey && data == wav)
            precondition(arg("format") == "detailed")
            if arg("language") == "de-CH" {
                send(["RecognitionStatus": "Success", "NBest": [["Lexical": "drei tage", "Display": "3 Tage."]]])
            } else {
                precondition(arg("language") == "en-US")
                send(["RecognitionStatus": "Success", "DisplayText": "Good morning", "NBest": [["Lexical": " "]]])
            }
        case "api.deepgram.com":
            precondition(header("Authorization") == "Token \(demoKey)" && data == wav)
            precondition(url.path == "/v1/listen" && arg("model") == "nova-3" && arg("language") == "de-CH")
            send(["results": ["channels": [["alternatives": [["transcript": "Good morning"]]]]]])
        default: preconditionFailure("Unexpected service")
        }
    }
}

@main private enum ProviderChecks {
    static func mustFail(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            preconditionFailure("Unexpected success")
        } catch {
            precondition(!error.localizedDescription.contains(demoKey))
            precondition(!error.localizedDescription.contains("Private message"))
        }
    }

    static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProviderStub.self]
        let stub = URLSession(configuration: config)
        defer { stub.invalidateAndCancel() }
        try await StudioProviders.$session.withValue(stub) {
            for provider in ["anthropic", "openai", "gemini"] {
                let text = try await StudioProviders.translate(text: "Good morning", from: "English", to: "Japanese",
                                                              provider: provider, key: demoKey, model: "")
                precondition(text == "おはよう。")
                let grouped = try await StudioProviders.translateAligned(text: "Ich sehe dich.", from: "German", to: "Japanese",
                                                                        provider: provider, key: demoKey, model: "")
                precondition(grouped.translation == "君が見える。" && grouped.english == "I see you.")
                precondition(grouped.originalGroups == ["sehe", "dich"] && grouped.targetGroups == ["見える", "君"])
                precondition(grouped.englishGroups == ["see", "you"])
            }
            func groups(_ text: String, source: String = "German") async throws -> StudioAlignment {
                try await StudioProviders.translateAligned(text: text, from: source, to: "Japanese",
                                                           provider: "openai", key: demoKey, model: "")
            }
            let pair = try await groups("See it?", source: "American English")
            precondition(pair.english.isEmpty && pair.englishGroups.isEmpty && pair.targetGroups == ["見える"])
            for bad in ["Bad format", "No line", "Markup", "No English"] {
                await mustFail { _ = try await groups(bad) }
            }
            let retained = try await groups("Hi Hi fox")
            precondition(retained.originalGroups == ["fox"] && retained.targetGroups == ["狐"] && retained.englishGroups == ["fox"])
            for ambiguous in ["Overlap", "Hi Hi", "Extra", "abcdefg"] {
                let line = try await groups(ambiguous)
                precondition(!line.translation.isEmpty && !line.english.isEmpty)
                precondition(line.originalGroups.isEmpty && line.targetGroups.isEmpty && line.englishGroups.isEmpty)
            }
            func play(_ provider: String, locale: String = "ko-KR", text: String = "안녕하세요.",
                      voice: String = "", model: String = "", region: String = "switzerlandnorth") async throws -> Data {
                try await StudioProviders.synthesize(text: text, locale: locale, provider: provider,
                                                     key: demoKey, model: model, voice: voice, region: region)
            }
            let openAI = try await play("openai")
            let phrase = try await play("openai", locale: "ja-JP", text: "見える")
            precondition(phrase == wav)
            precondition(StudioProviders.characterTimes(text: "é!", letters: ["e", "\u{301}", "!"], starts: [0, 0.03, 0.1]) == [0, 0.1])
            precondition(StudioProviders.characterTimes(text: "hi", letters: ["h", "i"], starts: [0.5, 0.2]) == nil)
            precondition(StudioProviders.characterTimes(text: "hi", letters: ["a", "b"], starts: [0, 0.2]) == nil)
            let eleven = try await play("elevenlabs")
            let multilingual = try await play("elevenlabs", model: "eleven_multilingual_v2")
            let thai = try await play("elevenlabs", locale: "th-TH", text: "สวัสดี")
            let azure = try await play("azure", locale: "de-CH", text: "A & B <break/>", voice: "de-CH-LeniNeural")
            precondition(openAI == wav && [eleven, multilingual, thai, azure].allSatisfy { $0 == mp3 })
            let clips = [
                ("openai", "zh-TW", "", false, "zh-tw"),
                ("openai", "de-CH", "", false, "de"),
                ("openai", "de-CH", "whisper-1", false, "Good morning"),
                ("elevenlabs", "nb-NO", "scribe_v2", true, "Good morning"),
                ("elevenlabs", "de-CH", "", false, "de words"),
                ("elevenlabs", "zh-TW", "scribe_v3", true, "zh digits"),
                ("azure", "de-CH", "", false, "drei tage"),
                ("azure", "de-CH", "", true, "3 Tage."),
                ("azure", "en-US", "", false, "Good morning"),
                ("deepgram", "de-CH", "", false, "Good morning")
            ]
            for (service, locale, model, digits, expected) in clips {
                let result = try await StudioProviders.transcribe(wav: wav, locale: locale, provider: service,
                                                                  key: demoKey, model: model, region: "switzerlandnorth",
                                                                  targetHasDigits: digits)
                precondition(result == expected)
            }
            await mustFail { _ = try await play("openai", text: "Will the model improvise?") }
            await mustFail { _ = try await play("azure", voice: "x", region: "a.example.org/") }
            await mustFail { _ = try await play("elevenlabs", voice: "x?other=1") }
            for (provider, key, model) in [("anthropic", demoKey, "302"), ("anthropic", demoKey, "401"),
                                           ("anthropic", demoKey, "429"), ("anthropic", demoKey, "503"),
                                           ("anthropic", demoKey, "200"), ("gemini", demoKey, "../models"),
                                           ("openai", "  ", ""), ("openai", "line\nbreak", "")] {
                await mustFail {
                    _ = try await StudioProviders.translate(text: "Hello", from: "English", to: "Japanese",
                                                            provider: provider, key: key, model: model)
                }
            }
        }
        print("PASS six services, translation, phrase alignment and playback, transcription, privacy, input validation and errors (offline)")
    }
}
