import AppKit
import Foundation

/// A local scene pack contains movie names, timed dialogue and short voice files.
struct StudioClip: Decodable {
    struct Cue: Decodable {
        let at: Double, end: Double
        let original: String, translation: String, speaker: String
        let names: [String]
        let voices: [String: String]
        let starts: [String: [Double]]?
        let phrases: [String: [String]]?
        let practice: Bool
    }
    let name: String, movie: String, source: String, target: String
    let cues: [Cue]
    static var library: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Sinnoh Studio/Scenes")
    }
    static func read(in folder: URL) throws -> [StudioClip] {
        let url = try asset("Scenes.json", in: folder, limit: 2_000_000)
        let clips = try JSONDecoder().decode([StudioClip].self, from: Data(contentsOf: url))
        guard !clips.isEmpty, clips.count <= 150 else { throw StudioIssue("Choose a folder with a scene list.") }
        for c in clips {
            guard c.source != c.target, StudioLanguage.named(c.source).id == c.source,
                  StudioLanguage.named(c.target).id == c.target, !c.cues.isEmpty, c.cues.count <= 2000,
                  c.name.count < 120 else { throw StudioIssue("Check the language pair and dialogue in this scene.") }
            var last = 0.0
            for row in c.cues {
                guard row.at >= last, row.end > row.at, row.end <= 86400,
                      (1...2000).contains(row.original.count), (1...2000).contains(row.translation.count),
                      row.names.count <= 32, row.names.allSatisfy({ $0.count <= 80 }),
                      row.speaker.count <= 100, row.phrases?.values.allSatisfy({ $0.count <= 6 }) != false
                    else { throw StudioIssue("Check the line order and timing in \(c.name).") }
                last = row.end
            }
        }
        return clips
    }
    static func asset(_ name: String, in folder: URL, limit: Int) throws -> URL {
        guard folder.isFileURL, !name.isEmpty, !name.contains("/"), !name.hasPrefix(".") else {
            throw StudioIssue("Choose a local scene folder.")
        }
        let url = folder.appendingPathComponent(name)
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .volumeIsLocalKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, info.volumeIsLocal == true,
              let size = info.fileSize, size > 0, size <= limit else { throw StudioIssue("Check the files in your scene folder.") }
        return url
    }
}

@MainActor final class StudioScene: ObservableObject {
    let movie = StudioSceneMovie()
    let clips: [StudioClip]
    let folder: URL
    weak var session: StudioSession?
    private let muted: Bool
    @Published private(set) var selected = 0
    @Published private(set) var index = -1
    @Published private(set) var loaded = false
    @Published private(set) var active = false
    @Published var voiceEnabled = true
    @Published var checkpoints = true
    private var visited = Set<Int>()
    private var monitor: Task<Void, Never>?
    private var loading: Task<Void, Never>?
    private var jumping: Task<Void, Never>?
    var clip: StudioClip { clips[selected] }
    private var lineID: UUID?
    var current: StudioClip.Cue? { clip.cues.indices.contains(index) ? clip.cues[index] : nil }

    init(session: StudioSession, folder: URL, muted: Bool) throws {
        self.session = session
        self.muted = muted
        self.folder = folder
        self.clips = try StudioClip.read(in: folder)
    }
    func choose(_ value: Int) {
        guard clips.indices.contains(value) else { return }
        close()
        session?.showSceneLine(nil)
        selected = value
        index = -1
        visited.removeAll()
        loading = Task {
            do {
                let url = try StudioClip.asset(clip.movie, in: folder, limit: 2_000_000_000)
                try await movie.load(url, muted: muted)
                try Task.checkCancellation()
                guard clip.cues.last!.end <= movie.duration + 0.1 else { throw StudioIssue("This movie ends before its dialogue.") }
                loaded = true
            } catch {
                guard !Task.isCancelled else { return }
                session?.errorMessage = error.localizedDescription
            }
        }
    }
    func close() {
        pause()
        loading?.cancel()
        loaded = false
        movie.close()
    }
    func pause() {
        jumping?.cancel()
        jumping = nil
        monitor?.cancel()
        monitor = nil
        active = false
        movie.pause()
    }
    func jump(_ position: Int) {
        guard loaded, clip.cues.indices.contains(position), let session else { return }
        pause()
        session.showSceneLine(nil)
        index = -1
        visited.remove(position)
        let at = clip.cues[position].at
        jumping = Task {
            await movie.seek(at)
            guard !Task.isCancelled else { return }
            resume()
        }
    }
    func resume() {
        guard loaded, !active, let session, !session.listening, !session.transcribing else { return }
        if movie.seconds >= movie.duration - 0.02 { jump(0); return }
        active = true
        movie.volume = session.preferences.gameVolume ?? 0.46
        movie.play()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.active else { break }
                self.advance()
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }
    private func advance() {
        guard let session else { close(); return }
        let t = movie.seconds
        let volume = session.preferences.gameVolume ?? 0.46
        let gain = volume * (session.playing ? 0.34 : 1)
        if movie.volume != gain { movie.volume = gain }
        if let row = current {
            if session.playing && t >= row.end - 0.06 {
                if movie.running { movie.pause() }
                return
            }
            let every = session.preferences.checkpointInterval
            let due = every.map { $0 > 0 && (index+1).isMultiple(of: $0) } ?? row.practice
            if checkpoints && due && !session.playing && !visited.contains(index) && t >= min(row.at+0.8,row.end-0.09) {
                visited.insert(index)
                session.promptPractice()
                if voiceEnabled { session.cueTurn() }
                return
            }
        }
        if t >= movie.duration - 0.01 { pause(); return }
        if !movie.running { movie.play() }
        let next = clip.cues.lastIndex { $0.at <= t + 0.008 } ?? -1
        guard next != index, clip.cues.indices.contains(next) else { return }
        index = next
        let cue = clip.cues[next]
        let line = StudioLine(original: cue.original, translation: cue.translation, source: clip.source, target: clip.target,
                              speaker: cue.speaker, names: cue.names, phrases: cue.phrases)
        lineID = line.id
        session.showSceneLine(line)
        if voiceEnabled { session.playOrder() }
    }
    func voice(for id: UUID, language: String) -> Data? {
        guard id == lineID, let name = current?.voices[language], name.hasSuffix(".wav"),
              let url = try? StudioClip.asset(name, in: folder, limit: 10_000_000) else { return nil }
        return try? Data(contentsOf: url)
    }
    func practiceHere() {
        if current != nil { visited.insert(index) }
        session?.stopAudio()
        session?.promptPractice()
    }
}
