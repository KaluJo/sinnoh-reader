import SwiftUI
import UniformTypeIdentifiers

private struct TrailButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(primary ? Color.white : Color.ink)
            .padding(.horizontal, 13).frame(height: 34)
            .background(primary ? Color.trail : Color.ink.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
            .opacity(!enabled ? 0.38 : configuration.isPressed ? 0.65 : 1)
            .contentShape(Rectangle())
    }
}

struct StudioView: View {
    @ObservedObject var session: StudioSession
    @FocusState private var writing: Bool

    var body: some View {
        Group {
            if session.playView { StudioPlayView(session: session) }
            else { workspace }
        }
        .sheet(isPresented: $session.showPreferences) { StudioSettings(session: session).buttonStyle(.automatic) }
    }

    private var workspace: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                header
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 19) {
                        switch session.page {
                        case .story: story
                        case .custom: custom
                        case .live: live
                        case .saved: bookmarks
                        }
                        if !session.errorMessage.isEmpty {
                            Label(session.errorMessage, systemImage: "exclamationmark.circle")
                                .font(.callout).foregroundStyle(Color(red: 0.63, green: 0.2, blue: 0.12))
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                        if let line = session.current {
                            lineView(line)
                            if !line.translation.isEmpty { practice }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(26)
                }
                if session.page == .story { storyControls }
            }.background(Color.paper)
        }
        .foregroundStyle(Color.ink)
        .tint(.trail)
        .buttonStyle(TrailButton())
        .environment(\.colorScheme, .light)
        .frame(minWidth: 830, minHeight: 600)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Image(systemName: "mountain.2.fill").font(.system(size: 22)).foregroundStyle(Color.mint)
                Text("Sinnoh").font(.system(size: 23, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }.padding(.leading, 12).padding(.top, 19).padding(.bottom, 34)
            Text("PRACTICE").font(.system(size: 10, weight: .bold)).tracking(1.5)
                .foregroundStyle(.white.opacity(0.60)).padding(.leading, 13).padding(.bottom, 5)
            ForEach(StudioPage.allCases) { page in
                sideButton(page.rawValue, page.symbol, page == session.page) { session.changePage(page) }
            }
            Spacer()
            if session.preferences.translator.hosted || session.preferences.speech.hosted || session.preferences.recognition.hosted {
                Text("\(session.requestCount) / \(session.preferences.requestLimit) requests").font(.caption)
                    .foregroundStyle(.white.opacity(0.8)).padding(.horizontal, 12)
            }
            Divider().overlay(.white.opacity(0.16)).padding(.vertical, 8)
            sideButton("Play view", "sidebar.right", false) { session.setPlayView(true) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            sideButton("Settings", "gearshape", false) { session.openSettings() }.keyboardShortcut(",", modifiers: .command)
            sideButton("API keys", "key", false) { session.openSettings(tab: 2) }
        }.padding(.horizontal, 13).padding(.bottom, 19).frame(width: 186).background(Color.pine)
    }

    private func sideButton(_ label: String, _ icon: String, _ selected: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 21)
                Text(label).font(.system(size: 14, weight: selected ? .semibold : .medium))
                Spacer()
                if label == StudioPage.saved.rawValue && !session.saved.isEmpty { Text("\(session.saved.count)").font(.caption) }
            }.padding(.horizontal, 11).frame(height: 39)
                .foregroundStyle(selected ? Color.pine : .white.opacity(0.9))
                .background(selected ? Color.mint : .clear, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var header: some View {
        HStack {
            Text(session.page.rawValue).font(.system(size: 20, weight: .bold))
            Spacer()
            HStack(spacing: 5) {
                languageMenu(target: false)
                Button {
                    var prefs = session.preferences
                    (prefs.source, prefs.target) = (prefs.target, prefs.source)
                    session.apply(prefs)
                } label: { Image(systemName: "arrow.left.arrow.right").frame(width: 24, height: 28) }
                    .buttonStyle(.plain).help("Swap languages").accessibilityLabel("Swap languages")
                languageMenu(target: true)
            }
        }.padding(.horizontal, 26).frame(height: 65)
    }

    private func languageMenu(target: Bool) -> some View {
        let selected = target ? session.preferences.study : session.preferences.original
        return Menu {
            ForEach(StudioLanguage.all) { item in
                Button {
                    var prefs = session.preferences
                    if item.id == (target ? prefs.source : prefs.target) {
                        (prefs.source, prefs.target) = (prefs.target, prefs.source)
                    } else if target { prefs.target = item.id } else { prefs.source = item.id }
                    session.apply(prefs)
                } label: {
                    if selected == item { Label(item.name, systemImage: "checkmark") }
                    else { Text(item.name) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(selected.name).font(.system(size: 13, weight: .semibold))
                Image(systemName: "chevron.down").font(.caption.bold())
            }.padding(.horizontal, 10).frame(height: 31)
                .background(target ? Color.trail.opacity(0.11) : Color.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(target ? "Practice language" : "Original language")
            .accessibilityLabel((target ? "Practice in " : "Read from ") + selected.name)
    }

    private var story: some View {
        ZStack(alignment: .bottomLeading) {
            StudioLandscape().aspectRatio(4.05, contentMode: .fit).frame(maxHeight: 210)
            HStack(spacing: 8) {
                Image(systemName: "leaf.fill").foregroundStyle(Color.mint)
                Text("The missing lunch").font(.system(size: 14, weight: .semibold))
            }.foregroundStyle(.white).padding(.vertical, 8).padding(.horizontal, 12)
                .background(Color.pine.opacity(0.93), in: Capsule()).padding(13)
        }.clipShape(RoundedRectangle(cornerRadius: 13))
    }

    private var storyControls: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Button { session.changeTurn(session.turn - 1) } label: { Label("Back", systemImage: "chevron.left") }
                    .disabled(session.turn == 0)
                Spacer()
                ForEach(StudioSample.all.indices, id: \.self) { i in
                    Button { session.changeTurn(i) } label: {
                        Capsule().fill(i == session.turn ? Color.trail : Color.ink.opacity(0.16))
                            .frame(width: i == session.turn ? 22 : 7, height: 7).padding(.vertical, 9)
                    }.buttonStyle(.plain).accessibilityLabel("Line \(i+1)")
                }
                Text("\(session.turn + 1) of \(StudioSample.all.count)").font(.caption).foregroundStyle(Color.quiet)
                Spacer()
                let last = session.turn == StudioSample.all.count - 1
                Button { session.changeTurn(last ? 0 : session.turn + 1) } label: {
                    HStack { Text(last ? "Start over" : "Next line"); Image(systemName: last ? "arrow.counterclockwise" : "chevron.right") }
                }.buttonStyle(TrailButton(primary: true))
            }.padding(.horizontal, 26).frame(height: 65)
        }
    }

    private var custom: some View {
        VStack(alignment: .leading, spacing: 12) {
            let settings = session.preferences
            HStack {
                Text("Practice a dialogue bubble").font(.headline)
                Spacer()
                Button { session.selectArea() } label: { Label("Read screen area…", systemImage: "viewfinder") }
                    .disabled(session.readingImage)
            }
            if let bytes = session.capture, let preview = NSImage(data: bytes) {
                VStack(alignment: .leading, spacing: 12) {
                    Image(nsImage: preview).resizable().scaledToFit().frame(maxHeight: 130)
                        .accessibilityLabel("Selected screen area")
                    Text("Only this image goes to the selected service. It may charge for reading it. The result replaces your draft.")
                        .foregroundStyle(Color.quiet)
                    HStack {
                        Picker("Read with", selection: $session.imageService) {
                            Text("OpenAI").tag(StudioService.openai)
                            Text("Google Gemini").tag(StudioService.gemini)
                        }.frame(width: 210).disabled(session.readingImage)
                        Spacer()
                        Button("Cancel") { session.discardArea() }
                        Button(session.readingImage ? "Reading…" : "Send to \(session.imageService.title)") { session.readArea() }
                            .disabled(session.readingImage).buttonStyle(TrailButton(primary: true))
                    }
                }.padding(14).background(.white, in: RoundedRectangle(cornerRadius: 12))
            }
            entry("Original · \(settings.original.name)", text: $session.draft)
            entry(settings.translator.hosted ? "Your \(settings.study.name) translation (optional)" : "Translation · \(settings.study.name)", text: $session.manual)
            entry("Names to skip when scoring, separated by commas (optional)", text: $session.ignored)
            HStack {
                Button(settings.translator.hosted && session.manual.isEmpty ? "Translate with \(settings.translator.title)" : "Practice line") {
                    session.useDraft()
                }.buttonStyle(TrailButton(primary: true)).disabled(session.translating || session.draft.isEmpty)
                Button("Translation settings…") { session.openSettings(tab: 1) }
                if session.translating { ProgressView().controlSize(.small) }
            }
        }
    }

    private func entry(_ prompt: String, text: Binding<String>) -> some View {
        TextField(prompt, text: text, axis: .vertical).textFieldStyle(.plain).lineLimit(1...5)
            .font(.system(size: 15)).padding(12).background(.white, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.ink.opacity(0.15)))
    }

    private var live: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("FullDex") { session.chooseFeed(StudioFeed.defaultURL) }
                Button("Choose file…") {
                    session.pause()
                    let chooser = NSOpenPanel()
                    chooser.allowedContentTypes = [.json]
                    chooser.allowsMultipleSelection = false
                    chooser.canChooseDirectories = false
                    if chooser.runModal() == .OK, let url = chooser.url { session.chooseFeed(url) }
                }
                Spacer()
                if session.following { Text(session.liveStatus).font(.callout).foregroundStyle(Color.quiet) }
                Button(session.following ? "Pause" : "Follow") {
                    session.following ? session.pause() : session.follow()
                }.buttonStyle(TrailButton(primary: true))
            }
            Text((session.feedURL.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).font(.caption)
                .foregroundStyle(Color.quiet).help(session.feedURL.path)
            HStack {
                Button("Choose game or scenes…") {
                    session.pause()
                    let chooser = NSOpenPanel()
                    chooser.message = "Choose your game file or a list of scenes. Studio reads the file on this Mac."
                    chooser.allowsMultipleSelection = false
                    if chooser.runModal() == .OK, let url = chooser.url { session.chooseGame(url) }
                }
                Text(session.gameStatus).font(.caption).lineLimit(2).foregroundStyle(Color.quiet)
                Spacer()
                if session.gameURL != nil { Button("Forget") { session.chooseGame(nil) } }
            }
            DisclosureGroup("Nintendo DS editions") {
                StudioEditionLinks()
            }.buttonStyle(.automatic)
            if session.preferences.prepareNext == true {
                Label(session.lookAheadStatus, systemImage: "forward.end").font(.callout)
            }
            let p = session.preferences
            if p.translator.hosted {
                Text("While following, untranslated lines go to \(p.translator.title)." +
                     (p.autoPlay && p.speech.hosted ? " \(p.speech.title) receives the words it reads aloud." : ""))
            } else {
                Text("Studio reads translations from the file. Choose a service to translate other lines." +
                     (p.autoPlay && p.speech.hosted ? " \(p.speech.title) receives the words it reads aloud." : ""))
            }
            HStack {
                Button("Live settings…") { session.openSettings(tab: 3) }
                Button("Services…") { session.openSettings(tab: 1) }
                if !session.sessionLines.isEmpty { historyMenu(session.sessionLines.reversed(), title: "Recent lines") }
                Spacer()
                Link("Connection guide", destination: URL(string: "https://github.com/KaluJo/sinnoh-reader/blob/main/docs/connecting.md")!)
            }
            if session.translating { ProgressView("Translating…").controlSize(.small) }
        }
    }

    @ViewBuilder private var bookmarks: some View {
        if session.saved.isEmpty {
            ContentUnavailableView("Save a line to revisit it", systemImage: "bookmark",
                description: Text("Click the bookmark beside any translation to keep it on this Mac."))
        } else {
            HStack {
                historyMenu(session.saved, title: "Choose a saved line")
                Spacer()
                Text("\(session.saved.count) saved on this Mac").foregroundStyle(Color.quiet)
            }
        }
    }

    private func historyMenu(_ lines: [StudioLine], title: String) -> some View {
        Menu(title) {
            ForEach(lines) { line in
                Button("\(StudioLanguage.named(line.target).name) · \(line.translation.prefix(48))") { session.review(line) }
            }
        }.fixedSize().buttonStyle(.automatic)
    }

    private func lineView(_ line: StudioLine) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if !line.speaker.isEmpty {
                    Label(line.speaker, systemImage: "person.crop.circle.fill").font(.system(size: 14, weight: .semibold))
                    Text("·").foregroundStyle(Color.quiet)
                }
                Text(StudioLanguage.named(line.target).name).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.trail)
                Spacer()
                if !line.translation.isEmpty {
                    Button { session.practiceHidden.toggle() } label: {
                        Image(systemName: session.practiceHidden ? "eye" : "eye.slash").frame(width: 27, height: 25)
                    }.buttonStyle(.plain).help("Hide or show the practice line").accessibilityLabel("Hide or show the practice line")
                    Button { session.toggleSaved() } label: {
                        Image(systemName: session.bookmarked ? "bookmark.fill" : "bookmark").frame(width: 25, height: 25)
                    }.buttonStyle(.plain).help(session.bookmarked ? "Remove saved line" : "Save this line")
                        .accessibilityLabel(session.bookmarked ? "Remove saved line" : "Save this line")
                }
            }
            if !line.translation.isEmpty {
                if session.practiceHidden {
                    Button("Reveal practice line") { session.practiceHidden = false }
                } else {
                    Text(attributed(line)).font(.system(size: session.preferences.voice(line.target).size, weight: .semibold))
                        .lineSpacing(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                HStack(spacing: 8) {
                    if session.playing {
                        Button { session.stopAudio() } label: { Label("Stop", systemImage: "stop.fill") }
                    } else {
                        Button { session.play() } label: { Label("Listen", systemImage: "speaker.wave.2.fill") }
                            .buttonStyle(TrailButton(primary: true))
                        Button { session.play(slowly: true) } label: { Label("Slower", systemImage: "tortoise") }
                    }
                    Spacer()
                    Text(session.preferences.speech.hosted ? "\(session.preferences.speech.title) · AI voice" : "Mac voice")
                        .font(.caption).foregroundStyle(Color.quiet)
                }.disabled(session.listening || session.transcribing)
                Divider()
            }
            HStack(alignment: .center) {
                if session.hidden && !line.translation.isEmpty {
                    Button("Show \(StudioLanguage.named(line.source).name)") { session.hidden = false }
                } else {
                    Text(line.original).font(.system(size: max(16, session.preferences.voice(line.source).size * 0.62)))
                        .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    Spacer()
                    Button { session.play(original: true) } label: {
                        Image(systemName: "speaker.wave.2").frame(width: 29, height: 26)
                    }.buttonStyle(.plain).disabled(session.listening || session.transcribing).help("Play original").accessibilityLabel("Play original")
                    if !line.translation.isEmpty {
                        Button { session.hidden = true } label: { Image(systemName: "eye.slash").frame(width: 25, height: 25) }
                            .buttonStyle(.plain).help("Hide original").accessibilityLabel("Hide original")
                    }
                }
            }
            if session.page == .live {
                Button("Edit and practice…") { session.copyLiveToDraft() }
            }
        }.padding(20).background(.white, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.ink.opacity(0.10)))
    }

    private func attributed(_ line: StudioLine) -> AttributedString {
        guard let match = session.match else { return AttributedString(line.translation) }
        var result = AttributedString()
        for part in match.pieces {
            var word = AttributedString(part.text)
            if let correct = part.matched {
                word.foregroundColor = correct ? Color.trail : Color(red: 0.72, green: 0.18, blue: 0.13)
                if !correct { word.underlineStyle = .single }
            }
            result.append(word)
        }
        return result
    }

    private var practice: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your turn").font(.system(size: 16, weight: .bold))
                Spacer()
                if let match = session.match {
                    let pass = match.percent >= session.preferences.threshold
                    Text(match.canScore ? "\(match.percent)% matched · " + (pass ? "Passed" : "Try again") : "Names are optional")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(pass ? Color.trail : Color.quiet)
                    Button("Reset") { session.resetAnswer() }.buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                entry("Type the line from memory", text: $session.answer)
                    .focused($writing).onSubmit { session.check(session.answer) }
                    .onChange(of: writing) { _, focused in if focused && session.following { session.pause() } }
                    .disabled(session.listening || session.transcribing)
                Button("Check") { session.check(session.answer) }
                    .disabled(session.answer.isEmpty || session.listening || session.transcribing)
                if session.preferences.recognition.hosted {
                    Button {
                        if session.listening { session.finishRecording() }
                        else if session.transcribing { session.stopAudio() }
                        else { session.beginRecording() }
                    } label: {
                        Label(session.listening ? "Send" : (session.transcribing ? "Cancel" : "Speak"),
                              systemImage: session.listening ? "stop.fill" : "mic.fill")
                    }.buttonStyle(TrailButton(primary: true))
                    if session.listening { Button("Cancel") { session.stopAudio() } }
                } else {
                    Button { session.openSettings(tab: 1) } label: { Label("Set up mic", systemImage: "mic") }
                }
            }
            if session.preferences.recognition.hosted {
                Text(session.listening ? "Recording · Sends to \(session.preferences.recognition.title) when you click Send or after 55 seconds." :
                     session.transcribing ? "Checking…" : "Recordings go to \(session.preferences.recognition.title) for transcription.")
                    .font(.caption).foregroundStyle(Color.quiet)
            }
        }
    }
}
