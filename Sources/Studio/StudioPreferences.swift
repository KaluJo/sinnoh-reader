import Foundation
import Security
import LocalAuthentication

enum StudioService: String, CaseIterable, Identifiable, Codable {
    case manual, system, typed, anthropic, openai, gemini, elevenlabs, azure, deepgram
    var id: String { rawValue }
    var title: String {
        switch self {
        case .manual: return "Enter my own translation"
        case .system: return "Mac voices"
        case .typed: return "Type my answer"
        case .anthropic: return "Anthropic"
        case .openai: return "OpenAI"
        case .gemini: return "Google Gemini"
        case .elevenlabs: return "ElevenLabs"
        case .azure: return "Azure Speech"
        case .deepgram: return "Deepgram"
        }
    }
    static let translation: [Self] = [.manual, .anthropic, .openai, .gemini]
    static let speech: [Self] = [.system, .elevenlabs, .azure, .openai]
    static let recognition: [Self] = [.typed, .azure, .openai, .elevenlabs, .deepgram]
    var hosted: Bool { ![Self.manual, .system, .typed].contains(self) }
    var environment: String {
        self == .azure ? "AZURE_SPEECH_KEY" : rawValue.uppercased() + "_API_KEY"
    }
    var serviceURL: URL {
        let link: String
        switch self {
        case .anthropic: link = "https://platform.claude.com/settings/keys"
        case .openai: link = "https://platform.openai.com/api-keys"
        case .elevenlabs: link = "https://elevenlabs.io/app/developers/api-keys"
        case .gemini: link = "https://aistudio.google.com/apikey"
        case .azure: link = "https://portal.azure.com/"
        case .deepgram: link = "https://console.deepgram.com/"
        default: link = "https://github.com/KaluJo/sinnoh-reader"
        }
        return URL(string: link)!
    }
}

struct StudioVoice: Codable, Equatable {
    var speed = 1.0
    var volume = 0.9
    var size = 32.0
    var ids: [String: String] = [:]
}

enum StudioOrder: String, Codable, CaseIterable, Identifiable {
    case practice, original, originalFirst, practiceFirst, echoOriginal, echoPractice
    var id: String { rawValue }
    func sequence(_ source: String, _ target: String) -> [String] {
        switch self {
        case .practice: return [target]
        case .original: return [source]
        case .originalFirst: return [source, target]
        case .practiceFirst: return [target, source]
        case .echoOriginal: return [source, target, source]
        case .echoPractice: return [target, source, target]
        }
    }
    func title(_ source: String, _ target: String) -> String {
        sequence(source, target).map { StudioLanguage.named($0).name }.joined(separator: " → ")
    }
}

struct StudioPreferences: Codable, Equatable {
    var source = "en"
    var target = "ja"
    var translator = StudioService.manual
    var speech = StudioService.system
    var recognition = StudioService.typed
    var models: [String: String] = [:]
    var region = ""
    var voices: [String: StudioVoice] = [:]
    var hideMeaning = false
    var autoPlay = false
    // Optional so preferences saved before live practice still decode.
    var playbackOrder: StudioOrder?
    var practiceOriginal: Bool?
    var liveWords: Bool?
    var repeatSpeed: Double?
    var checkpointInterval: Int?
    var gameVolume: Double?
    var wordFeedback: Bool { recognition == .elevenlabs && liveWords == true }
    var skipBattles = true
    var phraseMatches: Bool?
    var prepareNext: Bool?
    var useFullDexGame: Bool?
    var threshold = 90
    var settle = 0.6
    var requestLimit = 30

