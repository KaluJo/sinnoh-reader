import SwiftUI

struct StudioSceneView: View {
    @ObservedObject var session: StudioSession
    @ObservedObject var scene: StudioScene
    @State private var options = false
    private var movie: StudioSceneMovie { scene.movie }
    private var busy: Bool { session.transcribing || session.listening }
    private var clip: StudioClip { scene.clip }
    private var mint: Color { Color(red: 0.48, green: 0.93, blue: 0.72) }
    private var panel: Color { Color(white: 0.145) }
    private var order: StudioOrder { session.preferences.playbackOrder ?? .original }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { session.closeScene() } label: { Image(systemName: "chevron.left") }
                    .help("Back to Studio").accessibilityLabel("Back to Studio")
                Picker("Scene", selection: Binding(get: { scene.selected }, set: { scene.choose($0) })) {
                    ForEach(scene.clips.indices, id: \.self) { Text(scene.clips[$0].name).tag($0) }
                }.labelsHidden().frame(maxWidth: 180)
                Spacer()
                if session.audioLabel != nil {
                    Text(session.audioLabel ?? "").font(.caption.bold()).foregroundStyle(mint)
                }
                Button {
                    if scene.active { scene.pause(); session.stopAudio() }
                    options.toggle()
                } label: { Label("Voices", systemImage: "slider.horizontal.3") }
                    .disabled(busy)
                Button { session.openSettings(tab: 1) } label: { Image(systemName: "gearshape") }
                    .disabled(busy).accessibilityLabel("Speaking settings")
            }.controlSize(.regular).padding(12)
            Divider()
            GeometryReader { layout in
                if layout.size.width < 720 {
                    ScrollView {
                        VStack(spacing: 12) {
                            player.frame(maxWidth: min(layout.size.width - 28, layout.size.height * 0.515))
                            detail
                        }.padding(14)
                    }
                } else {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(alignment: .leading, spacing: 14) {
                            player
                            list
                        }.frame(width: min(layout.size.width * 0.49, layout.size.height * 0.73))
                        ScrollView { detail.padding(1) }
                    }.padding(16)
                }
            }
        }.background(Color(white: 0.085)).foregroundStyle(Color.white).tint(mint).environment(\.colorScheme, .dark)
        .onChange(of: scene.selected) { _,_ in options = false }
    }

    private var player: some View {
        VStack(spacing: 8) {
            StudioMovieFrame(movie: movie).aspectRatio(4/3, contentMode: .fit)
            HStack(spacing: 12) {
                Button { scene.jump(scene.index-1) } label: { Image(systemName: "backward.end.fill") }
                    .disabled(scene.index <= 0).accessibilityLabel("Previous line")
                Button {
                    options = false
                    if scene.active { scene.pause(); session.stopAudio() }
                    else if session.checkpoint { session.continuePlaying() }
                    else { session.stopAudio(); scene.resume() }
                } label: {
                    Label(scene.active ? "Pause" : "Play", systemImage: scene.active ? "pause.fill" : "play.fill")
                        .fontWeight(.semibold).frame(width: 72)
                        .foregroundStyle(Color.black)
                        .padding(.vertical, 5).background(mint, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
                Button { scene.jump(scene.index+1) } label: { Image(systemName: "forward.end.fill") }
                    .disabled(scene.index+1 >= clip.cues.count).accessibilityLabel("Next line")
                Spacer()
                Text("\(max(0,scene.index+1)) / \(clip.cues.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                Button { scene.practiceHere(); options = false } label: { Label("Practice", systemImage: "mic") }
                    .disabled(scene.index < 0)
            }.disabled(!scene.loaded || busy)
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(clip.cues.indices, id: \.self) { i in
                        let cue = clip.cues[i]
                        Button {
                            options = false
                            scene.jump(i)
                        } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(String(format:"%d:%02d",Int(cue.at)/60,Int(cue.at)%60)).font(.caption.monospacedDigit()).foregroundStyle(mint)
                                Text(cue.original).lineLimit(2).multilineTextAlignment(.leading)
                                Spacer()
                                if i == scene.index { Image(systemName: "waveform").foregroundStyle(mint) }
                            }.padding(9).background(i == scene.index ? panel : Color.clear, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
                        }.buttonStyle(.plain).id(i)
                    }
                }.padding(.trailing,6)
            }.disabled(busy).onChange(of: scene.index) { _, i in if i >= 0 { proxy.scrollTo(i,anchor:.center) } }
        }
    }

    @ViewBuilder private var detail: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !session.errorMessage.isEmpty {
                Text(session.errorMessage).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if options { voiceOptions }
            else if let line = session.current {
                HStack {
                    if !line.speaker.isEmpty {
                        Label(line.speaker, systemImage: "person.fill").font(.callout.bold()).foregroundStyle(mint)
                    } else { Text("Dialogue").font(.headline) }
                    Spacer()
                    Button {
                        session.repeatLine.toggle()
                        if session.repeatLine { session.playOrder() } else { session.stopAudio() }
                    } label: { Image(systemName: "repeat.1").foregroundStyle(session.repeatLine ? mint : .secondary) }
                        .help("Repeat line").accessibilityLabel("Repeat line")
                    Button {
                        if session.playing { session.stopAudio() }
                        else { session.playOrder() }
                    } label: { Label(session.playing ? "Stop" : "Replay", systemImage: session.playing ? "stop.fill" : "play.fill") }
                }.disabled(busy)
                let first = session.order.first ?? line.source
                ForEach([first, first == line.source ? line.target : line.source], id: \.self) { id in
                    StudioLineCard(session: session, line: line, id: id)
                }
                StudioPracticePanel(session: session, compact: true)
            } else {
                Text(clip.name).font(.title.bold())
                Text("Press Play to hear the dialogue, or choose a line to start there.").foregroundStyle(.secondary)
            }
        }.frame(maxWidth:.infinity, alignment:.topLeading)
    }
    private var voiceOptions: some View {
        VStack(alignment:.leading, spacing:14) {
            HStack {
                Text("Voices and practice").font(.headline)
                Spacer()
                Button("Done") { options = false }
            }
            Toggle("Read dialogue aloud",isOn:$scene.voiceEnabled)
            Picker("Play in order",selection:Binding(get:{ order },set:{session.setSceneOptions(order:$0)})) {
                ForEach(StudioOrder.allCases) { Text($0.title(clip.source,clip.target)).tag($0) }
            }.disabled(!scene.voiceEnabled)
            ForEach([clip.source,clip.target],id:\.self) { id in
                let voice = session.preferences.voice(id)
                Text(StudioLanguage.named(id).name).font(.headline).foregroundStyle(mint)
                slider("Speed", voice.speed, 0.5...2, String(format:"%.2f×",voice.speed)) { session.setSceneOptions(language:id,speed:$0) }
                slider("Volume", voice.volume, 0...1, "\(Int((voice.volume*100).rounded()))%") { session.setSceneOptions(language:id,voiceLevel:$0) }
            }
            Divider()
            let level = session.preferences.gameVolume ?? 0.46
            slider("Game sound", level, 0...1, "\(Int((level*100).rounded()))%") { session.setSceneOptions(volume:$0) }
            Picker("Practice",selection:Binding(get:{session.preferences.practiceOriginal ?? (clip.target == "en")},set:{session.setSceneOptions(original:$0)})) {
                Text(StudioLanguage.named(clip.source).name).tag(true)
                Text(StudioLanguage.named(clip.target).name).tag(false)
            }
            Toggle("Pause for speaking practice",isOn:$scene.checkpoints)
            Button("Speaking and repeat settings…") { session.openSettings(tab:4) }
        }.padding(14).background(panel,in:RoundedRectangle(cornerRadius:12))
    }
    private func slider(_ title:String,_ value:Double,_ range:ClosedRange<Double>,_ amount:String,change:@escaping (Double)->Void) -> some View {
        HStack {
            Text(title).frame(width:92,alignment:.leading)
            Slider(value:Binding(get:{value},set:change),in:range,step:0.05).accessibilityLabel(title)
            Text(amount).monospacedDigit().frame(width:60,alignment:.trailing)
        }
    }
}

