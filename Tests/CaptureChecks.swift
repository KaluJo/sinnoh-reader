import AppKit
import Foundation

private typealias Object = [String: Any]

// All requests, even ones to an unexpected destination, stop inside this test.
private final class ReadingStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        precondition(url.scheme == "https" && request.httpMethod == "POST")
        precondition(!url.absoluteString.contains("test-credential"))
        var data = Data()
        if let body = request.httpBody {
            data = body
        } else {
            let stream = request.httpBodyStream!
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 1024)
            while true {
                let count = stream.read(&bytes, maxLength: bytes.count)
                precondition(count >= 0)
                if count == 0 { break }
                data.append(contentsOf: bytes.prefix(count))
            }
        }
        precondition(!String(decoding: data, as: UTF8.self).contains("test-credential"))
        let fields = try! JSONSerialization.jsonObject(with: data) as! Object
        var code = 200
        let reply: Object
        switch url.host {
        case "api.openai.com":
            precondition(url.path == "/v1/responses")
            precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-credential")
            precondition(fields["store"] as? Bool == false)
            let input = fields["input"] as! [Object]
            let parts = input[0]["content"] as! [Object]
            precondition(parts.count == 2 && parts[1]["type"] as? String == "input_image")
            precondition((parts[1]["image_url"] as! String).hasPrefix("data:image/png;base64,iVBOR"))
            let model = fields["model"] as! String
            if let status = Int(model) {
                code = status
                reply = ["error": "test-credential"]
            } else {
                precondition(["gpt-5-mini", "empty", "incomplete"].contains(model))
                let text = model == "empty" ? "[NO_TEXT]" : "今日も晴れだね。"
                let item: Object = ["type": "message", "content": [["type": "output_text", "text": text]]]
                reply = ["status": model == "incomplete" ? model : "completed", "output": [item]]
            }
        case "generativelanguage.googleapis.com":
            precondition(url.path == "/v1beta/models/gemini-3.1-flash-lite:generateContent")
            precondition(request.value(forHTTPHeaderField: "x-goog-api-key") == "test-credential")
            let input = fields["contents"] as! [Object]
            let parts = input[0]["parts"] as! [Object]
            let image = parts[0]["inlineData"] as! Object
            precondition(image["mimeType"] as? String == "image/png")
            precondition((image["data"] as! String).hasPrefix("iVBOR"))
            let output: [Object] = [["thought": true, "text": "skip"], ["text": "해가 떴어."]]
            reply = ["candidates": [["finishReason": "STOP", "content": ["parts": output]]]]
        default: preconditionFailure("Unexpected destination")
        }
        let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply))
        client!.urlProtocolDidFinishLoading(self)
    }
}

@main
struct CaptureChecks {
    private static func sample(width: Int, height: Int) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let photo = NSBitmapImageRep(cgImage: context.makeImage()!)
        return photo.representation(using: .png, properties: [:])!
    }

    @MainActor
    static func main() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let area = CGRect(x: 50, y: 350, width: 500, height: 200)
        let size = try StudioCapture.outputSize(for: area, in: bounds, scale: 2)
        precondition(size == CGSize(width: 1000, height: 400))
        for invalid in [bounds, bounds.insetBy(dx: 2, dy: 2), area.offsetBy(dx: -100, dy: 0)] {
            do {
                _ = try StudioCapture.outputSize(for: invalid, in: bounds, scale: 2)
                preconditionFailure("An invalid region was accepted.")
            } catch {}
        }
        do {
            _ = try StudioCapture.outputSize(for: .zero, in: bounds, scale: 1)
            preconditionFailure("A click without dragging should cancel.")
        } catch is CancellationError {}
        // Cancel before running the selection task, so no screen or permission request is opened.
        let cancelled = Task { @MainActor in try await StudioCapture.select() }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            preconditionFailure("A canceled selection returned an image.")
        } catch is CancellationError {}

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ReadingStub.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        try await StudioProviders.$session.withValue(session) {
            let image = sample(width: 12, height: 8)
            func read(_ provider: String, _ model: String = "", key: String = "test-credential",
                      override: Data? = nil) async throws -> String {
                try await StudioCapture.read(png: override ?? image, provider: provider, key: key, model: model)
            }
            let ja = try await read("openai")
            let ko = try await read("gemini")
            precondition(ja == "今日も晴れだね。" && ko == "해가 떴어.")
            for model in ["401", "403", "429", "302", "503", "empty", "incomplete", "../other"] {
                do {
                    _ = try await read("openai", model)
                    preconditionFailure("The service response was incorrectly accepted.")
                } catch {
                    precondition(!error.localizedDescription.contains("test-credential"))
                }
            }
            for bad in [Data(), Data("not an image".utf8), Data(count: 4_000_001), sample(width: 2001, height: 2000)] {
                do {
                    _ = try await read("openai", override: bad)
                    preconditionFailure("An invalid image was sent.")
                } catch {}
            }
            for (provider, key) in [("other", "test-credential"), ("gemini", ""), ("openai", "bad\nkey")] {
                do {
                    _ = try await read(provider, key: key)
                    preconditionFailure("Invalid configuration was accepted.")
                } catch {}
            }
        }
        print("Passed region sizing, cancellation, image limits, and both reading service checks.")
    }
}
