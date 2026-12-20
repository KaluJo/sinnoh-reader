import AppKit
import Darwin
import Foundation

struct StudioEvent: Equatable {
    let id: String
    let game: String
    let text: String
    let speaker: String
    let names: [String]
    let battle: Bool
    let translations: [String: String]
    var phrases: [String: [String]] = [:]

    init(id: String, text: String, speaker: String, names: [String], battle: Bool,
         translations: [String: String] = [:], phrases: [String: [String]] = [:], game: String = "") {
        self.id = id
        self.game = game
        self.text = text
        self.speaker = speaker
        self.names = names
        self.battle = battle
        self.translations = translations
        self.phrases = phrases
    }
}

/// Reads one complete snapshot. The caller owns the current line and playback.
struct StudioFeed {
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Sinnoh Reader/GameDialogue.json")
    }

    private static let maximumBytes = 65_536
    private enum FeedError: String, LocalizedError {
        case unreadable = "Choose a readable dialogue file."
        case oversized = "Keep the dialogue file under 64 KB and each line at 2,000 characters or fewer."
        case malformed = "Check the dialogue file. Each update needs one complete JSON object."
        case version = "Use version 1 of the dialogue format."
        case missingID = "Give each line its own short text ID."
        case invalidNames = "Use at most 32 names and up to 80 characters per name or speaker."
        case invalidTranslations = "Use short language codes and up to 2,000 characters per translation."
        case invalidPhrases = "Match up to six phrases per language. Copy the exact words and leave a blank for a missing phrase."
        var errorDescription: String? { rawValue }
    }

    private struct Snapshot: Decodable {
        let version: Int
        let active: Bool?
        let id: String?
        let text: String?
        let speaker: String?
        let names: [String]?
        let battle: Bool?
        let translations: [String: String]?
        let phrases: [String: [String]]?

        // FullDex supplies a session and a sequence number instead of a line ID.
        let session: String?
        let game: String?
        let sequence: Int?
        let pid: Int32?
        let inBattle: Bool?
    }

    static func read(_ url: URL) throws -> StudioEvent? {
        guard url.isFileURL else { throw FeedError.unreadable }
        // Open first and inspect the same file descriptor we read. A producer
        // can safely replace the path at any moment, including during this read.
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw FeedError.unreadable
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            throw FeedError.unreadable
        }
        guard info.st_size <= maximumBytes else { throw FeedError.oversized }
        guard let data = try handle.read(upToCount: maximumBytes + 1), !data.isEmpty else { return nil }
        guard data.count <= maximumBytes else { throw FeedError.oversized }
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            throw FeedError.malformed
        }
        guard snapshot.version == 1 else { throw FeedError.version }
        guard snapshot.active != false else { return nil }
        guard let raw = snapshot.text else { throw FeedError.malformed }
        let text = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        guard text.count <= 2_000 else { throw FeedError.oversized }

        let id: String
        if let lineID = snapshot.id?.trimmingCharacters(in: .whitespacesAndNewlines) {
            guard !lineID.isEmpty, lineID.count <= 256 else { throw FeedError.missingID }
            id = "studio:\(lineID)"
        } else {
            guard let pid = snapshot.pid, pid > 1, let sequence = snapshot.sequence,
                  sequence >= 0, snapshot.active == true else { throw FeedError.missingID }
            // FullDex can leave the final bubble on disk after exit. Do not
            // translate it again when the learner connects to the live file.
            if url.standardizedFileURL == defaultURL.standardizedFileURL {
                guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
                      let launched = app.launchDate,
                      TimeInterval(info.st_mtimespec.tv_sec) >= launched.timeIntervalSince1970 - 1 else {
                    return nil
                }
            }
            id = "fulldex:\(pid):\(snapshot.session ?? ""):\(sequence)"
        }
        let game = snapshot.game?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard game.utf8.count <= 1_024, !game.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw FeedError.malformed
        }
        let names = (snapshot.names ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let speaker = snapshot.speaker?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard speaker.count <= 80, names.count <= 32, names.allSatisfy({ $0.count <= 80 }) else {
            throw FeedError.invalidNames
        }
        let translations = snapshot.translations ?? [:]
        guard translations.allSatisfy({ (1...32).contains($0.key.count) && $0.value.count <= 2_000 }) else {
            throw FeedError.invalidTranslations
        }
        let phrases = snapshot.phrases ?? [:]
        let groups = phrases.values.first?.count ?? 0
        for (language, parts) in phrases {
            let line = translations[language] ?? text
            guard (1...32).contains(language.count), parts.count == groups, groups <= 6,
                  parts.allSatisfy({ $0.isEmpty || (!$0.allSatisfy(\.isWhitespace) && line.contains($0)) }) else {
                throw FeedError.invalidPhrases
            }
        }
        return StudioEvent(id: id, text: text, speaker: speaker, names: names.filter { !$0.isEmpty },
                           battle: snapshot.inBattle ?? snapshot.battle ?? false, translations: translations,
                           phrases: phrases, game: game)
    }
}
