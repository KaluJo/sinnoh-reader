import Darwin
import Foundation

/// One check for live text, manual input, predictions and voice requests.
/// This is a backstop for obvious credentials, not a guarantee of privacy.
enum StudioInputPrivacy {
    static let warning = "This looks like a password or service key. Remove it before continuing."
    // Mirror examples/feed.py. Match decoded strings so JSON escapes cannot
    // disguise a key. The normalized text is never displayed or transmitted.
    private static let sensitive = try! NSRegularExpression(pattern: [
        #"-----BEGIN [^\r\n]*PRIVATE KEY"#,
        #"(?<![a-z0-9])(?:sk[-_]|gh[pousr]_|github_pat_|AKIA|ASIA|AIza|xox[baprs]-|hf_)[a-z0-9_-]{12,}"#,
        #"\bbearer\s+\S{12,}|://[^/\s:@]+:[^/\s@]+@"#,
        #"(?:api[-_ ]?key|password|passwd|token|client[-_ ]?secret|authorization|(?:secret|private|subscription)[-_ ]?key)["']?\s*[:=]"#,
        #"\beyJ[a-z0-9_-]{8,}\.[a-z0-9_-]{8,}\.[a-z0-9_-]{8,}"#,
        #"[a-f0-9]{32,}"#,
        #"(?<![a-z0-9_-])(?=[a-z0-9_-]*[0-9])[a-z0-9_-]{40,}(?![a-z0-9_-])"#
    ].joined(separator: "|"), options: .caseInsensitive)

    static func looksPrivate(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let normalized = value.precomposedStringWithCompatibilityMapping
        let clean = normalized.unicodeScalars.filter {
            !(0x200B...0x200F).contains($0.value) && $0.value != 0x2060 && $0.value != 0xFEFF
        }
        let text = String(clean)
        return sensitive.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}

/// A prediction is a verbatim line from the same game, never a generated guess.
@MainActor
final class StudioPrediction {
    private var script: PredictionScript?
    private var loading: Task<PredictionScript, Error>?
    private var generation = UUID()
    private var activeGame: String?
    private var positions: [Int] = []
    private var previous: Context?
    private var learned: [Context: Successor] = [:]

    private struct Context: Hashable {
        let before: String?
        let current: String
    }

    private enum Successor {
        case unique(PredictionLine)
        case ambiguous
    }

    var lineCount: Int { script?.lineCount ?? 0 }
    var game: String { script?.game ?? "" }

    func load(_ url: URL) async throws {
        reset()
        let token = generation
        let task = Task.detached(priority: .utility) { try PredictionScript.read(url) }
        loading = task
        defer { if token == generation { loading = nil } }
        let loaded = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        try Task.checkCancellation()
        guard token == generation else { throw CancellationError() }
        clearHistory()
        script = loaded
    }

    func reset() {
        generation = UUID()
        loading?.cancel()
        loading = nil
        script = nil
        clearHistory()
    }

    func clearHistory() {
        activeGame = nil
        learned.removeAll()
        breakSequence()
    }

    private func breakSequence() {
        previous = nil
        positions.removeAll()
    }

    func observe(text: String, game: String, battle: Bool) -> String? {
        let gameID = PredictionLine.gameID(game)
        if activeGame != gameID {
            clearHistory()
            activeGame = gameID
        }
        guard !battle, let line = PredictionLine(text) else {
            breakSequence()
            return nil
        }
        guard previous?.current != line.key else { return nil }
        let context = Context(before: previous?.current, current: line.key)
        if let previous {
            if learned.count >= 4_096 { learned.removeAll(keepingCapacity: true) }
            remember(line, after: previous)
            if previous.before != nil { remember(line, after: Context(before: nil, current: previous.current)) }
        }
        previous = context
        let fallback = learned[context] ?? learned[Context(before: nil, current: line.key)]
        let guess: PredictionLine?
        if case let .unique(next) = fallback { guess = next } else { guess = nil }
        guard let script, script.gameID == gameID else { return guess?.text }

        // Follow every matching occurrence until an earlier line resolves the
        // branch. A nil separator follows each scene and each excluded line.
        let continued = positions.compactMap { script.lines[$0 + 1]?.key == line.key ? $0 + 1 : nil }
        positions = continued.isEmpty ? (script.starts[line.key] ?? []) : continued
        guard let first = positions.first else { return guess?.text }
        let next = script.lines[first + 1]
        if positions.allSatisfy({ script.lines[$0 + 1]?.key == next?.key }) {
            guard next?.key != line.key else { return nil }
            return next?.text
        }
        // Different branches lead to different lines. Only use a replay if it
        // agrees with one of those actual continuations.
        guard let guess, positions.contains(where: { script.lines[$0 + 1]?.key == guess.key }) else { return nil }
        return guess.text
    }

