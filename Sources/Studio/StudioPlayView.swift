import AppKit
import SwiftUI

/// A narrow reader for the space beside a game window.
struct StudioPlayView: View {
    @ObservedObject var session: StudioSession
    @AppStorage("studio.play.pinned") private var pinned = true
    @AppStorage("studio.play.colors") private var colors = true
    @AppStorage("studio.play.english") private var showEnglish = true
    @AppStorage("studio.play.originalFirst") private var originalFirst: Bool?
    @State private var focus: Int?
    @State private var focusText = ""
    @State private var focusLanguage = ""
    @FocusState private var writing: Bool

    private let accent = Color(red: 0.50, green: 0.91, blue: 0.73)
    private let ink = Color(white: 0.96)
    private let quiet = Color(white: 0.72)
    private let tile = Color(white: 0.145)
    private let colorsByGroup = [
        Color(red: 0.37, green: 0.25, blue: 0.53),
        Color(red: 0.10, green: 0.36, blue: 0.38),
        Color(red: 0.46, green: 0.32, blue: 0.11),
        Color(red: 0.21, green: 0.34, blue: 0.54),
        Color(red: 0.46, green: 0.21, blue: 0.33),
        Color(red: 0.29, green: 0.41, blue: 0.21)
    ]
    private var busy: Bool { session.listening || session.transcribing }

