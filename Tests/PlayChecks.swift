import Foundation

/// Exercises the same session used by the compact window, with no live account or running game.
@main @MainActor
struct PlayChecks {
    static func main() async throws {
        let suite = "studio.play.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        var config = StudioPreferences()
        config.source = "de"
        config.target = "ja"
        config.translator = .manual
        config.recognition = .typed
        config.autoPlay = false
        config.settle = 0
        let session = StudioSession(defaults: defaults, initial: config)
        defer { session.pause() }
        checkEditionsAndDisplay()
        checkStory(session)
        try await checkNavigation(session, file: folder.appendingPathComponent("Dialogue.json"))
        checkBookmarks(session, defaults: defaults)
        precondition(session.requestCount == 0 && !session.playing && !session.listening)
        print("Passed Play view language order, phrase matching, history, bookmarks and layout changes.")
    }

    private static func checkEditionsAndDisplay() {
        let editions = StudioEdition.all
        precondition(editions.map(\.id) == ["ja", "en", "fr", "de", "it", "ko", "es"])
        for edition in editions {
            precondition(StudioLanguage.named(edition.id).id == edition.id)
            precondition((edition.black == edition.white) == ["ja", "ko"].contains(edition.id))
            for url in [edition.platinum, edition.black, edition.white] {
                precondition(url.scheme == "https" && url.query == nil && url.user == nil)
                precondition(["www.pokemon.co.jp", "pokemonkorea.co.kr", "www.nintendo.com"].contains(url.host ?? ""))
            }
        }
        let line = StudioLine(original: "地図は読める？", translation: "Can you read the map?",
                              source: "ja", target: "en", speaker: "", names: [])
        precondition(line.playLanguages(originalFirst: nil) == ["ja", "en"])
        precondition(line.playLanguages(originalFirst: false) == ["en", "ja"])
        precondition(line.playLanguages(originalFirst: true) == ["ja", "en"])
        precondition(line.languages == ["en", "ja"] && line.text(for: "ja") == line.original)
        var pending = line
        pending.translation = ""
        precondition(pending.playLanguages(originalFirst: false) == ["ja"])
        pending.target = "ko"
        pending.translation = "지도 볼 줄 알아?"
        pending.english = line.translation
        precondition(pending.playLanguages(originalFirst: true) == ["ja", "en", "ko"])
        precondition(pending.playLanguages(originalFirst: nil) == ["ko", "en", "ja"])
    }

    private static func checkStory(_ session: StudioSession) {
        var changes = [Bool]()
        session.onLayout = { changes.append($0) }
        defer { session.onLayout = nil }
        let original = session.current!
        session.setPlayView(true)
        session.setPlayView(true)
        session.step(-1)
        precondition(session.position == 0 && session.current == original)
        precondition(original.languages == ["ja", "en", "de"])
        precondition(original.text(for: "en") == StudioSample.all[0].line("en"))
        session.practiceHidden = true
        session.answer = "First try"
        session.setPlayView(false)
        session.setPlayView(true)
        precondition(changes == [true, false, true] && session.playView)
        precondition(session.current == original && session.practiceHidden && session.answer == "First try")
        session.step(1)
        precondition(session.position == 1 && !session.practiceHidden && session.answer.isEmpty)
        session.changeTurn(session.count - 1)
        session.step(1)
        precondition(session.position == session.count - 1)
        session.changeTurn(0)

        let baseline = session.preferences
        for (source, target) in [("en", "ja"), ("de", "en")] {
            var settings = baseline
            settings.source = source
            settings.target = target
            session.apply(settings)
            let row = session.current!
            precondition(row.languages == [target, source])
            precondition(row.text(for: "en") == StudioSample.all[0].line("en"))
        }
        session.apply(baseline)
    }

    private static func checkNavigation(_ session: StudioSession, file: URL) async throws {
        let first: [String: Any] = [
            "version": 1, "id": "map", "text": "Pia, kannst du die Karte lesen?",
            "speaker": "Scout", "names": ["Pia", "ピア"],
            "translations": ["ja": "ピア、地図は読める？", "en": "Pia, can you read the map?"],
            "phrases": [
                "de": ["Pia", "kannst du", "die Karte", "lesen"],
                "en": ["Pia", "can you", "the map", "read"],
                "ja": ["ピア", "", "地図は", "読める"]
            ]
        ]
        try JSONSerialization.data(withJSONObject: first).write(to: file, options: .atomic)
        session.changePage(.live)
        session.chooseFeed(file)
        session.follow()
        try await until { session.count == 1 }
        let row = session.current!
        precondition(row.languages == ["ja", "en", "de"] && session.position == 0)
        for (language, word) in [("de", "die Karte"), ("ja", "地図は"), ("en", "the map")] {
            let pieces = row.segments(language)
            precondition(pieces.map(\.text).joined() == row.text(for: language))
            precondition(pieces.first { $0.text == word }?.group == 2)
        }
        precondition(row.segments("en").filter { $0.group >= 0 }.map(\.group) == [0, 1, 3, 2])
        precondition(row.segments("ja").filter { $0.group >= 0 }.map(\.group) == [0, 2, 3])
        session.toggleSaved()
        let next: [String: Any] = [
            "version": 1, "id": "boat", "text": "Da ist das Boot!", "translations": ["ja": "船が来た！"]
        ]
        try JSONSerialization.data(withJSONObject: next).write(to: file, options: .atomic)
        try await until { session.count == 2 }
        let last = session.current!
        precondition(last.languages == ["ja", "de"] && last.segments("ja").isEmpty)
        precondition(session.position == 1 && session.following)
        session.toggleSaved()
        session.step(-1)
        precondition(session.current == row && session.position == 0 && !session.following)
        session.check("地図は読める？")
        precondition(session.match?.percent == 100)
        session.step(1)
        precondition(session.current == last && session.position == 1 && session.match == nil)
        session.step(1)
        precondition(session.current == last && !session.following)
        session.follow()
        try await until { session.current?.sameText(as: last) == true }
        precondition(session.count == 2 && session.position == 1)
        let manual: [String: Any] = ["version": 1, "id": "missing", "text": "Was jetzt?"]
        try JSONSerialization.data(withJSONObject: manual).write(to: file, options: .atomic)
        try await until { session.current?.original == "Was jetzt?" }
        precondition(session.count == 3 && session.position == 2)
        session.step(-1)
        precondition(!session.following && session.current?.sameText(as: last) == true)
        session.step(1)
        precondition(session.current?.original == "Was jetzt?" && session.current?.translation == "")
        session.pause()
    }

    private static func checkBookmarks(_ session: StudioSession, defaults: UserDefaults) {
        let restored = StudioSession(defaults: defaults)
        restored.changePage(.saved)
        restored.setPlayView(true)
        precondition(restored.count == 2 && restored.position == 0)
        restored.step(1)
        precondition(restored.current == session.history.first && restored.position == 1)
        precondition(restored.current?.languages == ["ja", "en", "de"])
        precondition(restored.current?.segments("en").contains { $0.text == "the map" && $0.group == 2 } == true)
        restored.toggleSaved()
        precondition(restored.count == 1 && restored.position == 0)
        restored.toggleSaved()
        precondition(restored.count == 0 && restored.position == nil)
        restored.step(-1)
        restored.step(1)
        precondition(restored.current == nil)
    }

    private static func until(line: UInt = #line, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() && .now < deadline { try await Task.sleep(for: .milliseconds(15)) }
        precondition(condition(), "Timed out waiting for a live line", line: line)
    }
}
