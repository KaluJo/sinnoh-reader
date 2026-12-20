import AppKit
import AVFoundation
import SwiftUI

enum StudioPage: String, CaseIterable, Identifiable {
    case story = "Trail story", custom = "Your own line", live = "Live dialogue", saved = "Saved lines"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .story: return "map"
        case .custom: return "square.and.pencil"
        case .live: return "gamecontroller"
        case .saved: return "bookmark"
        }
    }
}

struct StudioLine: Identifiable, Equatable, Codable {
    var id = UUID()
    var original: String
    var translation: String
    var source: String
    var target: String
    var speaker: String
    var names: [String]
    // Optional fields keep bookmarks from earlier releases readable.
    var english: String?
    var phrases: [String: [String]]?
    var storyTurn: Int?

    var languages: [String] {
        var ids = translation.isEmpty ? [] : [target]
        if source != "en", target != "en", english?.isEmpty == false { ids.append("en") }
        ids.append(source)
        return ids
    }

    // Display order is independent of what gets translated, hidden or scored.
    static func defaultOriginalFirst(source: String, target: String) -> Bool {
        source == "ja" && target == "en"
    }

    func playLanguages(originalFirst: Bool?) -> [String] {
        let sourceOnTop = originalFirst ?? Self.defaultOriginalFirst(source: source, target: target)
        return sourceOnTop ? Array(languages.reversed()) : languages
    }

    func text(for id: String) -> String {
        if id == source { return original }
        if id == target { return translation }
        return id == "en" ? english ?? "" : ""
    }

    func segments(_ id: String) -> [(text: String, group: Int)] {
        if let turn = storyTurn, StudioSample.all.indices.contains(turn) {
            let groups = StudioPhrases.parts(turn: turn, language: id)
            if groups.map(\.text).joined() == text(for: id) { return groups }
        }
        return StudioPhrases.parts(text: text(for: id), groups: phrases?[id] ?? [])
    }

    func sameText(as other: Self) -> Bool {
        source == other.source && target == other.target &&
        original == other.original && translation == other.translation
    }
}

@MainActor final class StudioSession: ObservableObject {
    private let defaults: UserDefaults
    private let readCredential: (StudioService) throws -> String
    private var credentials: [StudioService: String] = [:]

