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

    private let audio: StudioAudioDevice
    var audioLabel: String? { audio.inputLabel }
    private var realtime: StudioRealtime?
    private var attempt = UUID()
    private var autoFinish: Task<Void, Never>?
    private var previousMatch: StudioMatch?
    private var lastTake: Data?
    private var pendingTake: Data?
    private var beforeAttempt = ""
    private var eligibleLines = 0
    private var lastCounted: String?
    @Published private(set) var checkpoint = false
    @Published private(set) var playingTake = false
    @Published private(set) var playingPrompt = false
    @Published private(set) var micLevel: Double = 0
    @Published private(set) var stage: Int = 0
    private(set) var spokenText: String?
    var systemWordRange: Range<Int>? { audio.playbackRange }
    private(set) var speakingStarts: [Double]?
    var playbackSeconds: Double? { audio.playbackPosition }
    @Published private(set) var game: StudioGame?
    @Published private(set) var scene: StudioScene?
    @Published var repeatLine = false
    var hasTake: Bool { lastTake != nil }
    var practiceLanguage: String {
        guard let line = current else { return preferences.target }
        let original = game?.original ?? preferences.practiceOriginal ?? (scene != nil && line.target == "en")
        return original ? line.source : line.target
    }
    var practiceText: String { current?.text(for: practiceLanguage) ?? "" }
    var passed: Bool {
        guard let match, !listening, !transcribing else { return false }
        return !match.canScore || match.percent >= preferences.threshold
    }
    var order: [String] {
        guard let line = current else { return [] }
        let mode = preferences.playbackOrder ?? (game != nil ? .originalFirst : (scene == nil ? .practice : .original))
        return mode.sequence(line.source, line.target).filter { !line.text(for: $0).isEmpty }
    }
    var voiceProgress: Double? {
        guard let at = audio.playbackPosition, let total = audio.playbackDuration, total > 0 else { return nil }
        return min(1, max(0, at/total))
    }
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
    private let audioCache = NSCache<NSString, StudioProviders.Spoken>()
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
         audio: StudioAudioDevice? = nil,
         credential: @escaping (StudioService) throws -> String = StudioKeys.read) {
        self.audio = audio ?? StudioAudio()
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
        if game != nil { closeGame() }
        if scene != nil { closeScene() }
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

    private var returnLine: StudioLine?

    func openGame(sample: (() async throws -> CGImage)? = nil) {
        guard game == nil else { return }
        if scene != nil { closeScene() }
        pause()
        returnLine = current
        display(nil)
        setPlayView(false)
        game = StudioGame(session: self, sample: sample)
    }

    func closeGame() {
        guard game != nil else { return }
        game?.close()
        game = nil
        display(returnLine)
        returnLine = nil
    }

    func readGame(_ png: Data, from: String, to: String, using provider: StudioService) async throws -> StudioBubble? {
        let key = try credentialForCall(provider)
        return try await StudioBubble.read(png, from: from, to: to, provider: provider, key: key,
                                           model: preferences.model("translate", provider))
    }

    func showGameLine(_ line: StudioLine?, aloud: Bool = false, prompt: Bool = false) {
        display(line)
        guard line != nil else { return }
        if aloud { playOrder(prompt: prompt) }
        else if prompt { promptPractice() }
    }

    func openScene(folder: URL = StudioClip.library, muted: Bool = false) {
        do {
            let next = try StudioScene(session: self, folder: folder, muted: muted)
            pause()
            if scene == nil { returnLine = current }
            scene?.close()
            scene = next
            setPlayView(false)
            next.choose(0)
        } catch { errorMessage = error.localizedDescription }
    }

    func closeScene() {
        scene?.close()
        scene = nil
        display(returnLine)
        returnLine = nil
    }

    func showSceneLine(_ line: StudioLine?) { display(line) }

    func setSceneOptions(order: StudioOrder? = nil, original: Bool? = nil, volume: Double? = nil,
                         language: String? = nil, speed: Double? = nil, voiceLevel: Double? = nil) {
        guard scene != nil, !listening, !transcribing else { return }
        var next = preferences
        if let order { next.playbackOrder = order }
        if let original { next.practiceOriginal = original; resetAnswer() }
        if let volume { next.gameVolume = volume }
        if let language {
            if let speed { next.voices[language, default: StudioVoice()].speed = speed }
            if let voiceLevel { next.voices[language, default: StudioVoice()].volume = voiceLevel }
        }
        guard next.validated else { return }
        preferences = next
        defaults.set(try? JSONEncoder().encode(next), forKey: preferenceKey)
    }

    func apply(_ next: StudioPreferences) {
        guard next.validated else { return }
        pause()
        let pairChanged = next.source != preferences.source || next.target != preferences.target
        if pairChanged && scene != nil { closeScene() }
        if pairChanged || next.translator != preferences.translator || next.prepareNext != preferences.prepareNext {
            predictor.clearHistory()
            preparedHits = 0
        }
        if pairChanged || next.practiceOriginal != preferences.practiceOriginal || next.checkpointInterval != preferences.checkpointInterval {
            resetAnswer()
            checkpoint = false
            eligibleLines = 0
            lastCounted = nil
        }
        preferences = next
        defaults.set(try? JSONEncoder().encode(next), forKey: preferenceKey)
        showPreferences = false
        if pairChanged {
            if game != nil { closeGame() }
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
        checkpoint = false
        repeatLine = false
        lastTake = nil
        previousMatch = nil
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
    private var futureVoice: (key: NSString, task: Task<StudioProviders.Spoken, Error>)?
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
        lastCounted = nil
        eligibleLines = 0
        predictor.reset()
        preparedHits = 0
        feedURL = url
        if gameURL == nil { gameStatus = "Learn from conversations you revisit" }
        sessionLines = []
        display(nil)
        liveStatus = ""
    }

    func follow(resuming: Bool = false) {
        guard page == .live, !following else { return }
        if !resuming { display(nil) }
        stopWork()
        following = true
        errorMessage = ""
        liveStatus = resuming ? "Following" : "Waiting for dialogue…"
        if !resuming { lastEvent = nil }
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
            var candidate: StudioEvent? = resuming ? self?.lastEvent : nil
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

    private func fetchVoice(_ text: String, _ language: StudioLanguage, _ config: StudioPreferences) async throws -> StudioProviders.Spoken {
        try Task.checkCancellation()
        try checkDialogue([text])
        let token = soundKey(text, language, config)
        if let cached = audioCache.object(forKey: token) { return cached }
        let credential = try credentialForCall(config.speech)
        let bytes = try await StudioProviders.timedSpeech(text: text, locale: language.locale, provider: config.speech.rawValue,
            key: credential, model: config.model("speak", config.speech), voice: config.voiceID(language.id), region: config.region)
        try Task.checkCancellation()
        audioCache.setObject(bytes, forKey: token, cost: bytes.audio.count + (bytes.starts?.count ?? 0) * 8)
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
            let frequency = preferences.checkpointInterval ?? 0
            var due = false
            if let row = lastEvent, !row.battle, !line.translation.isEmpty, frequency > 0,
               row.id != lastCounted, line.original.contains(where: \.isLetter) {
                lastCounted = row.id
                eligibleLines += 1
                if eligibleLines >= frequency { eligibleLines = 0; due = true }
            }
            if preferences.autoPlay {
                if due { pause() }
                playOrder(prompt: due)
            }
            else if due { promptPractice() }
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

    func promptPractice() {
        guard current != nil else { return }
        if following { pause() }
        game?.stop()
        scene?.pause()
        checkpoint = true
        practiceHidden = false
        hidden = false
    }

    func continuePlaying() {
        stopAudio()
        checkpoint = false
        if let game { game.resumeAfterPractice() }
        else if let scene { scene.resume() }
        else if page == .live && !following { follow(resuming: true) }
    }

    func cueTurn() {
        guard let scene, !playing, !listening, !transcribing,
              let file = try? StudioClip.asset("Your turn.wav", in: scene.folder, limit: 1_000_000),
              let bytes = try? Data(contentsOf: file) else { return }
        do {
            playing = true
            playingPrompt = true
            try audio.play(bytes, rate: 1, volume: preferences.voice(practiceLanguage).volume) { [weak self] in
                self?.playingPrompt = false
                self?.playing = false
            }
        } catch { stopAudio() }
    }

    func playOrder(prompt: Bool = false) {
        guard !listening, !transcribing, let line = current, !order.isEmpty else { return }
        let keys = order
        func next(_ index: Int) {
            guard current?.id == line.id else { return }
            let repeated = index == 2 ? preferences.repeatSpeed : nil
            play(language: keys[index], speedOverride: repeated, number: index + 1) { [weak self] in
                guard let self, self.current?.id == line.id else { return }
                if index + 1 == keys.count && !self.repeatLine {
                    if prompt { self.promptPractice() }
                    return
                }
                self.playing = true
                self.soundTask = Task {
                    try? await Task.sleep(for: .milliseconds(index + 1 == keys.count ? 650 : 220))
                    guard !Task.isCancelled, self.current?.id == line.id else { return }
                    next((index + 1) % keys.count)
                }
            }
        }
        next(0)
    }

    func play(original: Bool = false, slowly: Bool = false) {
        guard let line = current else { return }
        if !original && !slowly { playOrder() }
        else { play(language: original ? line.source : practiceLanguage, slowly: slowly) }
    }

    func play(language id: String, phrase: String? = nil, slowly: Bool = false,
              speedOverride: Double? = nil, number: Int = 0, after: (() -> Void)? = nil) {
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
        var config = preferences
        if config.speech == .elevenlabs, let assigned = game?.cast[line.speaker] {
            config.voices[id, default: StudioVoice()].ids[StudioService.elevenlabs.rawValue] = assigned
        }
        let language = StudioLanguage.named(id)
        speakingLanguage = id
        spokenText = text
        stage = number
        let voice = config.voiceID(language.id)
        let levels = config.voice(language.id)
        let speed = speedOverride ?? max(0.5, levels.speed * (slowly ? 0.75 : 1))
        let service = config.speech
        let prepared = futureVoice?.key == soundKey(text, language, config) ? futureVoice?.task : nil
        if prepared != nil { futureVoice = nil }
        playing = true
        errorMessage = ""
        let recording = phrase == nil ? scene?.voice(for: line.id, language: id) : nil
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
                self?.stage = 0
                after?()
            }
            do {
                if scene != nil {
                    guard let recording else { throw StudioIssue("The voice file for this line is missing. Check the scene folder.") }
                    try audio.play(recording, rate: speed, volume: levels.volume, finished: finished)
                } else if service == .system {
                    try audio.say(text, locale: language.locale, voice: voice, rate: speed, volume: levels.volume, finished: finished)
                } else {
                    let bytes: StudioProviders.Spoken
                    if let prepared {
                        bytes = try await withTaskCancellationHandler {
                            try await prepared.value
                        } onCancel: { prepared.cancel() }
                    } else {
                        bytes = try await fetchVoice(text, language, config)
                    }
                    try Task.checkCancellation()
                    speakingStarts = bytes.starts
                    try audio.play(bytes.audio, rate: speed, volume: levels.volume, finished: finished)
                }
            } catch {
                guard !Task.isCancelled else { return }
                playing = false
                speakingLanguage = nil
                if following || game?.active == true { pause() }
                errorMessage = error.localizedDescription
            }
        }
    }

    func check(_ text: String) {
        guard let line = current, !line.translation.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard text.count <= 4000 else { errorMessage = "Keep your answer under 4,000 characters."; return }
        if following { pause() }
        game?.stop()
        lastTake = nil
        answer = text
        match = StudioMatch(target: practiceText, heard: text, ignoring: line.names)
        if practiceLanguage == line.source { hidden = false }
        practiceHidden = false
        errorMessage = ""
    }

    func resetAnswer() {
        stopAudio()
        previousMatch = nil
        lastTake = nil
        match = nil
        answer = ""
        errorMessage = ""
    }

    func playTake(compare: Bool = false) {
        guard let take = lastTake, !listening, !transcribing, let id = current?.id else { return }
        stopAudio()
        let replay = { [weak self] in
            guard let self, self.current?.id == id else { return }
            self.playing = true
            self.playingTake = true
            do {
                try self.audio.play(take, rate: 1, volume: 1) { [weak self] in
                    self?.playing = false
                    self?.playingTake = false
                }
            } catch {
                self.stopAudio()
                self.errorMessage = error.localizedDescription
            }
        }
        if compare {
            play(language: practiceLanguage) { [weak self] in
                self?.playing = true
                self?.soundTask = Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    if !Task.isCancelled { replay() }
                }
            }
        } else { replay() }
    }

    // Keep finished takes separate from the service's provisional guesses.
    // Otherwise an incorrect partial can earn credit even after it is retracted.
    private func recognize(_ raw: String, finished: Bool, token: UUID) {
        guard attempt == token, let line = current else { return }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if finished {
            realtime?.cancel()
            realtime = nil
            autoFinish?.cancel()
            transcribing = false
            listening = false
            micLevel = 0
        }
        guard !text.isEmpty, text.count <= 4000 else {
            if !finished {
                match = previousMatch
                answer = ""
                autoFinish?.cancel()
                autoFinish = nil
            } else {
                pendingTake = nil
                match = previousMatch
                answer = beforeAttempt
                errorMessage = text.isEmpty ? "I didn’t catch that. Check your input and try again." : "Try a shorter recording."
            }
            return
        }
        if finished { lastTake = pendingTake; pendingTake = nil }
        answer = text
        let result = StudioMatch(target: practiceText, heard: text, ignoring: line.names).accumulating(previousMatch)
        match = result
        if !finished && listening && result.canScore && result.percent >= preferences.threshold {
            if autoFinish == nil {
                autoFinish = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(700))
                    guard !Task.isCancelled, let self, self.attempt == token, self.listening,
                          (self.match?.percent ?? 0) >= self.preferences.threshold else { return }
                    self.finishRecording()
                }
            }
        } else { autoFinish?.cancel(); autoFinish = nil }
    }

    private func listenLive(line: StudioLine, token: UUID) throws {
        let key = try credentialForCall(.elevenlabs)
        let stream = StudioRealtime(key: key, locale: StudioLanguage.named(practiceLanguage).locale,
            onText: { [weak self] text, final in
                guard let self, self.current?.id == line.id, self.attempt == token else { return }
                self.recognize(text, finished: final, token: token)
            }, onError: { [weak self] message in
                guard let self, self.attempt == token else { return }
                self.stopAudio()
                self.errorMessage = message + " You can turn off live feedback in Services."
            })
        realtime = stream
        try audio.startRecording { [weak self] bytes in
            guard let self, self.attempt == token else { return }
            let peak = bytes.withUnsafeBytes { buffer in
                buffer.bindMemory(to: Int16.self).reduce(0) { max($0, abs(Int($1))) }
            }
            self.micLevel = min(1, Double(peak)/12000)
            self.realtime?.send(bytes)
        }
        audio.onInputFailure { [weak self] message in
            guard let self, self.attempt == token else { return }
            self.stopAudio()
            self.errorMessage = message
        }
        stream.start()
    }

    func beginRecording() {
        guard let line = current, !line.translation.isEmpty, preferences.recognition.hosted,
              !listening, !transcribing else { return }
        pause()
        scene?.pause()
        let token = UUID()
        attempt = token
        previousMatch = match
        beforeAttempt = answer
        answer = ""
        errorMessage = ""
        if practiceLanguage == line.source { hidden = false } else { practiceHidden = false }
        transcribing = true
        micTask = Task {
            guard !Task.isCancelled, current?.id == line.id else { return }
            do {
                guard requestCount < preferences.requestLimit else { throw StudioIssue("Raise the request limit in Settings before recording.") }
                _ = try credential(preferences.recognition)
                let permitted = await audio.requestInput()
                guard !Task.isCancelled, attempt == token else { return }
                guard permitted else { throw StudioIssue("Allow microphone access in System Settings → Privacy & Security → Microphone.") }
                if preferences.wordFeedback { try listenLive(line: line, token: token) }
                else { try audio.startRecording() }
                guard attempt == token else { return }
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
        autoFinish?.cancel()
        autoFinish = nil
        let token = attempt
        let wav: Data
        do { wav = try audio.recording() }
        catch { stopAudio(); errorMessage = error.localizedDescription; return }
        guard attempt == token && listening else { return }
        pendingTake = wav
        listening = false
        micLevel = 0
        transcribing = true
        if let realtime { realtime.finish(); return }
        let service = preferences.recognition
        micTask = Task {
            guard !Task.isCancelled, current?.id == line.id else { return }
            do {
                let credential = try credentialForCall(service)
                let transcript = try await StudioProviders.transcribe(wav: wav,
                    locale: StudioLanguage.named(practiceLanguage).locale, provider: service.rawValue,
                    key: credential, model: preferences.model("listen", service), region: preferences.region,
                    targetHasDigits: practiceText.unicodeScalars.contains { $0.properties.generalCategory == .decimalNumber })
                guard !Task.isCancelled, current?.id == line.id else { return }
                recognize(transcript, finished: true, token: token)
            } catch {
                guard !Task.isCancelled else { return }
                stopAudio()
                errorMessage = error.localizedDescription
            }
        }
    }

    func stopAudio() {
        attempt = UUID()
        soundTask?.cancel()
        micTask?.cancel()
        autoFinish?.cancel()
        autoFinish = nil
        realtime?.cancel()
        realtime = nil
        if listening || transcribing {
            match = previousMatch
            answer = beforeAttempt
        }
        micLevel = 0
        audio.stop()
        pendingTake = nil
        speakingStarts = nil
        spokenText = nil
        playing = false
        playingTake = false
        playingPrompt = false
        stage = 0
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
        game?.stop()
        scene?.pause()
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