struct StudioLineCard: View {
    @ObservedObject var session: StudioSession
    let line: StudioLine
    let id: String
    private var busy: Bool { session.transcribing || session.listening }
    private var mint: Color { Color(red: 0.48, green: 0.93, blue: 0.72) }
    private var panel: Color { Color(white: 0.145) }

    var body: some View {
        let active = session.speakingLanguage == id
        let concealed = id == line.source ? session.hidden : session.practiceHidden
        let test = id == session.practiceLanguage
        let size = session.preferences.voice(id).size
        return VStack(alignment:.leading, spacing:6) {
            HStack {
                Text(StudioLanguage.named(id).name).font(.callout.bold()).foregroundStyle(active || test ? mint : .secondary)
                Spacer()
                Button {
                    if id == line.source { session.hidden.toggle() } else { session.practiceHidden.toggle() }
                } label: { Image(systemName: concealed ? "eye" : "eye.slash") }.accessibilityLabel("Show or hide line")
                Button { session.play(language: id) } label: { Image(systemName: active ? "waveform" : "speaker.wave.2.fill") }
                    .disabled(busy).accessibilityLabel("Hear this line")
            }.buttonStyle(.plain)
            if !concealed {
                TimelineView(.periodic(from: .now, by: active ? 0.055 : 3600)) { _ in
                    Text(session.reading(AttributedString(line.text(for:id)), language:id, dark:true))
                }.font(.system(size: max(16,size * (test ? 0.8 : 0.59)), weight: test ? .semibold : .medium))
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(panel,in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(active ? mint : .white.opacity(0.09)))
    }
}

private struct StudioMovieFrame: View {
    @ObservedObject var movie: StudioSceneMovie
    var body: some View {
        ZStack {
            Color.black
            if let frame = movie.frame {
                Image(nsImage:frame).resizable().interpolation(.none).aspectRatio(contentMode:.fit)
            }
        }.clipShape(RoundedRectangle(cornerRadius:10))
    }
}