    func updateCredential(_ provider: StudioService, value: String?) {
        credentials[provider] = value?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func credential(_ provider: StudioService) throws -> String {
        if let value = credentials[provider] { return value }
        let value = try readCredential(provider)
        credentials[provider] = value
        return value
    }
    private let preferenceKey = "studio.preferences.v1"
    private let savedKey = "studio.bookmarks.v1"
    @Published private(set) var preferences: StudioPreferences
    @Published private(set) var page: StudioPage = .story
    @Published private(set) var turn = 0
    @Published private(set) var current: StudioLine?
    @Published private(set) var saved: [StudioLine] = []
    @Published private(set) var playing = false
    @Published private(set) var playView = false
    @Published private(set) var speakingLanguage: String?
    var onLayout: ((Bool) -> Void)?
    func setPlayView(_ enabled: Bool) {
        guard playView != enabled else { return }
        playView = enabled
        onLayout?(enabled)
    }

    var history: [StudioLine] {
        switch page {
        case .live:
            if let current, sessionLines.last?.sameText(as: current) != true,
               !sessionLines.contains(where: { $0.id == current.id }) {
                return sessionLines + [current]
            }
            return sessionLines
        case .saved: return saved
        default: return []
        }
    }
    var position: Int? {
        if page == .story { return turn }
        guard let line = current else { return nil }
        return history.firstIndex { $0.id == line.id } ?? history.lastIndex { $0.sameText(as: line) }
    }
    var count: Int { page == .story ? StudioSample.all.count : history.count }
    func step(_ offset: Int) {
        guard let position, (0..<count).contains(position + offset) else { return }
        if page == .story { changeTurn(position + offset) }
        else {
            let destination = history[position + offset]
            if page == .live && history.count > sessionLines.count, let current {
                // Keep the unfinished line reachable when the user goes back mid-translation.
                remember(current)
            }
            review(destination)
        }
    }
    @Published private(set) var translating = false
    @Published private(set) var listening = false
    @Published private(set) var transcribing = false
    @Published private(set) var match: StudioMatch?
    @Published private(set) var following = false
    @Published private(set) var requestCount = 0
    @Published private(set) var sessionLines: [StudioLine] = []
    @Published private(set) var feedURL = StudioFeed.defaultURL
    @Published var answer = ""
    @Published var draft = ""
    @Published var manual = ""
    @Published var ignored = ""
    @Published var errorMessage = ""
    @Published var liveStatus = ""
    @Published var hidden = false
    @Published var practiceHidden = false
    @Published var showPreferences = false
    @Published var capture: Data?
    @Published var imageService = StudioService.openai
    @Published var readingImage = false
    private var captureTask: Task<Void, Never>?
    @Published var settingsTab = 0

    private let audio = StudioAudio()
    private var translationTask: Task<Void, Never>?
    private var soundTask: Task<Void, Never>?
    private var micTask: Task<Void, Never>?
    private var followTask: Task<Void, Never>?
    private var lastEvent: StudioEvent?
    private var translationCache: [CacheKey: Translation] = [:]
    private struct Translation {
        let text: String
        var english: String?
        var phrases: [String: [String]]?
        func applying(to line: StudioLine) -> StudioLine {
            var result = line
            result.translation = text
            result.english = line.english?.isEmpty == false ? line.english : english
            result.phrases = phrases ?? line.phrases
            if line.source != "en", line.target != "en", result.english != english {
                result.phrases?.removeValue(forKey: "en")
            }
            return result
        }
    }
    private let audioCache = NSCache<NSString, NSData>()
    private struct CacheKey: Hashable {
        let text: String
        let source: String
        let target: String
        let service: StudioService
        let model: String
        let aligned: Bool
        let previous: String?
        let game: String
    }

    init(defaults: UserDefaults = .standard, initial: StudioPreferences = StudioPreferences(),
         credential: @escaping (StudioService) throws -> String = StudioKeys.read) {
        self.readCredential = credential
        self.defaults = defaults
        gameURL = defaults.string(forKey: "studio.selectedGame").map { URL(fileURLWithPath: $0) }
        preferences = initial
        if let data = defaults.data(forKey: preferenceKey),
           let decoded = try? JSONDecoder().decode(StudioPreferences.self, from: data), decoded.validated {
            preferences = decoded
        }
        if let data = defaults.data(forKey: savedKey),
           let lines = try? JSONDecoder().decode([StudioLine].self, from: data) {
            saved = lines
        }
        if let gameURL { gameStatus = "Will check \(gameURL.lastPathComponent) on Follow" }
        audioCache.totalCostLimit = 16 * 1024 * 1024
        displayStory()
    }

    var bookmarked: Bool {
        guard let current else { return false }
        return saved.contains { $0.sameText(as: current) }
    }

    func toggleSaved() {
        guard let current, !current.translation.isEmpty else { return }
        if bookmarked {
            saved.removeAll { $0.sameText(as: current) }
            if page == .saved { display(saved.first) }
        } else {
            saved.insert(current, at: 0)
        }
        defaults.set(try? JSONEncoder().encode(saved), forKey: savedKey)
    }

    func changePage(_ next: StudioPage) {
        guard page != next else { return }
        pause()
        page = next
        switch page {
        case .story: displayStory()
        case .saved: display(saved.first)
        case .custom: display(nil)
        case .live: display(sessionLines.last)
        }
    }

    func changeTurn(_ index: Int) {
        guard StudioSample.all.indices.contains(index) else { return }
        turn = index
        displayStory()
    }

    private func displayStory() {
        let row = StudioSample.all[turn]
        display(StudioLine(original: row.line(preferences.source), translation: row.line(preferences.target),
                           source: preferences.source, target: preferences.target, speaker: row.speaker, names: [],
                           english: row.line("en"), storyTurn: turn))
    }

    func openSettings(tab: Int = 0) {
        pause()
        settingsTab = tab
        showPreferences = true
    }

    func apply(_ next: StudioPreferences) {
        guard next.validated else { return }
        pause()
        let pairChanged = next.source != preferences.source || next.target != preferences.target
        if pairChanged || next.translator != preferences.translator || next.prepareNext != preferences.prepareNext {
            predictor.clearHistory()
            preparedHits = 0
        }
        preferences = next
        defaults.set(try? JSONEncoder().encode(next), forKey: preferenceKey)
        showPreferences = false
        if pairChanged {
            manual = ""
            sessionLines = []
            switch page {
            case .story: displayStory()
            case .live, .custom: display(nil)
            case .saved: display(current)
            }
        } else {
            hidden = next.hideMeaning
        }
    }

    func review(_ line: StudioLine) {
        pause()
        display(line)
    }

    private func display(_ line: StudioLine?) {
        stopWork()
        current = line
        answer = ""
        match = nil
        errorMessage = ""
        hidden = preferences.hideMeaning
        practiceHidden = false
    }

    func selectArea() {
        pause()
        errorMessage = ""
        if preferences.translator == .gemini || preferences.translator == .openai {
            imageService = preferences.translator
        }
        captureTask = Task {
            do {
                let png = try await StudioCapture.select()
                guard !Task.isCancelled else { return }
                capture = png
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    func discardArea() {
        captureTask?.cancel()
        captureTask = nil
        readingImage = false
        capture = nil
    }

    func readArea() {
        guard let image = capture, !readingImage else { return }
        let service = imageService
        guard service == .gemini || service == .openai else { return }
        readingImage = true
        errorMessage = ""
        captureTask = Task {
            guard !Task.isCancelled else { return }
            do {
                let key = try credentialForCall(service)
                let result = try await StudioCapture.read(png: image, provider: service.rawValue,
                    key: key, model: preferences.model("translate", service))
                guard !Task.isCancelled else { return }
                try checkDialogue([result])
                display(nil)
                draft = result
                ignored = ""
                manual = ""
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
                readingImage = false
            }
        }
    }

    func useDraft() {
        let names = ignored.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let row = StudioEvent(id: UUID().uuidString, text: draft, speaker: "", names: names, battle: false)
        do {
            try checkDialogue([draft, manual, ignored])
        } catch {
            display(nil)
            errorMessage = error.localizedDescription
            return
        }
        prepare(row, provided: manual, automatic: false)
    }

    private func checkDialogue(_ fields: [String]) throws {
        if fields.contains(where: StudioInputPrivacy.looksPrivate) {
            throw StudioIssue(StudioInputPrivacy.warning)
        }
    }

    private let predictor = StudioPrediction()
    private var gameTask: Task<Void, Never>?
    private var loadedFiles: [StudioGameFile.Stamp] = []
    private var forecast: Task<Translation, Error>?
    private var forecastKey: CacheKey?
    private var forecastMonitor: Task<Void, Never>?
    private var futureVoice: (key: NSString, task: Task<Data, Error>)?
    private var previousLine: String?
    private var activeGame = ""
    @Published private(set) var gameURL: URL?
    @Published private(set) var gameStatus = "Learn from conversations you revisit"
    @Published private(set) var lookAheadStatus = "Waiting for a conversation"
    @Published private(set) var preparedHits = 0

    func chooseGame(_ url: URL?) {
        pause()
        predictor.reset()
        gameURL = url
        if let url { defaults.set(url.path, forKey: "studio.selectedGame") }
        else { defaults.removeObject(forKey: "studio.selectedGame") }
        preparedHits = 0
        if let url {
            gameTask = Task { await refreshGame(url) }
        } else {
            gameStatus = "Learn from conversations you revisit"
        }
    }

    private func refreshGame(_ file: URL) async {
        guard !Task.isCancelled else { return }
        let stamps = StudioGameFile.stamps(file)
        if predictor.lineCount > 0, !stamps.isEmpty, stamps == loadedFiles { return }
        loadedFiles = []
        predictor.reset()
        gameStatus = "Checking \(file.lastPathComponent)…"
        do {
            if file.pathExtension.lowercased() == "json" {
                try await predictor.load(file)
            } else {
                let scenes = try await StudioGameFile.build(file)
                defer { try? FileManager.default.removeItem(at: scenes.deletingLastPathComponent()) }
                try Task.checkCancellation()
                try await predictor.load(scenes)
            }
            guard !Task.isCancelled else { return }
            loadedFiles = stamps
            gameStatus = "\(predictor.game) · \(predictor.lineCount.formatted()) lines"
        } catch {
            guard !Task.isCancelled else { return }
            gameStatus = error.localizedDescription
        }
    }

    private func endForecast(keepAudio: Bool = false) {
        forecast?.cancel()
        forecast = nil
        forecastKey = nil
        forecastMonitor?.cancel()
        forecastMonitor = nil
        if !keepAudio {
            futureVoice?.task.cancel()
            futureVoice = nil
        }
    }

    private func track(_ row: StudioEvent) -> (previous: String?, next: String?) {
        let game = row.game.isEmpty ? (predictor.game.isEmpty ? feedURL.lastPathComponent : predictor.game) : row.game
        if row.battle || game != activeGame {
            previousLine = nil
            activeGame = game
            endForecast()
        }
        lookAheadStatus = row.battle ? "Off in battle" : "Waiting for a clear match"
        guard preferences.prepareNext == true, !row.battle, preferences.translator.hosted,
              row.translations[preferences.target]?.isEmpty != false else {
            endForecast()
            previousLine = nil
            _ = predictor.observe(text: "", game: game, battle: true)
            return (nil, nil)
        }
        let next = predictor.observe(text: row.text, game: game, battle: false)
        let previous = previousLine
        previousLine = row.text
        return (previous, next)
    }

    private func anticipate(_ next: String?, after line: StudioLine, key: CacheKey, config: StudioPreferences) {
        guard following, let next, next != line.original, !Task.isCancelled else { return }
        let key = CacheKey(text: next, source: key.source, target: key.target, service: key.service,
                           model: key.model, aligned: key.aligned, previous: key.aligned ? line.original : nil, game: key.game)
        let voice = config.autoPlay && config.speech.hosted
        // Leave enough room for the visible line's voice and the next real line.
        guard requestCount + (voice ? 3 : 1) < config.requestLimit else {
            lookAheadStatus = "Saving requests for live lines"
            return
        }
        forecastKey = key
        lookAheadStatus = "Preparing the next line…"
        let work = Task { try await translate(key, config: config) }
        forecast = work
        forecastMonitor = Task {
            do {
                let result = try await work.value
                guard !Task.isCancelled, forecastKey == key else { return }
                lookAheadStatus = "Next line ready"
                if voice {
                    let language = config.study
                    let token = soundKey(result.text, language, config)
                    let task = Task { try await fetchVoice(result.text, language, config) }
                    futureVoice = (token, task)
                    _ = try await task.value
                    guard !Task.isCancelled, forecastKey == key else { return }
                    lookAheadStatus = "Next line and voice ready"
                }
            } catch {
                guard !Task.isCancelled, forecastKey == key else { return }
                lookAheadStatus = translationCache[key] == nil ? "Waiting for live dialogue" : "Next line ready"
                endForecast()
            }
        }
    }

    func chooseFeed(_ url: URL) {
        pause()
        predictor.reset()
        preparedHits = 0
        feedURL = url
        if gameURL == nil { gameStatus = "Learn from conversations you revisit" }
        sessionLines = []
        display(nil)
        liveStatus = ""
    }

    func follow() {
        guard page == .live, !following else { return }
        display(nil)
        stopWork()
        following = true
        errorMessage = ""
        liveStatus = "Waiting for dialogue…"
        lastEvent = nil
        let selection = gameTask
        followTask = Task { [weak self] in
            if let self, self.preferences.prepareNext == true, self.preferences.translator.hosted {
                let auto = self.gameURL == nil && self.preferences.useFullDexGame != false &&
                    self.feedURL.standardizedFileURL == StudioFeed.defaultURL.standardizedFileURL
                if let file = self.gameURL ?? (auto ? StudioGameFile.fullDexGame() : nil) {
                    if let selection, !selection.isCancelled {
                        await selection.value
                        if !Task.isCancelled { self.gameTask = nil }
                    } else {
                        await self.refreshGame(file)
                    }
                } else if self.predictor.lineCount > 0 {
                    self.predictor.reset()
                    self.gameStatus = "Learn from conversations you revisit"
                }
            }
            var candidate: StudioEvent?
            var since = ContinuousClock.now
            while !Task.isCancelled {
                guard let self, self.following else { return }
                do {
                    let event = try StudioFeed.read(self.feedURL)
                    if event != candidate {
                        // Reject before storing, predicting or handing any of this
                        // line to the next request as conversation context.
                        if let event {
                            try self.checkDialogue([event.text, event.speaker] + event.names + Array(event.translations.values))
                        }
                        candidate = event
                        since = .now
                        self.stopWork()
                        self.lastEvent = nil
                        if let event {
                            let gameChanged = !event.game.isEmpty && self.activeGame != event.game
                            if gameChanged || event.battle || event.translations[self.preferences.target]?.isEmpty == false {
                                self.endForecast()
                                self.previousLine = nil
                                _ = self.predictor.observe(text: "", game: self.activeGame, battle: true)
                            } else if event.text != self.forecastKey?.text { self.endForecast() }
                        } else if self.forecastKey != nil {
                            // Keep a finished result through the blank between bubbles.
                            // Do not start more paid work after a line closes.
                            self.forecastMonitor?.cancel()
                            self.forecast?.cancel()
                            self.futureVoice?.task.cancel()
                            self.futureVoice = nil
                            if let key = self.forecastKey, self.translationCache[key] == nil { self.endForecast() }
                        }
                        self.liveStatus = event == nil ? "Waiting for dialogue…" : "Reading…"
                    }
                    if let row = candidate, row != self.lastEvent,
                       ContinuousClock.now - since >= .seconds(self.preferences.settle) {
                        self.lastEvent = row
                        let context = self.track(row)
                        if row.battle && self.preferences.skipBattles {
                            self.liveStatus = "Skipping battle dialogue"
                        } else {
                            self.liveStatus = "Following"
                            self.prepare(row, provided: row.translations[self.preferences.target] ?? "",
                                         automatic: true, previous: context.previous, next: context.next)
                        }
                    }
                } catch {
                    self.pause()
                    self.errorMessage = error.localizedDescription
                    return
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    private func prepare(_ row: StudioEvent, provided: String, automatic: Bool, previous: String? = nil, next: String? = nil) {
        let text = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let supplied = provided.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 2000, supplied.count <= 2000 else {
            errorMessage = "Enter a line of up to 2,000 characters."
            return
        }
        let config = preferences
        let service = config.translator
        let model = config.model("translate", service)
        let aligned = (config.phraseMatches ?? true) && !row.battle
        let key = CacheKey(text: text, source: config.source, target: config.target, service: service, model: model,
                           aligned: aligned, previous: aligned ? previous : nil, game: automatic ? activeGame : "")
        let line = StudioLine(original: text, translation: supplied, source: config.source, target: config.target,
                              speaker: row.speaker, names: row.names, english: row.translations["en"], phrases: row.phrases)
        let expected = key == forecastKey && supplied.isEmpty
        let pending = expected ? forecast : nil
        if expected { forecast = nil } // Transfer ownership to the visible line.
        endForecast(keepAudio: expected)
        display(line)
        func finish(_ result: Translation) {
            accept(result.applying(to: line), automatic: automatic)
            if automatic { anticipate(next, after: line, key: key, config: config) }
        }
        if !supplied.isEmpty {
            accept(line, automatic: automatic)
        } else if service == .manual {
            if automatic { remember(line) }
            else { errorMessage = "Fill in the translation or choose a translation service in Settings." }
        } else if let cached = translationCache[key] {
            if expected {
                preparedHits += 1
                lookAheadStatus = "Used the prepared line"
            }
            finish(cached)
        } else {
            translating = true
            translationTask = Task {
                defer { if !Task.isCancelled { translating = false } }
                do {
                    let result: Translation
                    if let pending {
                        result = try await withTaskCancellationHandler {
                            try await pending.value
                        } onCancel: { pending.cancel() }
                    } else {
                        result = try await translate(key, config: config)
                    }
                    guard !Task.isCancelled, current?.id == line.id else { return }
                    finish(result)
                } catch {
                    guard !Task.isCancelled else { return }
                    if automatic { pause() }
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func translate(_ key: CacheKey, config: StudioPreferences) async throws -> Translation {
        try Task.checkCancellation()
        try checkDialogue([key.text, key.previous ?? ""])
        if let result = translationCache[key] { return result }
        let credential = try credentialForCall(key.service)
        let result: Translation
        if key.aligned {
            let response = try await StudioProviders.translateAligned(text: key.text, from: config.original.translationName,
                to: config.study.translationName, provider: key.service.rawValue, key: credential, model: key.model,
                previous: key.previous)
            var groups = [config.source: response.originalGroups, config.target: response.targetGroups]
            if config.source != "en", config.target != "en" { groups["en"] = response.englishGroups }
            result = Translation(text: response.translation, english: response.english, phrases: groups)
        } else {
            let value = try await StudioProviders.translate(text: key.text, from: config.original.translationName,
                to: config.study.translationName, provider: key.service.rawValue, key: credential, model: key.model)
            result = Translation(text: value)
        }
        try Task.checkCancellation()
        guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, result.text.count <= 4000 else {
            throw StudioIssue("The translation was empty or too long. Try a shorter line.")
        }
        // A translator's output may be read aloud by a different provider.
        try checkDialogue([result.text, result.english ?? ""])
        if translationCache.count >= 250 { translationCache.removeAll(keepingCapacity: true) }
        translationCache[key] = result
        return result
    }

    private func soundKey(_ text: String, _ language: StudioLanguage, _ config: StudioPreferences) -> NSString {
        [config.speech.rawValue, config.region, config.model("speak", config.speech), language.id, config.voiceID(language.id), text]
            .map { "\($0.utf8.count):\($0)" }.joined() as NSString
    }

    private func fetchVoice(_ text: String, _ language: StudioLanguage, _ config: StudioPreferences) async throws -> Data {
        try Task.checkCancellation()
        try checkDialogue([text])
        let token = soundKey(text, language, config)
        if let cached = audioCache.object(forKey: token) { return cached as Data }
        let credential = try credentialForCall(config.speech)
        let bytes = try await StudioProviders.synthesize(text: text, locale: language.locale, provider: config.speech.rawValue,
            key: credential, model: config.model("speak", config.speech), voice: config.voiceID(language.id), region: config.region)
        try Task.checkCancellation()
        audioCache.setObject(bytes as NSData, forKey: token, cost: bytes.count)
        return bytes
    }

    private func remember(_ line: StudioLine) {
        if sessionLines.last?.sameText(as: line) == true {
            sessionLines[sessionLines.count - 1] = line
        } else {
            sessionLines.append(line)
            if sessionLines.count > 100 { sessionLines.removeFirst() }
        }
    }

    private func accept(_ line: StudioLine, automatic: Bool) {
        current = line
        if automatic {
            remember(line)
            if preferences.autoPlay { play() }
        }
    }

    func copyLiveToDraft() {
        guard let current else { return }
        draft = current.original
        manual = current.translation
        ignored = current.names.joined(separator: ", ")
        changePage(.custom)
    }

    private func credentialForCall(_ provider: StudioService) throws -> String {
        try Task.checkCancellation()
        guard requestCount < preferences.requestLimit else {
            throw StudioIssue("You’ve reached this session’s request limit. Raise it in Settings or reopen Studio.")
        }
        let key = try credential(provider)
        requestCount += 1
        return key
    }

    func play(original: Bool = false, slowly: Bool = false) {
        guard let line = current else { return }
        play(language: original ? line.source : line.target, slowly: slowly)
    }

    func play(language id: String, phrase: String? = nil, slowly: Bool = false) {
        guard !listening, !transcribing, let line = current, line.languages.contains(id) else { return }
        let full = line.text(for: id)
        let text = (phrase ?? full).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, full.contains(text), phrase == nil || text.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        stopAudio()
        // Older bookmarks predate the input checks. Protect partial replays too.
        do {
            try checkDialogue([full, text])
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let config = preferences
        let language = StudioLanguage.named(id)
        speakingLanguage = id
        let voice = config.voiceID(language.id)
        let levels = config.voice(language.id)
        let speed = max(0.5, levels.speed * (slowly ? 0.75 : 1))
        let service = config.speech
        let prepared = futureVoice?.key == soundKey(text, language, config) ? futureVoice?.task : nil
        if prepared != nil { futureVoice = nil }
        playing = true
        errorMessage = ""
        soundTask = Task {
            guard !Task.isCancelled, current?.id == line.id else {
                // This request already left futureVoice, but cancellation can
                // happen before the handler around prepared.value is installed.
                prepared?.cancel()
                return
            }
            let finished: () -> Void = { [weak self] in
                self?.playing = false
                self?.speakingLanguage = nil
            }
            do {
                if service == .system {
                    try audio.say(text, locale: language.locale, voice: voice, rate: speed, volume: levels.volume, finished: finished)
                } else {
                    let bytes: Data
                    if let prepared {
                        bytes = try await withTaskCancellationHandler {
                            try await prepared.value
                        } onCancel: { prepared.cancel() }
                    } else {
                        bytes = try await fetchVoice(text, language, config)
                    }
                    try Task.checkCancellation()
                    try audio.play(bytes, rate: speed, volume: levels.volume, finished: finished)
                }
            } catch {
                guard !Task.isCancelled else { return }
                playing = false
                speakingLanguage = nil
                if following { pause() }
                errorMessage = error.localizedDescription
            }
        }
    }

    func check(_ text: String) {
        guard let line = current, !line.translation.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard text.count <= 4000 else { errorMessage = "Keep your answer under 4,000 characters."; return }
        if following { pause() }
        answer = text
        match = StudioMatch(target: line.translation, heard: text, ignoring: line.names)
        practiceHidden = false
        errorMessage = ""
    }

    func resetAnswer() {
        match = nil
        answer = ""
        errorMessage = ""
    }

    func beginRecording() {
        guard let line = current, !line.translation.isEmpty, preferences.recognition.hosted else { return }
        pause()
        resetAnswer()
        transcribing = true
        micTask = Task {
            guard !Task.isCancelled, current?.id == line.id else { return }
            do {
                guard requestCount < preferences.requestLimit else { throw StudioIssue("Raise the request limit in Settings before recording.") }
                _ = try credential(preferences.recognition)
                let permitted = await AVCaptureDevice.requestAccess(for: .audio)
                guard !Task.isCancelled else { return }
                guard permitted else { throw StudioIssue("Allow microphone access in System Settings → Privacy & Security → Microphone.") }
                try audio.startRecording()
                transcribing = false
                listening = true
                try await Task.sleep(for: .seconds(55))
                if !Task.isCancelled && listening { finishRecording() }
            } catch {
                guard !Task.isCancelled else { return }
                stopAudio()
                errorMessage = error.localizedDescription
            }
        }
    }

    func finishRecording() {
        guard let line = current, listening else { return }
        micTask?.cancel()
        listening = false
        transcribing = true
        let service = preferences.recognition
        micTask = Task {
            guard !Task.isCancelled, current?.id == line.id else { return }
            defer { if !Task.isCancelled { transcribing = false } }
            do {
                let wav = try audio.recording()
                let credential = try credentialForCall(service)
                let transcript = try await StudioProviders.transcribe(wav: wav,
                    locale: StudioLanguage.named(line.target).locale, provider: service.rawValue,
                    key: credential, model: preferences.model("listen", service), region: preferences.region,
                    targetHasDigits: line.translation.unicodeScalars.contains { $0.properties.generalCategory == .decimalNumber })
                guard !Task.isCancelled, current?.id == line.id else { return }
                guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw StudioIssue("I didn’t catch that. Check the input level and try again.")
                }
                check(transcript)
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    func stopAudio() {
        soundTask?.cancel()
        micTask?.cancel()
        audio.stop()
        playing = false
        speakingLanguage = nil
        listening = false
        transcribing = false
    }

    private func stopWork() {
        discardArea()
        translationTask?.cancel()
        translating = false
        stopAudio()
    }

    func pause() {
        gameTask?.cancel()
        gameTask = nil
        endForecast()
        previousLine = nil
        lookAheadStatus = "Waiting for a conversation"
        _ = predictor.observe(text: "", game: activeGame, battle: true)
        followTask?.cancel()
        followTask = nil
        following = false
        liveStatus = ""
        stopWork()
    }
}
