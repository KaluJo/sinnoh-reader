import Foundation

@main @MainActor
struct PredictionChecks {
    static func main() async throws {
        let predictor = StudioPrediction()
        for value in ["OPENAI_API_KEY = sample", "password: hidden", "access_token=example",
                      "https://guest:" + "sample@example.invalid", "private_key=sample",
                      "sk_" + String(repeating: "X", count: 20), String(repeating: "ad12", count: 8),
                      "ＡＰＩ＿ＫＥＹ： hidden", "api\u{200B}_key: hidden", "Authorization: private",
                      "ghp_" + String(repeating: "X", count: 20)] {
            precondition(StudioInputPrivacy.looksPrivate(value))
        }
        for text in ["Did you find the key?", "A password is required.", "鍵はどこ？", "你会看地图吗？",
                     "Det är en hemlighet.", "Basic conversation.", "Is that task-oriented training?",
                     "Take the shortcut through the orchard."] {
            precondition(!StudioInputPrivacy.looksPrivate(text))
        }
        let name = "Cedar Trail - Deutsch.nds"
        func read(_ line: String, game: String = "Cedar Trail - Deutsch.nds", battle: Bool = false) -> String? {
            predictor.observe(text: line, game: game, battle: battle)
        }

        // Learn a replay without a script. Intervening battles and menus
        // break the sequence and do not become suggestions themselves.
        precondition(read("Hello there") == nil && read("Take the trail.") == nil)
        precondition(read("Menu") == nil && read("HELLO   there!") == "Take the trail.")
        precondition(read("An encounter!", battle: true) == nil)
        precondition(read("The wind is rising.") == nil)
        precondition(read("Save") == nil && read("Along the lake.") == nil)
        precondition(read("The wind is rising.") == nil)
        precondition(read("Hello there", game: "Another game.nds") == nil)
        precondition(read("Hello there") == nil)

        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: directory) }
        let file = directory.appendingPathComponent("script.json")
        func write(_ scenes: [[String]], version: Int = 1) throws {
            let document: [String: Any] = ["version": version, "game": name, "scenes": scenes, "source": "Original test"]
            try JSONSerialization.data(withJSONObject: document).write(to: file, options: .atomic)
        }
        try write([
            ["Northern path", "Watch your step!", "Almost there.", "The cave is open."],
            ["Southern path", "Watch your step!", "Almost there.", "The lake is frozen."],
            ["Läufst du mit?", "Bis später!"],
            ["準備できた？", "出発しよう！"]
        ])
        try await predictor.load(file)
        precondition(predictor.game == name && predictor.lineCount == 12)
        precondition(read("Almost there.") == nil)
        precondition(read("Northern path") == "Watch your step!")
        precondition(read("Watch your step!") == "Almost there.")
        precondition(read("Almost there.") == "The cave is open.")
        precondition(read("The cave is open.") == nil)
        precondition(read("Southern path") == "Watch your step!")
        precondition(read("Watch your step!") == "Almost there.")
        precondition(read("Almost there.") == "The lake is frozen.")
        precondition(read("The lake is frozen.") == nil)
        precondition(read("  LA\u{308}UFST   du\nmit! ", game: "/games/CEDAR  trail - deutsch.NDS") == "Bis später!")
        precondition(read("準備できた", game: "Cedar Trail - Deutsch") == "出発しよう！")
        precondition(read("Northern path", game: "Cedar Trail - English.nds") == nil)
        precondition(read("Northern path", battle: true) == nil)
        precondition(read("Northern path") == "Watch your step!")
        precondition(read("Northern path") == nil)

        for excluded in ["{player}", "Who is <name>?", "Hello, [character]!", "Hello, %s!",
                         "Hi, \u{E000}0\u{E001}!", "Yes / No", "What will a fox do?", "Was soll er tun?",
                         "Press $BUTTON.", "Name: ____", "Pick ▶", "api_key: private", "Bearer sampletoken123456", ""] {
            try write([["Before", excluded, "After"]])
            try await predictor.load(file)
            precondition(read("Before") == nil && read(excluded) == nil && read("After") == nil, excluded)
            precondition(read("Before") == nil)
        }
        try Data(#"{"version":1,"game":"Cedar Trail - Deutsch.nds","scenes":[["Before","api\u005fkey: hidden","After"]]}"#.utf8)
            .write(to: file, options: .atomic)
        try await predictor.load(file)
        precondition(predictor.lineCount == 2 && read("Before") == nil)
        predictor.reset()
        precondition(predictor.game.isEmpty && predictor.lineCount == 0 && read("Northern path") == nil)

        func reject(_ url: URL) async throws {
            do {
                try await predictor.load(url)
                preconditionFailure("An invalid script was accepted.")
            } catch {
                precondition(predictor.lineCount == 0 && predictor.game.isEmpty)
            }
        }
        try write([["Only one scene"]], version: 2)
        try await reject(file)
        try write([])
        try await reject(file)
        try write([["An opening", String(repeating: "X", count: 2_001)]])
        try await reject(file)
        try Data("{".utf8).write(to: file, options: .atomic)
        try await reject(file)
        try await reject(directory)
        let link = directory.appendingPathComponent("link.json")
        try write([["Another scene", "It ends here."]])
        try manager.createSymbolicLink(at: link, withDestinationURL: file)
        try await reject(link)
        let writer = try FileHandle(forWritingTo: file)
        try writer.truncate(atOffset: 40 * 1_024 * 1_024 + 1)
        try writer.close()
        try await reject(file)
        try write([["First", "Second"]])
        let canceled = Task { try await predictor.load(file) }
        canceled.cancel()
        do {
            try await canceled.value
            preconditionFailure("Canceled load installed its script.")
        } catch is CancellationError {}
        precondition(predictor.lineCount == 0)
        print("Passed offline story prediction, branch selection, replay memory, filters and script validation.")
    }
}