    var body: some View {
        VStack(spacing: 0) {
            navigation
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let line = session.current {
                        if !line.speaker.isEmpty {
                            Label(line.speaker, systemImage: "person.crop.circle")
                                .font(.callout.weight(.semibold)).foregroundStyle(accent)
                        }
                        ForEach(line.playLanguages(originalFirst: originalFirst), id: \.self) { id in
                            if id != "en" || line.languages.count < 3 || showEnglish {
                                row(line, id)
                            }
                        }
                        if !line.translation.isEmpty {
                            if colors, let focus { comparison(line, focus) }
                            else if colors && line.languages.contains(where: { !line.segments($0).isEmpty }) {
                                Label("Click a colored phrase to hear it.", systemImage: "cursorarrow.click")
                                    .foregroundStyle(quiet).font(.callout)
                            }
                            practice(line)
                        } else if session.translating {
                            ProgressView("Translating…").controlSize(.small)
                        } else if session.page == .live {
                            Button("Add a translation…") { session.copyLiveToDraft(); expand() }
                        }
                    } else { empty }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            if !session.errorMessage.isEmpty {
                Text(session.errorMessage).font(.callout).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12).textSelection(.enabled)
            }
            Divider()
            footer
        }
        .background(Color(white: 0.105))
        .foregroundStyle(ink).tint(accent)
        .environment(\.colorScheme, .dark)
        .frame(minWidth: 335, minHeight: 440)
        .onAppear { StudioWindow.shared.pin(pinned) }
        .onChange(of: session.current?.id) { _, _ in clearFocus(); writing = false }
        .onChange(of: colors) { _, _ in clearFocus() }
        .onChange(of: showEnglish) { _, _ in clearFocus() }
        .onChange(of: session.practiceHidden) { _, _ in clearFocus() }
        .onChange(of: session.hidden) { _, _ in clearFocus() }
    }

    private func clearFocus() { focus = nil; focusText = ""; focusLanguage = "" }
    private func expand() { session.setPlayView(false) }

    private var navigation: some View {
        HStack(spacing: 8) {
            Button { session.step(-1) } label: { Image(systemName: "chevron.left") }
                .help("Back").accessibilityLabel("Back").disabled((session.position ?? 0) == 0)
            Text(session.position.map { "\($0 + 1) / \(session.count)" } ?? "–")
                .font(.caption.monospacedDigit()).foregroundStyle(quiet)
            Button { session.step(1) } label: { Image(systemName: "chevron.right") }
                .help("Forward").accessibilityLabel("Forward")
                .disabled(session.position == nil || (session.position ?? 0) + 1 >= session.count)
            Spacer(minLength: 2)
            Button {
                if session.playing { session.stopAudio() } else { session.play() }
            } label: {
                Label(session.playing ? "Stop" : "Replay", systemImage: session.playing ? "stop.fill" : "play.fill")
            }.disabled(busy || session.current?.translation.isEmpty != false)
            Button { session.toggleSaved() } label: { Image(systemName: session.bookmarked ? "bookmark.fill" : "bookmark") }
                .disabled(session.current?.translation.isEmpty != false)
                .help(session.bookmarked ? "Remove saved line" : "Save line").accessibilityLabel("Save or remove line")
            Button { pinned.toggle(); StudioWindow.shared.pin(pinned) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
            }.foregroundStyle(pinned ? accent : quiet)
                .help("Keep above the game").accessibilityLabel("Keep above the game")
        }.controlSize(.small).padding(.horizontal, 13).frame(height: 45)
    }

    private func concealed(_ line: StudioLine, _ id: String) -> Bool {
        if id == line.target { return session.practiceHidden }
        return id == line.source && session.hidden && !line.translation.isEmpty
    }

    private func row(_ line: StudioLine, _ id: String) -> some View {
        let practice = id == line.target
        let primary = id == line.playLanguages(originalFirst: originalFirst).first
        let name = StudioLanguage.named(id).name
        let hidden = concealed(line, id)
        let speaking = session.speakingLanguage == id
        let fontSize = max(15, session.preferences.voice(id).size * (primary ? 0.76 : 0.61))
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 12) {
                Text(name).font(.headline).foregroundStyle(primary || speaking ? accent : ink)
                Spacer()
                if practice || (id == line.source && !line.translation.isEmpty) {
                    Button {
                        if practice { session.practiceHidden.toggle() } else { session.hidden.toggle() }
                    } label: {
                        Image(systemName: hidden ? "eye" : "eye.slash")
                    }.help("Hide or show \(name)").accessibilityLabel("Hide or show \(name)")
                }
                Button {
                    if speaking { session.stopAudio() } else { session.play(language: id) }
                } label: { Image(systemName: speaking ? "stop.circle.fill" : "speaker.wave.2.fill") }
                    .disabled(busy).help("Listen in \(name)").accessibilityLabel("Listen in \(name)")
            }.buttonStyle(.plain).foregroundStyle(quiet)
            Group {
                if hidden {
                    Button("Reveal \(name)") {
                        if practice { session.practiceHidden = false } else { session.hidden = false }
                    }
                } else {
                    let parts = colors ? line.segments(id) : []
                    Text(styled(line, id, parts))
                        .font(.system(size: fontSize, weight: primary ? .semibold : .medium))
                        .lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                        .tint(.white)
                        .environment(\.openURL, OpenURLAction { url in
                            guard url.scheme == "sinnoh-phrase", let index = Int(url.lastPathComponent),
                                  parts.indices.contains(index), session.current?.id == line.id, !busy else { return .discarded }
                            let part = parts[index]
                            focus = part.group
                            focusLanguage = id
                            focusText = part.text
                            session.play(language: id, phrase: part.text)
                            return .handled
                        })
                }
            }.frame(maxWidth: .infinity, minHeight: primary ? 63 : 52, alignment: .topLeading)
                .padding(11).background(tile, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(speaking ? accent : .white.opacity(0.07)))
        }
    }

    private func styled(_ line: StudioLine, _ id: String, _ parts: [(text: String, group: Int)]) -> AttributedString {
        var result = AttributedString()
        if id == line.target, let match = session.match {
            for item in match.pieces {
                var word = AttributedString(item.text)
                if let correct = item.matched {
                    word.foregroundColor = correct ? accent : Color(red: 1, green: 0.55, blue: 0.51)
                    if !correct { word.underlineStyle = .single }
                }
                result.append(word)
            }
            return result
        }
        if parts.isEmpty { return AttributedString(line.text(for: id)) }
        for (index, part) in parts.enumerated() {
            var token = AttributedString(part.text)
            if colorsByGroup.indices.contains(part.group) {
                token.backgroundColor = colorsByGroup[part.group].opacity(focus == nil || focus == part.group ? 1 : 0.23)
                token.link = URL(string: "sinnoh-phrase://play/\(index)")
                if focus == part.group { token.underlineStyle = .single }
            }
            result.append(token)
        }
        return result
    }

    private func comparison(_ line: StudioLine, _ selected: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Phrase practice").font(.headline)
                Spacer()
                Button("Slower") { session.play(language: focusLanguage, phrase: focusText, slowly: true) }
                    .disabled(busy)
                Button { clearFocus() } label: { Image(systemName: "xmark") }
                    .help("Clear selection").accessibilityLabel("Clear selection")
            }
            ForEach(line.playLanguages(originalFirst: originalFirst), id: \.self) { id in
                let matching = line.segments(id).filter { $0.group == selected }
                if !concealed(line, id), !(id == "en" && line.languages.count == 3 && !showEnglish) {
                    ForEach(matching.indices, id: \.self) { index in
                        let text = matching[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
                        Button { session.play(language: id, phrase: text) } label: {
                            HStack {
                                Text(id.uppercased()).font(.caption.monospaced().bold()).foregroundStyle(quiet).frame(width: 32)
                                Text(text).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "speaker.wave.2").foregroundStyle(accent)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(busy)
                    }
                }
            }
        }.padding(11).background(tile, in: RoundedRectangle(cornerRadius: 8)).controlSize(.small)
    }

    private func practice(_ line: StudioLine) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Your turn").font(.headline)
                Spacer()
                if let match = session.match {
                    let pass = match.percent >= session.preferences.threshold
                    Text(match.canScore ? "\(match.percent)% · " + (pass ? "Passed" : "Try again") : "Names are optional")
                        .foregroundStyle(pass ? accent : .orange).font(.callout.bold())
                    Button("Reset") { session.resetAnswer() }
                } else {
                    Button { session.play(slowly: true) } label: { Label("Slower", systemImage: "tortoise") }.disabled(busy)
                }
            }
            HStack {
                TextField("Type in \(StudioLanguage.named(line.target).name)", text: $session.answer, axis: .vertical)
                    .lineLimit(1...5).textFieldStyle(.roundedBorder).focused($writing).disabled(busy)
                    .onChange(of: writing) { _, active in if active && session.following { session.pause() } }
                    .onSubmit { session.check(session.answer) }
                Button("Check") { session.check(session.answer) }.disabled(busy || session.answer.isEmpty)
            }
            if session.preferences.recognition.hosted {
                HStack {
                    if session.listening {
                        Button("Send") { session.finishRecording() }.buttonStyle(.borderedProminent)
                    } else if !session.transcribing {
                        Button { session.beginRecording() } label: { Label("Speak", systemImage: "mic.fill") }
                    }
                    if busy { Button("Cancel") { session.stopAudio() } }
                    Text(session.listening ? "Sends to \(session.preferences.recognition.title) after 55 seconds." :
                            session.transcribing ? "Checking…" : "Checked by \(session.preferences.recognition.title)")
                        .foregroundStyle(quiet).font(.caption)
                }
            } else {
                Button("Set up speaking practice…") { session.openSettings(tab: 1) }
                    .buttonStyle(.plain).foregroundStyle(accent)
            }
        }.controlSize(.small).padding(11).background(tile, in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private var empty: some View {
        if session.page == .live {
            Label(session.following ? "Waiting for dialogue" : "Follow the game", systemImage: "gamecontroller")
                .font(.headline)
            Text(session.feedURL.lastPathComponent).textSelection(.enabled).foregroundStyle(quiet)
            Button("Choose a different file…") { expand() }
        } else {
            Text(session.page == .saved ? "Save a line to practice here." : "Add a line and its translation in Studio.")
            Button("Open Studio") { expand() }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if session.page == .live {
                if !session.following, session.preferences.translator.hosted {
                    Text("Lines without translations go to \(session.preferences.translator.title).")
                        .font(.caption).foregroundStyle(quiet)
                }
                if !session.following && session.preferences.autoPlay && session.preferences.speech.hosted {
                    Text("\(session.preferences.speech.title) receives each line for playback.").font(.caption).foregroundStyle(quiet)
                }
                if session.preferences.prepareNext == true {
                    HStack {
                        Label(session.lookAheadStatus, systemImage: "forward.end.fill").lineLimit(1)
                        Spacer()
                        if session.preparedHits > 0 {
                            Text("\(session.preparedHits) used").monospacedDigit()
                        }
                    }.font(.caption.weight(.medium)).foregroundStyle(accent)
                }
                HStack {
                    Circle().fill(session.following ? accent : quiet).frame(width: 7, height: 7)
                    Text(session.following ? session.liveStatus : "Paused").font(.callout).lineLimit(1)
                    Text("\(session.preferences.source.uppercased()) → \(session.preferences.target.uppercased())")
                        .font(.caption.bold()).foregroundStyle(quiet).lineLimit(1)
                    Spacer()
                    Button(session.following ? "Pause" : "Follow game") {
                        if session.following { session.pause() } else { writing = false; session.follow() }
                    }.disabled(busy)
                }
            }
            HStack {
                Button { expand() } label: { Label("Studio", systemImage: "sidebar.left") }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Settings…") { session.openSettings() }.keyboardShortcut(",", modifiers: .command)
                Spacer()
                Menu {
                    Toggle("Original line first", isOn: Binding(
                        get: {
                            originalFirst ?? StudioLine.defaultOriginalFirst(
                                source: session.current?.source ?? session.preferences.source,
                                target: session.current?.target ?? session.preferences.target)
                        },
                        set: { originalFirst = $0 }
                    ))
                    Toggle("Phrase colors", isOn: $colors)
                    Toggle("English meaning", isOn: $showEnglish)
                    Divider()
                    ForEach(StudioPage.allCases) { page in
                        Button(page.rawValue) {
                            session.changePage(page)
                            if page == .custom { expand() }
                        }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Display and practice options")
                    .accessibilityLabel("Display and practice options")
            }
        }.controlSize(.small).padding(13)
    }
}
