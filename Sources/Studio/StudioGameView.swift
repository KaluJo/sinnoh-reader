import SwiftUI
import UniformTypeIdentifiers

struct StudioGameView: View {
    @ObservedObject var session: StudioSession
    @ObservedObject var game: StudioGame
    @State private var choosing = false
    @State private var editing = false
    @State private var originalText = ""
    @State private var translationText = ""

    private var mint: Color { Color(red: 0.48, green: 0.93, blue: 0.72) }
    private var busy: Bool { session.listening || session.transcribing }
    private var running: Bool { game.active || game.reading }
    private var source: String { StudioLanguage.named(game.source).name }
    private var target: String { StudioLanguage.named(game.target).name }
    private var canRead: Bool {
        guard let frame = game.frame, !choosing, !game.loading, !busy, game.source != game.target else { return false }
        return (try? StudioGameWindow.pixelArea(frame, region: game.region)) != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { area in
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        screen
                        if game.configured {
                            if game.frame != nil && !running { sharing }
                            Button { stop(); game.configure() } label: {
                                Label("Change setup", systemImage: "slider.horizontal.3")
                            }.disabled(busy)
                        } else if game.frame != nil && !choosing {
                            selection
                        }
                        if !game.status.isEmpty {
                            Text(game.status).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(width: (area.size.width - 56) * 0.49)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if !session.errorMessage.isEmpty {
                                Label(session.errorMessage, systemImage: "exclamationmark.triangle")
                                    .font(.callout).foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            }
                            if game.configured { practice } else { setup }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(1)
                    }
                }.padding(18)
            }
        }
        .frame(minWidth: 830, minHeight: 600)
        .background(LinearGradient(colors: [Color(red: 0.12, green: 0.10, blue: 0.20),
                                            Color(red: 0.065, green: 0.065, blue: 0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .foregroundStyle(.white).tint(mint).environment(\.colorScheme, .dark)
        .sheet(isPresented: $editing) { editor }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { session.closeGame() } label: {
                Label("Studio", systemImage: "chevron.left")
            }.help("Back to Studio")
            Label(game.profile.name, systemImage: "gamecontroller.fill")
                .font(.system(size: 17, weight: .bold, design: .rounded))
            if running {
                Button(action: stop) { Label("Stop", systemImage: "stop.fill") }
                    .buttonStyle(.borderedProminent).tint(.red)
                    .help("Stop reading the game and playing voices")
            }
            Spacer()
            Text("\(session.requestCount) / \(session.preferences.requestLimit) requests")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Group {
                Button { stop(); session.openSettings(tab: 2) } label: { Label("Keys", systemImage: "key") }
                Button { stop(); session.openSettings(tab: 1) } label: { Label("Voices & mic", systemImage: "waveform") }
                Button { stop(); session.openSettings(tab: 4) } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("Practice settings").help("Playback order, passing score and practice intervals")
            }.disabled(busy)
        }.padding(.horizontal, 18).frame(height: 54)
    }

    private func stop() {
        game.stop()
        session.stopAudio()
    }

    private func listWindows() {
        choosing = true
        game.list()
    }

    private var screen: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                if running {
                    Label(game.active ? "Following" : "Reading", systemImage: "waveform")
                        .foregroundStyle(mint)
                } else if game.configured {
                    Text(game.frame == nil ? "Practice" : "Last frame")
                } else {
                    Text("Game window")
                }
                Spacer()
                if running {
                    Text(game.service.title).font(.callout).foregroundStyle(.secondary)
                } else if choosing {
                    Button("Refresh") { game.list() }.disabled(game.loading)
                    Button("Cancel") { game.close(); choosing = false }
                } else if game.frame != nil && !game.configured {
                    Button("Change window…", action: listWindows).disabled(game.loading)
                }
            }.font(.headline).controlSize(.small)
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.46))
                if game.loading {
                    ProgressView().controlSize(.small)
                } else if choosing {
                    windows
                } else if let image = game.frame {
                    if game.configured {
                        Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
                    } else {
                        StudioGameCropView(image: image, region: $game.region)
                    }
                } else {
                    emptyScreen
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.14)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !game.windowName.isEmpty && game.frame != nil && !choosing {
                Text(game.windowName).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(game.windowName)
            }
        }
    }

    private var emptyScreen: some View {
        VStack(spacing: 12) {
            StudioLandscape().aspectRatio(3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
            if game.configured {
                Text("Say the line in \(game.original ? source : target).").font(.headline)
                Text("To connect a game, click Change setup.").foregroundStyle(.secondary)
            } else {
                Text("Open your game.").font(.headline)
                Text("Choose its window to preview it here. Your preview stays on this Mac.")
                    .foregroundStyle(.secondary).frame(maxWidth: 268)
                Button("Choose window…", action: listWindows)
                    .buttonStyle(.borderedProminent).foregroundStyle(Color.pine)
            }
        }.multilineTextAlignment(.center).padding(18)
    }

    @ViewBuilder private var windows: some View {
        if game.choices.isEmpty {
            Text("No windows available. Open your emulator and click Refresh.")
                .multilineTextAlignment(.center).padding(22)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(game.choices) { item in
                        Button {
                            choosing = false
                            game.choose(item.id)
                        } label: {
                            Label(item.name, systemImage: "macwindow")
                                .lineLimit(2).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(10)
            }
        }
    }

    private var selection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !game.loading {
                Text(canRead ? "Drag around the dialogue to change the selection." : "Mark just the dialogue. Leave out the rest of the window.")
                    .font(.callout).foregroundStyle(canRead ? .white : .orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Reset area") { game.resetRegion() }
                if game.profile.alternateRegion != nil {
                    Button(game.profile == .sky ? "Answers" : "Top bubble") { game.resetRegion(alternate: true) }
                }
                Spacer()
                Button("Refresh preview") { game.refresh() }
            }.controlSize(.small).disabled(game.loading)
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Set up practice").font(.title2.bold())
                Spacer()
                Button("Identify game…") {
                    let panel = NSOpenPanel()
                    panel.title = "Identify a game on this Mac"
                    panel.prompt = "Identify"
                    panel.allowedContentTypes = ["nds", "gba"].compactMap { UTType(filenameExtension: $0) }
                    if panel.runModal() == .OK, let file = panel.url { game.identify(file) }
                }.help("Check the game title locally using your own game file.")
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Game")
                    Picker("Game", selection: Binding(get: { game.profile }, set: { game.select($0) })) {
                        ForEach(StudioGameProfile.allCases) { Text($0.name).tag($0) }
                    }.labelsHidden()
                }
                GridRow { Text("On screen"); languagePicker("On screen", selection: $game.source, other: $game.target) }
                GridRow { Text("Translation"); languagePicker("Translation", selection: $game.target, other: $game.source) }
                GridRow {
                    Text("Test me in")
                    Picker("Test me in", selection: $game.original) {
                        Text(source).tag(true)
                        Text(target).tag(false)
                    }.labelsHidden()
                }
                GridRow {
                    Text("Read with")
                    Picker("Read and translate with", selection: $game.service) {
                        ForEach([StudioService.anthropic, .gemini, .openai]) { Text($0.title).tag($0) }
                    }.labelsHidden()
                }
            }.frame(maxWidth: .infinity, alignment: .leading).disabled(game.loading)
            Toggle("Read each line aloud", isOn: $game.aloud)
            sharing
            HStack {
                Button("Try a line") {
                    stop()
                    choosing = false
                    let sample = StudioSample.all[2]
                    game.manual(sample.line(game.source), translation: sample.line(game.target))
                }.help("Try a line from Trail story without an account.")
                Button("Enter a line…") { edit(nil) }
                Spacer()
                Text("No account needed").font(.caption).foregroundStyle(.secondary)
            }.controlSize(.small)
            if !session.preferences.wordFeedback {
                Text("To see words turn green as you speak, open **Voices & mic**. Choose ElevenLabs under **Check my speech** and turn on **Show words as I speak**.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func languagePicker(_ title: String, selection: Binding<String>, other: Binding<String>) -> some View {
        Picker(title, selection: Binding(get: { selection.wrappedValue }, set: { value in
            if other.wrappedValue == value { other.wrappedValue = selection.wrappedValue }
            selection.wrappedValue = value
        })) {
            ForEach(StudioLanguage.all) { Text($0.name).tag($0.id) }
        }.labelsHidden()
    }

    private var notice: String {
        let voice = game.aloud && session.preferences.speech.hosted
            ? " \(session.preferences.speech.title) receives the text it reads aloud." : ""
        return "Read once sends only the selected area to \(game.service.title) for translation. Follow sends it again on each change.\(voice) Charges may apply."
    }

    private var sharing: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(notice).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { game.start(continuous: false) } label: {
                    Label("Read once", systemImage: "text.viewfinder").frame(maxWidth: .infinity)
                }
                Button { game.start(continuous: true) } label: {
                    Label("Follow", systemImage: "play.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).foregroundStyle(Color.pine)
            }.controlSize(.large).disabled(!canRead)
        }.padding(12).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var practice: some View {
        if let line = session.current {
            HStack {
                Text(line.speaker.isEmpty ? "Dialogue" : line.speaker).font(.headline).lineLimit(1)
                Spacer()
                Button("Edit line…") { edit(line) }
                Button {
                    session.repeatLine.toggle()
                    if session.repeatLine { session.playOrder() } else { session.stopAudio() }
                } label: { Image(systemName: "repeat.1").foregroundStyle(session.repeatLine ? mint : .secondary) }
                    .accessibilityLabel("Repeat line").help("Repeat line")
                Button {
                    if session.playing { session.stopAudio() } else { session.playOrder() }
                } label: {
                    Label(session.playing ? "Stop" : "Replay", systemImage: session.playing ? "stop.fill" : "play.fill")
                }
            }.disabled(busy)
            if session.preferences.speech == .elevenlabs {
                Picker(line.speaker.isEmpty ? "Narrator" : "Speaker voice", selection: Binding(
                    get: { game.cast[line.speaker] ?? "" },
                    set: { game.setVoice($0, for: line.speaker) })) {
                    Text("Use language settings").tag("")
                    Text("Jessica").tag("cgSgspJ2msm6clMCkdW9")
                    Text("George").tag("JBFqnCBsd6RMkjVDRZzb")
                    Text("Alice").tag("Xb7hH8MSUJpSbSDYk0k2")
                    Text("Will").tag("bIHbv24MWmeRgasZH58o")
                    Text("Sarah").tag("EXAVITQu4vr4xnSDxMaL")
                }.help("Use this voice for the same speaker in this game. Lines without a speaker share the narrator voice.")
                .disabled(busy)
            }
            let first = session.order.first ?? line.source
            ForEach([first, first == line.source ? line.target : line.source], id: \.self) { id in
                StudioLineCard(session: session, line: line, id: id)
            }
            StudioPracticePanel(session: session, compact: true)
        } else {
            Text(game.reading ? "Reading the dialogue…" : "Ready for dialogue").font(.title2.bold())
            Text("Keep a full line visible in the game, or enter one yourself.")
                .foregroundStyle(.secondary)
            Button("Enter a line…") { edit(nil) }
        }
    }

    private func edit(_ line: StudioLine?) {
        stop()
        choosing = false
        originalText = line?.original ?? ""
        translationText = line?.translation ?? ""
        editing = true
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit line").font(.title2.bold())
            Text(source).font(.headline)
            TextField("Original line", text: $originalText, axis: .vertical).lineLimit(2...6)
            Text(target).font(.headline)
            TextField("Translation", text: $translationText, axis: .vertical).lineLimit(2...6)
            HStack {
                Text("Use both lines without sending an image.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { editing = false }.keyboardShortcut(.cancelAction)
                Button("Practice") {
                    game.manual(originalText, translation: translationText)
                    editing = false
                }.keyboardShortcut(.defaultAction)
                    .disabled([originalText,translationText].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || $0.count > 2000 })
            }
        }.textFieldStyle(.roundedBorder).padding(20).frame(width: 510)
    }
}