    func voice(_ language: String) -> StudioVoice { voices[language] ?? StudioVoice() }
    func voiceID(_ language: String) -> String {
        let id = voice(language).ids[speech.rawValue, default: ""].trimmingCharacters(in: .whitespaces)
        return speech == .azure && id.isEmpty ? StudioLanguage.named(language).azureVoice : id
    }
    func model(_ role: String, _ provider: StudioService) -> String {
        models[role + "." + provider.rawValue, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var study: StudioLanguage { .named(target) }
    var original: StudioLanguage { .named(source) }

    var validated: Bool {
        source != target && study.id == target && original.id == source &&
        StudioService.translation.contains(translator) && StudioService.speech.contains(speech) &&
        StudioService.recognition.contains(recognition) && (50...100).contains(threshold) &&
        (0...5).contains(settle) && (1...500).contains(requestLimit) &&
        (0.5...2).contains(repeatSpeed ?? 1) && (0...1).contains(gameVolume ?? 0.5) &&
        (0...100).contains(checkpointInterval ?? 0) &&
        voices.values.allSatisfy { (0.5...2).contains($0.speed) && (0...1).contains($0.volume) && (18...54).contains($0.size) }
    }
}

struct StudioIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum StudioKeys {
    static func environmentValue(_ provider: StudioService) -> String? {
        guard provider.hosted, let key = ProcessInfo.processInfo.environment[provider.environment]?
            .trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return nil }
        return key
    }

    private static func query(_ provider: StudioService) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrAccount as String: provider.rawValue,
         kSecAttrService as String: "Sinnoh Studio · " + provider.title,
         kSecAttrSynchronizable as String: false]
    }

    static func saved(_ provider: StudioService) -> Bool {
        guard provider.hosted else { return false }
        var request = query(provider)
        request[kSecReturnAttributes as String] = true
        let context = LAContext()
        context.interactionNotAllowed = true
        request[kSecUseAuthenticationContext as String] = context
        return SecItemCopyMatching(request as CFDictionary, nil) == errSecSuccess
    }

    static func read(_ provider: StudioService) throws -> String {
        guard provider.hosted else { throw StudioIssue("Choose a service in Settings first.") }
        var request = query(provider)
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound {
            if let value = environmentValue(provider) { return value }
            if provider == .elevenlabs && UserDefaults.standard.bool(forKey: "studio.useReaderVoiceKey") {
                // This is opt-in on a single Mac. Never duplicate or export the Reader credential.
                let context = LAContext()
                context.interactionNotAllowed = true
                let itemQuery: [String:Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrAccount as String: "api-key",
                    kSecAttrService as String: "Sinnoh Reader — ElevenLabs",
                    kSecReturnData as String: true,
                    kSecUseAuthenticationContext as String: context
                ]
                var bytes: CFTypeRef?
                if SecItemCopyMatching(itemQuery as CFDictionary, &bytes) == errSecSuccess,
                   let data = bytes as? Data, let voiceKey = String(data: data, encoding: .utf8), !voiceKey.isEmpty {
                    return voiceKey
                }
                throw StudioIssue("Reader’s ElevenLabs key isn’t available. Choose another key in Settings.")
            }
            throw StudioIssue("Add your \(provider.title) key in Settings → API keys.")
        }
        guard status == errSecSuccess, let data = item as? Data,
              let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            throw StudioIssue("Unlock your Mac’s login keychain and allow access to \(provider.title).")
        }
        return value
    }

    static func save(_ key: String, for provider: StudioService) throws {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard provider.hosted, !value.isEmpty, value.utf8.count <= 4096,
              value.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw StudioIssue("Paste one complete key without spaces.")
        }
        let fields = [kSecValueData as String: Data(value.utf8)]
        let base = query(provider)
        var code = SecItemUpdate(base as CFDictionary, fields as CFDictionary)
        if code == errSecItemNotFound {
            var item = base.merging(fields) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            code = SecItemAdd(item as CFDictionary, nil)
        }
        guard code == errSecSuccess else { throw StudioIssue("Couldn’t save the key. Unlock your Mac’s login keychain and try again.") }
    }

    static func remove(_ provider: StudioService) throws {
        guard provider.hosted else { return }
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw StudioIssue("Couldn’t remove the key. Check access in Keychain Access.") }
    }
}
