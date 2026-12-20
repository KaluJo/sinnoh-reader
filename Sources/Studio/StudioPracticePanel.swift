import SwiftUI

/// The target words stay in the reader above this panel. Only the learner's
/// answer belongs here, so recording doesn't replace the line they're reading.
struct StudioPracticePanel: View {
    @ObservedObject var session: StudioSession
    let compact: Bool
    @FocusState private var writing: Bool
    @State private var typing = false
    @State private var draft = ""

    private var language: String { StudioLanguage.named(session.practiceLanguage).name }
    private var live: Bool { session.preferences.wordFeedback }
    private var hosted: Bool { session.preferences.recognition.hosted }
    private var busy: Bool { session.listening || session.transcribing }
    private var hasAnswer: Bool { session.hasTake || session.match != nil || !draft.isEmpty }
    private var result: Int? { session.match.flatMap { $0.canScore ? $0.percent : nil } }
    private var goal: Int { session.preferences.threshold }
    private var ink: Color { compact ? Color(white: 0.97) : .ink }
    private var muted: Color { compact ? Color(white: 0.76) : .quiet }
    private var accent: Color { compact ? Color(red: 0.50, green: 0.91, blue: 0.73) : .trail }
    private var fill: Color { compact ? Color(red: 0.28, green: 0.85, blue: 0.53) : Color(red: 0.10, green: 0.63, blue: 0.37) }
    private var backdrop: Color { compact ? Color(white: 0.145) : .white }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            progress
            status
            answer
            controls
            if !busy && (session.hasTake || session.checkpoint) { review }
            if hosted {
                Text(notice).font(.system(size: 12)).foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: compact ? 13 : 14))
        .foregroundStyle(ink)
        .buttonStyle(.plain)
        .padding(compact ? 12 : 15)
        .background(backdrop, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13)
            .stroke(session.checkpoint ? accent.opacity(0.75) : ink.opacity(0.10), lineWidth: 1))
        .onAppear { if !session.hasTake && !busy { draft = session.answer } }
        .onChange(of: session.answer) { _, value in
            if !busy && !session.hasTake && !writing { draft = value }
        }
        .onChange(of: session.current?.id) { _, _ in clearDraft() }
        .onChange(of: session.practiceLanguage) { _, _ in clearDraft() }
        .onChange(of: writing) { _, active in
            if active {
                session.scene?.pause()
                session.game?.stop()
                if session.following { session.pause() }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Practice \(language)").font(.system(size: compact ? 15 : 17, weight: .bold))
                .lineLimit(2).minimumScaleFactor(0.88).fixedSize(horizontal: false, vertical: true).help(language)
            Spacer(minLength: 0)
            if hosted {
                Button { session.openSettings(tab: 1) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: live ? "waveform" : "slider.horizontal.3")
                        Text(live ? "Live" : "Live off")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(live ? accent : muted)
                    .padding(.horizontal, 7).frame(height: 23)
                    .background((live ? accent : ink).opacity(0.10), in: Capsule())
                }
                .fixedSize().disabled(busy)
                .help("Change live word feedback in Services")
                .accessibilityLabel("Live word feedback \(live ? "on" : "off"). Open Services")
            }
            if session.match?.canScore != false {
                Text("\(result ?? 0)%")
                    .font(.system(size: compact ? 21 : 24, weight: .bold, design: .rounded))
                    .monospacedDigit().foregroundStyle(result == nil ? muted : accent)
                    .fixedSize().accessibilityHidden(true)
            }
        }
    }

    private var progress: some View {
        GeometryReader { g in
            let width = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.11))
                Capsule().fill(fill)
                    .frame(width: width * CGFloat(result ?? 0) / 100)
                    .animation(.easeOut(duration: 0.18), value: result)
                if goal < 100 {
                    Capsule().fill(ink.opacity(0.65)).frame(width: 2, height: 12)
                        .offset(x: width * CGFloat(goal) / 100 - 1)
                }
            }
        }
        .frame(height: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Word match")
        .accessibilityValue(session.match?.canScore == false ? "No words to score" : "\(result ?? 0) percent. Goal \(goal) percent.")
    }

    private var statusText: String {
        if session.listening { return live ? "Listening" : "Recording" }
        if session.transcribing { return "Checking…" }
        if session.playingTake { return "Playing your take" }
        if session.playingPrompt { return "Your turn. Tap Speak when you’re ready." }
        if session.playing { return "Playing example" }
        if session.match?.canScore == false { return "Names don’t count toward your score." }
        if session.passed { return "Passed · Goal \(goal)%" }
        if result != nil { return "Try again · Goal \(goal)%" }
        return "Match \(goal)% of the words to pass."
    }

    private var status: some View {
        HStack(spacing: 7) {
            if session.listening {
                Image(systemName: "mic.fill").foregroundStyle(accent)
            } else if session.transcribing {
                ProgressView().controlSize(.small)
            } else if session.passed && result != nil {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
            }
            Text(statusText).lineLimit(1).minimumScaleFactor(0.86)
            if session.listening && live {
                HStack(spacing: 2) {
                    ForEach(0..<12, id: \.self) { index in
                        Capsule().fill(session.micLevel * 12 > Double(index) ? fill : ink.opacity(0.16))
                            .frame(width: 4, height: 13)
                    }
                }.accessibilityElement(children: .ignore)
                    .accessibilityLabel("Microphone level").accessibilityValue("\(Int(session.micLevel * 100)) percent")
            }
            Spacer(minLength: 0)
            if hasAnswer && !busy {
                Button("Reset") { clearDraft(); session.resetAnswer() }
                    .foregroundStyle(accent).fixedSize().help("Clear the score, answer and recording")
            }
        }.font(.system(size: 12.5, weight: .medium)).foregroundStyle(muted).frame(height: 18)
    }

    @ViewBuilder private var answer: some View {
        if busy || (session.hasTake && !typing) {
            HStack(spacing: 6) {
                if session.answer.isEmpty {
                    Text(session.listening ? "Say the line aloud." : "Waiting for words…").foregroundStyle(muted)
                } else {
                    Text("Heard").font(.caption.weight(.semibold)).foregroundStyle(accent)
                        .fixedSize().accessibilityHidden(true)
                    Text(session.answer).lineLimit(2).truncationMode(.head)
                        .textSelection(.enabled).help(session.answer)
                        .accessibilityLabel("Heard \(session.answer)")
                }
                Spacer(minLength: 0)
                if !busy {
                    Button { draft = session.answer; typing = true; writing = true } label: { Label("Type", systemImage: "keyboard") }
                        .fixedSize().foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 6).frame(minHeight: 33)
            .background(ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
        } else {
            HStack(spacing: 7) {
                TextField("Type in \(language)", text: $draft)
                    .textFieldStyle(.plain).focused($writing).onSubmit(check)
                    .padding(.horizontal, 9).frame(height: 33)
                    .background(ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(writing ? accent : ink.opacity(0.12)))
                action("Check", primary: !hosted, perform: check)
                    .fixedSize().disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            if busy {
                if session.listening {
                    action("Finish", "stop.fill", primary: true) { session.finishRecording() }
                }
                action("Cancel", "xmark") { session.stopAudio() }
                if session.checkpoint { advance }
            } else {
                if hosted {
                    action("Speak", "mic.fill", primary: true) {
                        writing = false
                        typing = false
                        session.beginRecording()
                    }
                } else {
                    action("Set up mic", "mic") { session.openSettings(tab: 1) }
                }
                if session.playing {
                    action("Stop", "stop.fill") { session.stopAudio() }
                } else {
                    action("Hear example", "play.fill") { session.play(language: session.practiceLanguage) }
                }
                action("Slower", "tortoise") { session.play(language: session.practiceLanguage, slowly: true) }
            }
        }
    }

    private var review: some View {
        HStack(spacing: 6) {
            if session.hasTake {
                action("My take", "waveform") { session.playTake() }
                action("Compare", "arrow.left.arrow.right") { session.playTake(compare: true) }
                    .help("Hear the example, then your recording")
            }
            if session.checkpoint { advance }
        }
    }

    private var advance: some View {
        action(session.passed ? "Continue" : "Skip", "arrow.right", primary: session.passed) {
            clearDraft()
            session.continuePlaying()
        }
    }

    private var notice: String {
        if live { return "ElevenLabs receives live audio when you tap Speak." }
        return "Your recording goes to \(session.preferences.recognition.title) when you finish or after 55 seconds."
    }

    private func action(_ title: String, _ symbol: String? = nil, primary: Bool = false,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            ViewThatFits(in: .horizontal) {
                if let symbol { Label(title, systemImage: symbol).fixedSize() }
                Text(title).lineLimit(1).minimumScaleFactor(0.86)
            }
            .font(.system(size: compact ? 12.5 : 13, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 33)
            .foregroundStyle(primary ? (compact ? Color.pine : Color.white) : ink)
            .background(primary ? accent : ink.opacity(0.085), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
    }

    private func clearDraft() { writing = false; typing = false; draft = "" }
    private func check() {
        writing = false
        session.check(draft)
    }
}
