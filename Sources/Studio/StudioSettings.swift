import SwiftUI
import AVFoundation

struct StudioSettings: View {
    @ObservedObject var session: StudioSession
    @State private var config: StudioPreferences
    @State private var voiceLanguage: String
    @State private var account: StudioService
    @State private var key = ""
    @State private var keyStatus = ""
    @State private var hasKey = false
    @State private var removing = false

    init(session: StudioSession) {
        self.session = session
        _config = State(initialValue: session.preferences)
        _voiceLanguage = State(initialValue: session.preferences.target)
        let services = [session.preferences.translator, session.preferences.speech, session.preferences.recognition]
        _account = State(initialValue: services.first(where: \.hosted) ?? .anthropic)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Studio settings").font(.title2.bold())
                Spacer()
                Link("Setup guide", destination: URL(string: "https://github.com/KaluJo/sinnoh-reader/blob/main/docs/providers.md")!)
            }.padding(20)
            Picker("Section", selection: $session.settingsTab) {
                Text("Languages").tag(0)
                Text("Services").tag(1)
                Text("API keys").tag(2)
                Text("Live dialogue").tag(3)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20)
            Form {
                switch session.settingsTab {
                case 0: languages
                case 1: services
                case 2: accounts
                default: limits
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                if !config.validated { Text("Choose two different languages.").foregroundStyle(.red) }
                Spacer()
                Button("Cancel") { session.showPreferences = false }.keyboardShortcut(.cancelAction)
                Button("Done") { session.apply(config) }.keyboardShortcut(.defaultAction)
                    .disabled(!config.validated || !key.isEmpty)
            }.padding(16)
        }
        .onChange(of: session.settingsTab) { _, _ in key = ""; refreshAccount() }
        .onChange(of: account) { _, _ in key = ""; refreshAccount() }
        .onAppear { refreshAccount() }
        .frame(width: 580, height: 590)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(.trail)
    }

    @ViewBuilder private var languages: some View {
        Section("Language pair") {
            languagePicker("Original", $config.source)
            languagePicker("Practice", $config.target)
                .onChange(of: config.target) { _, new in voiceLanguage = new }
            Toggle("Hide the original until I reveal it", isOn: $config.hideMeaning)
        }
        Section("Voice and text") {
            languagePicker("Adjust settings for", $voiceLanguage)
            let language = StudioLanguage.named(voiceLanguage)
            if config.speech == .system {
                let list = StudioAudio.voices(for: language.locale)
                Picker("Mac voice", selection: voiceID) {
                    Text("Automatic").tag("")
                    ForEach(list, id: \.identifier) { voice in
                        Text("\(voice.name) · \(voice.language)").tag(voice.identifier)
                    }
                }
                if list.isEmpty { Text("Install a Mac voice for this language or choose a service under Services.").foregroundStyle(.secondary) }
            } else {
                let hint = config.speech == .azure ? language.azureVoice : (config.speech == .openai ? "alloy" : "JBFqnCBsd6RMkjVDRZzb")
                TextField("\(config.speech.title) voice ID", text: voiceID, prompt: Text(hint))
            }
            if language.id == "gsw" {
                Text("The text uses Zürich dialect. Voices for German (Switzerland) may read it as Swiss Standard German.").foregroundStyle(.secondary)
            }
            control("Playback speed", \.speed, in: 0.5...2, step: 0.05, suffix: "×")
            control("Volume", \.volume, in: 0...1, step: 0.05, suffix: "%")
            control("Text size", \.size, in: 18...54, step: 1, suffix: " pt")
        }
    }

    private func languagePicker(_ label: String, _ selection: Binding<String>) -> some View {
        Picker(label, selection: selection) {
            ForEach(StudioLanguage.all) { Text($0.name).tag($0.id) }
        }
    }

    private var voiceID: Binding<String> {
        Binding(get: { config.voice(voiceLanguage).ids[config.speech.rawValue] ?? "" },
                set: { config.voices[voiceLanguage, default: StudioVoice()].ids[config.speech.rawValue] = $0 })
    }

    private func control(_ label: String, _ field: WritableKeyPath<StudioVoice, Double>,
                         in range: ClosedRange<Double>, step: Double, suffix: String) -> some View {
        let value = Binding(get: { config.voice(voiceLanguage)[keyPath: field] },
                            set: { config.voices[voiceLanguage, default: StudioVoice()][keyPath: field] = $0 })
        let amount = suffix == "%" ? value.wrappedValue * 100 : value.wrappedValue
        return LabeledContent(label) {
            Slider(value: value, in: range, step: step).frame(width: 170).accessibilityLabel(label)
            Text(String(format: suffix == "×" ? "%.2f" : "%.0f", amount) + suffix)
                .monospacedDigit().frame(width: 55, alignment: .trailing)
        }
    }

    @ViewBuilder private var services: some View {
        Section {
            service("Translate dialogue", "translate", $config.translator, StudioService.translation)
            service("Read aloud", "speak", $config.speech, StudioService.speech)
            service("Check my speech", "listen", $config.recognition, StudioService.recognition)
            if config.target == "gsw" && [.elevenlabs, .openai].contains(config.recognition) {
                Text("This service receives German as the language hint. It may write Swiss dialect as Standard German.").foregroundStyle(.secondary)
            }
            if config.target == "zh-Hant" && config.recognition == .elevenlabs {
                Text("ElevenLabs receives Chinese as the language hint. The transcript may use simplified characters.").foregroundStyle(.secondary)
            }
            if config.recognition == .azure || config.speech == .azure {
                TextField("Azure resource region", text: $config.region, prompt: Text("switzerlandnorth"))
            }
        } footer: {
            Text("Leave model names blank to use the defaults. Hosted services receive the line or recording you send and may charge your account. Voices are computer-generated.")
        }
        Section("Play view") {
            Toggle("Match phrases and include English when translating", isOn: Binding(
                get: { config.phraseMatches ?? true }, set: { config.phraseMatches = $0 }))
            Text("Uses the same translation request. Longer replies can cost more. Battle lines skip this step.").foregroundStyle(.secondary)
        }
        Section("Practice") {
            Stepper("Pass at \(config.threshold)% word match", value: $config.threshold, in: 50...100)
            Text("The score compares the words you said or typed. Speech recognition can miss an accent or a name.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func service(_ label: String, _ role: String, _ selected: Binding<StudioService>, _ choices: [StudioService]) -> some View {
        Picker(label, selection: selected) {
            ForEach(choices) { Text($0.title).tag($0) }
        }
        let provider = selected.wrappedValue
        if provider.hosted {
            let id = role + "." + provider.rawValue
            if provider != .azure {
                TextField("Model", text: Binding(get: { config.models[id] ?? "" }, set: { config.models[id] = $0 }),
                          prompt: Text("Provider default"))
            }
            Button("Manage \(provider.title) key…") { account = provider; session.settingsTab = 2 }
        }
    }

    @ViewBuilder private var accounts: some View {
        Section {
            Picker("Service", selection: $account) {
                ForEach(StudioService.allCases.filter(\.hosted)) { Text($0.title).tag($0) }
            }
            LabeledContent("Access") {
                if hasKey {
                    Label("Saved in Keychain", systemImage: "checkmark.circle.fill").foregroundStyle(Color.trail)
                } else if StudioKeys.environmentValue(account) != nil {
                    Text("Available from \(account.environment)")
                } else { Text("No key saved").foregroundStyle(.secondary) }
            }
            SecureField("API key", text: $key, prompt: Text(hasKey ? "Paste a replacement key" : "Paste your key"))
                .onSubmit { if !key.isEmpty { saveKey() } }
            HStack {
                Link("Get a key from \(account.title)", destination: account.serviceURL)
                Spacer()
                if hasKey { Button("Remove…", role: .destructive) { removing = true } }
                Button(hasKey ? "Replace key" : "Save key") { saveKey() }.disabled(key.isEmpty)
            }
            if !keyStatus.isEmpty { Text(keyStatus).foregroundStyle(.secondary) }
        } footer: {
            Text("An API key lets Studio use your service account. Saving or removing a key takes effect immediately in this Mac’s Keychain. You can also set \(account.environment) before launching. A saved key takes priority.")
        }
        .confirmationDialog("Remove the \(account.title) key from this Mac?", isPresented: $removing) {
            Button("Remove key", role: .destructive) {
                do {
                    try StudioKeys.remove(account)
                    session.updateCredential(account, value: nil)
                    key = ""
                    refreshAccount()
                    keyStatus = "Removed from Keychain."
                } catch { keyStatus = error.localizedDescription }
            }
        }
        Section("Use this service") {
            Button("Choose services…") { session.settingsTab = 1 }
            if account == .azure {
                TextField("Azure resource region", text: $config.region, prompt: Text("switzerlandnorth"))
            }
        }
    }

    private func refreshAccount() {
        keyStatus = ""
        hasKey = StudioKeys.saved(account)
    }

    private func saveKey() {
        do {
            try StudioKeys.save(key, for: account)
            session.updateCredential(account, value: key)
            key = ""
            refreshAccount()
            keyStatus = "Saved. Choose where to use this key under Services."
        } catch { keyStatus = error.localizedDescription }
    }

    @ViewBuilder private var limits: some View {
        Section("While following the game") {
            Toggle("Skip battles", isOn: $config.skipBattles)
            Toggle("Read each new translation aloud", isOn: $config.autoPlay)
            Toggle("Prepare the next line early", isOn: Binding(
                get: { config.prepareNext ?? false }, set: { config.prepareNext = $0 }))
            if config.prepareNext == true {
                Toggle("Use the current FullDex game when no file is selected", isOn: Binding(
                    get: { config.useFullDexGame ?? true }, set: { config.useFullDexGame = $0 }))
            }
            Text("Studio can send one likely next line and the preceding line to your translator. With automatic playback, it can also request the voice clip. You pay for requests even if the story takes another turn.")
                .font(.caption).foregroundStyle(.secondary)
            LabeledContent("Wait for a line to stay visible") {
                Slider(value: $config.settle, in: 0...5, step: 0.1).frame(width: 140).accessibilityLabel("Wait time")
                Text(String(format: "%.1f s", config.settle)).monospacedDigit()
            }
        }
        Section("All Studio activity") {
            Stepper("Limit of \(config.requestLimit) hosted requests per session", value: $config.requestLimit, in: 1...500)
            Text("\(session.requestCount) requests so far. Each translation, voice clip or transcription can use a request. Closing the window ends this session. Your provider sets the price.").foregroundStyle(.secondary)
        }
    }
}
