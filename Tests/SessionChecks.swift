import Foundation

@main @MainActor
struct SessionChecks {
    static func main() async throws {
        let suite = "studio.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        var preferences = StudioPreferences()
        preferences.source = "ja"
        preferences.target = "ko"
        preferences.translator = .manual
        preferences.recognition = .typed
        preferences.autoPlay = false
        preferences.settle = 0.45
        let session = StudioSession(defaults: defaults, initial: preferences)
        defer { session.pause() }
        checkStory(session, defaults: defaults)
        checkPractice(session, defaults: defaults)
        try await checkLive(session, file: directory.appendingPathComponent("dialogue.json"))
        precondition(session.requestCount == 0 && !session.playing && !session.listening)
        print("Passed language swaps, preferences, saved lines, typed practice, live dialogue changes and pause.")
    }

    private static func checkStory(_ session: StudioSession, defaults: UserDefaults) {
        let sample = StudioSample.all[1]
        session.changeTurn(1)
        precondition(session.current?.original == sample.line("ja"))
        precondition(session.current?.translation == sample.line("ko"))
        session.toggleSaved()
        let saved = session.current!
        var settings = session.preferences
        settings.voices["ja"] = StudioVoice(speed: 0.75, volume: 0.4, size: 42, ids: ["system": "sample-a"])
        settings.voices["ko"] = StudioVoice(speed: 1.25, volume: 0.7, size: 28, ids: ["system": "sample-b"])
        settings.hideMeaning = true
        (settings.target, settings.source) = (settings.source, settings.target)
        session.apply(settings)
        precondition(session.turn == 1 && session.hidden && !session.bookmarked)
        precondition(session.current?.original == saved.translation && session.current?.translation == saved.original)
        let restored = StudioSession(defaults: defaults)
        precondition(restored.preferences == settings)
        precondition(restored.preferences.voiceID(settings.target) == "sample-a")
        precondition(restored.preferences.voiceID(settings.source) == "sample-b")
        precondition(restored.saved == [saved])

        var invalid = settings
        invalid.target = invalid.source
        session.apply(invalid)
        precondition(session.preferences == settings)
        session.changePage(.saved)
        precondition(session.current == saved && session.bookmarked)
        session.toggleSaved()
        precondition(session.current == nil && StudioSession(defaults: defaults).saved.isEmpty)
    }

    private static func checkPractice(_ session: StudioSession, defaults: UserDefaults) {
        var settings = session.preferences
        settings.source = "en"
        settings.target = "sv"
        session.apply(settings)
        session.changePage(.custom)
        session.draft = "  Aki, count to ten. "
        session.ignored = " Aki,  , Mio "
        session.manual = " Aki, en två tre fyra fem sex sju åtta nio tio. "
        session.useDraft()
        let line = session.current!
        precondition(line.names == ["Aki", "Mio"] && line.original == "Aki, count to ten.")
        session.practiceHidden = true
        session.check("en två tre fyra fem sex sju åtta nio")
        precondition(!session.practiceHidden && session.match?.canScore == true)
        precondition(session.preferences.threshold == 90 && session.match?.percent == session.preferences.threshold)
        session.check("Aki, en två tre fyra fem sex sju åtta")
        precondition(session.match?.percent == 80)
        session.check("Aki")
        precondition(session.match?.percent == 0)
        session.resetAnswer()
        precondition(session.match == nil && session.answer.isEmpty)
        session.toggleSaved()
        session.draft = "Aki!"
        session.manual = "Aki!"
        session.useDraft()
        session.check("Aki!")
        precondition(session.match?.canScore == false)
        session.manual = ""
        session.useDraft()
        precondition(!session.errorMessage.isEmpty && session.match == nil)
        session.toggleSaved()
        let restored = StudioSession(defaults: defaults)
        restored.changePage(.saved)
        precondition(restored.saved == [line] && restored.current == line)
        restored.check("en två tre fyra fem sex sju åtta nio tio")
        precondition(restored.match?.percent == 100)
    }

    private static func checkLive(_ session: StudioSession, file: URL) async throws {
        func write(_ id: String, _ text: String, _ translation: String, battle: Bool = false) throws {
            let row: [String: Any] = [
                "version": 1, "id": id, "text": text, "speaker": "Scout", "names": ["Aki"],
                "battle": battle, "translations": ["sv": translation, "ko": "안녕!"]
            ]
            try JSONSerialization.data(withJSONObject: row).write(to: file, options: .atomic)
        }
        session.changePage(.live)
        session.chooseFeed(file)
        try write("fleeting", "Wait!", "Vänta!")
        session.follow()
        try await until { session.liveStatus == "Reading…" }
        try write("stable", "Aki, come here.", "Aki, kom hit.")
        try await until { session.current?.original == "Aki, come here." }
        let first = session.current!
        precondition(first.translation == "Aki, kom hit." && first.names == ["Aki"] && first.speaker == "Scout")
        precondition(session.sessionLines == [first])
        try write("skip", "Run!", "Spring!", battle: true)
        try await until { session.liveStatus == "Skipping battle dialogue" }
        precondition(session.sessionLines == [first] && session.following)
        try write("next", "Which way?", "Vilket håll?")
        try await until { session.sessionLines.count == 2 }
        precondition(session.sessionLines.last?.translation == "Vilket håll?")
        session.review(first)
        precondition(!session.following && session.current == first)
        session.copyLiveToDraft()
        precondition(session.page == .custom && session.ignored == "Aki")
        session.useDraft()
        session.check("Kom hit.")
        precondition(session.current?.sameText(as: first) == true && session.match?.percent == 100)

        session.changePage(.live)
        try write("pending", "Hurry!", "Skynda dig!")
        session.follow()
        try await until { session.liveStatus == "Reading…" }
        session.pause()
        try write("paused", "Look up!", "Titta upp!")
        try await Task.sleep(for: .milliseconds(850))
        precondition(!session.following && session.liveStatus.isEmpty && session.errorMessage.isEmpty)
        precondition(session.current == nil && session.sessionLines.count == 2)
        precondition(!session.translating && !session.transcribing)

        var settings = session.preferences
        settings.skipBattles = false
        session.apply(settings)
        try write("allowed", "Run!", "Spring!", battle: true)
        session.follow()
        try await until { session.current?.translation == "Spring!" }
        session.check("Spring!")
        precondition(!session.following && session.match?.percent == 100)
    }

    private static func until(line: UInt = #line, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() && .now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        precondition(condition(), "Timed out waiting for dialogue", line: line)
    }
}
