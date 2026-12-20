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
    func sameText(as other: Self) -> Bool {
        source == other.source && target == other.target &&
        original == other.original && translation == other.translation
    }
}

@MainActor final class StudioSession: ObservableObject {
    private let defaults: UserDefaults
    private let preferenceKey = "studio.preferences.v1"
    private let savedKey = "studio.bookmarks.v1"
    @Published private(set) var preferences: StudioPreferences
    @Published private(set) var page: StudioPage = .story
    @Published private(set) var turn = 0
    @Published private(set) var current: StudioLine?
    @Published private(set) var saved: [StudioLine] = []
    @Published private(set) var playing = false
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
    private var translationCache: [CacheKey: String] = [:]
    private let audioCache = NSCache<NSString, NSData>()
    private struct CacheKey: Hashable {
        let text: String
        let source: String
        let target: String
        let service: StudioService
        let model: String
    }

    init(defaults: UserDefaults = .standard, initial: StudioPreferences = StudioPreferences()) {
        self.defaults = defaults
        preferences = initial
        if let data = defaults.data(forKey: preferenceKey),
           let decoded = try? JSONDecoder().decode(StudioPreferences.self, from: data), decoded.validated {
            preferences = decoded
        }
        if let data = defaults.data(forKey: savedKey),
           let lines = try? JSONDecoder().decode([StudioLine].self, from: data) {
            saved = lines
        }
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
                           source: preferences.source, target: preferences.target, speaker: row.speaker, names: []))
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
        prepare(row, provided: manual, automatic: false)
    }

    func chooseFeed(_ url: URL) {
        pause()
        feedURL = url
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
        followTask = Task { [weak self] in
            var candidate: StudioEvent?
            var since = ContinuousClock.now
            while !Task.isCancelled {
                guard let self, self.following else { return }
                do {
                    let event = try StudioFeed.read(self.feedURL)
                    if event != candidate {
                        candidate = event
                        since = .now
                        self.stopWork()
                        self.lastEvent = nil
                        self.liveStatus = event == nil ? "Waiting for dialogue…" : "Reading…"
                    }
                    if let row = candidate, row != self.lastEvent,
                       ContinuousClock.now - since >= .seconds(self.preferences.settle) {
                        self.lastEvent = row
                        if row.battle && self.preferences.skipBattles {
                            self.liveStatus = "Skipping battle dialogue"
                        } else {
                            self.liveStatus = "Following"
                            self.prepare(row, provided: row.translations[self.preferences.target] ?? "", automatic: true)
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

    private func prepare(_ row: StudioEvent, provided: String, automatic: Bool) {
        let text = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let supplied = provided.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 2000, supplied.count <= 2000 else {
            errorMessage = "Enter a line of up to 2,000 characters."
            return
        }
        let config = preferences
        let service = config.translator
        let model = config.model("translate", service)
        let key = CacheKey(text: text, source: config.source, target: config.target, service: service, model: model)
        var line = StudioLine(original: text, translation: supplied, source: config.source, target: config.target,
                              speaker: row.speaker, names: row.names)
        display(line)
        if !supplied.isEmpty {
            accept(line, automatic: automatic)
        } else if service == .manual {
            if !automatic {
                errorMessage = "Fill in the translation or choose a translation service in Settings."
            }
        } else if let cached = translationCache[key] {
            line.translation = cached
            accept(line, automatic: automatic)
        } else {
            translating = true
            translationTask = Task {
                guard !Task.isCancelled, current?.id == line.id else { return }
                defer { if !Task.isCancelled { translating = false } }
                do {
                    let credential = try credentialForCall(service)
                    let result = try await StudioProviders.translate(text: text, from: config.original.translationName,
                        to: config.study.translationName, provider: service.rawValue, key: credential, model: model)
                    guard !Task.isCancelled, current?.id == line.id else { return }
                    guard !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, result.count <= 4000 else {
                        throw StudioIssue("The translation was empty or too long. Try a shorter line.")
                    }
                    if translationCache.count >= 250 { translationCache.removeAll(keepingCapacity: true) }
                    translationCache[key] = result
                    line.translation = result
                    accept(line, automatic: automatic)
                } catch {
                    guard !Task.isCancelled else { return }
                    if automatic { pause() }
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func accept(_ line: StudioLine, automatic: Bool) {
        current = line
        if automatic {
            if sessionLines.last?.sameText(as: line) != true {
                sessionLines.append(line)
                if sessionLines.count > 100 { sessionLines.removeFirst() }
            }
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
        let key = try StudioKeys.read(provider)
        requestCount += 1
        return key
    }

    func play(original: Bool = false, slowly: Bool = false) {
        guard let line = current else { return }
        let text = original ? line.original : line.translation
        guard !text.isEmpty else { return }
        stopAudio()
        let config = preferences
        let language = StudioLanguage.named(original ? line.source : line.target)
        let voice = config.voiceID(language.id)
        let levels = config.voice(language.id)
        let speed = max(0.5, levels.speed * (slowly ? 0.75 : 1))
        let service = config.speech
        let model = config.model("speak", service)
        playing = true
        errorMessage = ""
        soundTask = Task {
            guard !Task.isCancelled, current?.id == line.id else { return }
            let finished: () -> Void = { [weak self] in self?.playing = false }
            do {
                if service == .system {
                    try audio.say(text, locale: language.locale, voice: voice, rate: speed, volume: levels.volume, finished: finished)
                } else {
                    let cacheKey = [service.rawValue, config.region, model, language.id, voice, text]
                        .map { "\($0.utf8.count):\($0)" }.joined() as NSString
                    let bytes: Data
                    if let cached = audioCache.object(forKey: cacheKey) {
                        bytes = cached as Data
                    } else {
                        let credential = try credentialForCall(service)
                        bytes = try await StudioProviders.synthesize(text: text, locale: language.locale,
                            provider: service.rawValue, key: credential, model: model, voice: voice, region: config.region)
                        guard !Task.isCancelled else { return }
                        audioCache.setObject(bytes as NSData, forKey: cacheKey, cost: bytes.count)
                    }
                    try audio.play(bytes, rate: speed, volume: levels.volume, finished: finished)
                }
            } catch {
                guard !Task.isCancelled else { return }
                playing = false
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
                _ = try StudioKeys.read(preferences.recognition)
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
                    targetHasDigits: line.translation.contains(where: \.isNumber))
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
        followTask?.cancel()
        followTask = nil
        following = false
        liveStatus = ""
        stopWork()
    }
}