    private func remember(_ line: PredictionLine, after context: Context) {
        switch learned[context] {
        case nil: learned[context] = .unique(line)
        case let .unique(old) where old.key != line.key: learned[context] = .ambiguous
        default: break
        }
    }
}

private struct PredictionLine: Sendable {
    let text: String
    let key: String

    static func gameID(_ raw: String) -> String {
        let path = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\", with: "/")
        let name = (path as NSString).lastPathComponent.lowercased()
        return (name.hasSuffix(".nds") ? String(name.dropLast(4)) : name)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let commands: Set<String> = [
        "menu", "yes", "no", "yes no", "bag", "fight", "run", "options", "save", "cancel", "continue",
        "new game", "quit", "exit", "back", "pokédex", "pokemon", "pokémon", "start", "select",
        "menü", "ja", "nein", "ja nein", "beutel", "kampf", "flucht", "optionen", "speichern",
        "abbrechen", "weiter", "neues spiel", "zurück", "ende", "はい", "いいえ", "メニュー", "메뉴"
    ]

    // Keep unresolved script variables out of both the index and learned history.
    private static let template = #/[{}\[\]<>\\|*�⟨⟩]|_{2,}|%[\d@A-Za-z_]|\$[\w]+|[▶▷►▸▼▲]/#
    private static let battlePrompt = #/^(?:what will .+ do|was soll .+ tun|.+ used .+|.+ setzt .+ ein|.+ reached lv \d+|.+ erreicht level \d+|.+ (?:gained|erhält) \d+ (?:exp|ep).*)$/#

    init?(_ raw: String) {
        guard raw.utf8.count <= 16_000, raw.count <= 2_000 else { return nil }
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty, !text.contains(Self.template), !StudioInputPrivacy.looksPrivate(text),
              !text.unicodeScalars.contains(where: {
                  [.control, .privateUse, .surrogate, .unassigned].contains($0.properties.generalCategory)
              }) else { return nil }
        let folded = text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
        let key = folded.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        guard !key.isEmpty, key.contains(where: \.isLetter), !Self.commands.contains(key),
              !key.contains(Self.battlePrompt) else { return nil }
        self.text = text
        self.key = key
    }
}

private struct PredictionScript: Decodable, Sendable {
    let game: String
    let gameID: String
    private(set) var lineCount = 0
    private(set) var lines: [PredictionLine?] = []
    private(set) var starts: [String: [Int]] = [:]

    private enum Keys: String, CodingKey { case version, game, scenes, source }
    private enum Failure: String, LocalizedError {
        case file = "Choose a readable dialogue script on this Mac."
        case size = "Choose a script under 40 MB with up to 250,000 lines of 2,000 characters each."
        case format = "Choose a version 1 script with a game name and scenes of dialogue."
        case empty = "The script has no usable dialogue."
        var errorDescription: String? { rawValue }
    }

    static func read(_ url: URL) throws -> Self {
        guard url.isFileURL else { throw Failure.file }
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
        guard fd >= 0 else { throw Failure.file }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        let limit = 40 * 1_024 * 1_024
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw Failure.file }
        guard info.st_size <= limit else { throw Failure.size }
        guard let data = try handle.read(upToCount: limit + 1) else { throw Failure.empty }
        guard data.count <= limit else { throw Failure.size }
        try Task.checkCancellation()
        do { return try JSONDecoder().decode(Self.self, from: data) }
        catch is DecodingError { throw Failure.format }
    }

    init(from decoder: Decoder) throws {
        let file = try decoder.container(keyedBy: Keys.self)
        guard try file.decode(Int.self, forKey: .version) == 1 else { throw Failure.format }
        let name = try file.decode(String.self, forKey: .game).trimmingCharacters(in: .whitespacesAndNewlines)
        let source = try file.decodeIfPresent(String.self, forKey: .source) ?? ""
        guard !name.isEmpty, name.utf8.count <= 1_024, source.utf8.count <= 4_096,
              !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw Failure.format }
        game = name
        gameID = PredictionLine.gameID(name)
        guard !gameID.isEmpty else { throw Failure.format }
        var scenes = try file.nestedUnkeyedContainer(forKey: .scenes)
        var total = 0
        while !scenes.isAtEnd {
            try Task.checkCancellation()
            var scene = try scenes.nestedUnkeyedContainer()
            guard !scene.isAtEnd else { throw Failure.format }
            while !scene.isAtEnd {
                total += 1
                if total.isMultiple(of: 128) { try Task.checkCancellation() }
                guard total <= 250_000 else { throw Failure.size }
                let raw = try scene.decode(String.self)
                guard raw.utf8.count <= 16_000, raw.count <= 2_000 else { throw Failure.size }
                let line = PredictionLine(raw)
                if let line {
                    starts[line.key, default: []].append(lines.count)
                    lineCount += 1
                }
                lines.append(line)
            }
            lines.append(nil)
        }
        guard lineCount > 0 else { throw Failure.empty }
    }
}
