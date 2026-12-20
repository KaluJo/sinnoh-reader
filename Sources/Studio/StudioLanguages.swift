import Foundation
#if os(macOS)
import CoreFoundation
#endif

struct StudioLanguage: Identifiable, Hashable {
    let id: String
    let name: String
    let locale: String
    let translationName: String
    let azureVoice: String
    fileprivate let story: [String]

    private init(_ id: String, _ name: String, _ locale: String, _ voice: String,
                 as translationName: String? = nil, story: [String]) {
        self.id = id
        self.name = name
        self.locale = locale
        self.translationName = translationName ?? name
        self.azureVoice = "\(locale)-\(voice)Neural"
        self.story = story
    }

    static func named(_ id: String) -> Self {
        all.first { $0.id == id } ?? all[0]
    }

    // Voice IDs from https://learn.microsoft.com/azure/ai-services/speech-service/language-support?tabs=tts
    // Speech services group Zurich under German (Switzerland). Use a separate
    // language ID so dialect text never shares a translation with Standard German.
    static let all: [StudioLanguage] = [
        .init("en", "English", "en-US", "Aria", as: "American English", story: [
            "Did you hear that?",
            "It came from under the bridge.",
            "Look! A fox with a sandwich!",
            "Hey, that’s my lunch!",
            "Should we chase it?",
            "Too late. There’s nothing left but crumbs."
        ]),
        .init("de", "German", "de-DE", "Katja", as: "Standard German (Hochdeutsch)", story: [
            "Hast du das gehört?",
            "Das kam von unter der Brücke.",
            "Guck mal! Ein Fuchs mit einem Sandwich!",
            "Hey, das ist mein Mittagessen!",
            "Sollen wir ihm hinterherlaufen?",
            "Zu spät. Nur noch Krümel übrig."
        ]),
        .init("gsw", "Swiss German (Zurich)", "de-CH", "Leni",
              as: "Züridüütsch (spoken Zurich Swiss German). Use everyday Zurich spelling and idioms, including nöd, öppis, hät, and gsi where natural. Use the conversational perfect for past events.", story: [
            "Häsch das ghört?",
            "Das isch vo under de Brugg cho.",
            "Lueg! En Fuchs mit eme Sandwich!",
            "He, das isch min Zmittag!",
            "Sölled mer em naaspringe?",
            "Z spaat. S hät nume no Brösmeli."
        ]),
        .init("sv", "Swedish", "sv-SE", "Sofie", story: [
            "Hörde du det där?",
            "Det lät som om det kom från under bron.",
            "Titta! En räv med en macka!",
            "Hallå, det där är ju min lunch!",
            "Ska vi springa efter den?",
            "För sent. Det är bara smulor kvar."
        ]),
        .init("ja", "Japanese", "ja-JP", "Nanami", as: "Conversational Japanese using standard kanji and kana", story: [
            "今の音、聞こえた？",
            "橋の下からだよ。",
            "見て！キツネがサンドイッチをくわえてる！",
            "あっ、それ、私のお昼ごはん！",
            "追いかける？",
            "もう遅いよ。パンくずしか残ってない。"
        ]),
        .init("ko", "Korean", "ko-KR", "SunHi", as: "Korean in Hangul. Match each speaker’s level of formality to the situation.", story: [
            "방금 그 소리 들었어?",
            "다리 밑에서 났어.",
            "저기 봐! 여우가 샌드위치를 물고 있어!",
            "어, 저거 내 점심인데!",
            "쫓아갈까?",
            "이미 늦었어. 빵 부스러기만 남았네."
        ]),
        .init("zh-Hans", "Chinese (Simplified)", "zh-CN", "Xiaoxiao", as: "Mandarin Chinese in Simplified Chinese characters", story: [
            "你听到刚才的声音了吗？",
            "是从桥底下传来的。",
            "快看！一只狐狸叼着三明治！",
            "哎，那是我的午饭！",
            "要不要追上去？",
            "来不及了。只剩下面包屑了。"
        ]),
        .init("zh-Hant", "Chinese (Traditional)", "zh-TW", "HsiaoChen", as: "Taiwanese Mandarin in Traditional Chinese characters", story: [
            "你有聽到剛剛的聲音嗎？",
            "是從橋下傳來的。",
            "快看！有隻狐狸叼著三明治！",
            "欸，那是我的午餐！",
            "要不要追上去？",
            "來不及了。只剩麵包屑了。"
        ]),
        .init("fr", "French", "fr-FR", "Denise", story: [
            "T’as entendu ça ?",
            "Ça venait de sous le pont.",
            "Regarde ! Un renard avec un sandwich !",
            "Hé, c’est mon déjeuner !",
            "On lui court après ?",
            "Trop tard. Il ne reste que des miettes."
        ]),
        .init("it", "Italian", "it-IT", "Elsa", story: [
            "Hai sentito?",
            "Veniva da sotto il ponte.",
            "Guarda! Una volpe con un panino!",
            "Ehi, quello è il mio pranzo!",
            "La inseguiamo?",
            "Troppo tardi. Sono rimaste solo le briciole."
        ]),
        .init("es", "Spanish", "es-ES", "Elvira", as: "Spanish as spoken in Spain", story: [
            "¿Has oído eso?",
            "Venía de debajo del puente.",
            "¡Mira! ¡Un zorro con un bocadillo!",
            "¡Eh, esa es mi comida!",
            "¿Corremos detrás de él?",
            "Demasiado tarde. Solo quedan las migas."
        ]),
        .init("pt", "Portuguese (Brazil)", "pt-BR", "Francisca", as: "Brazilian Portuguese", story: [
            "Você ouviu isso?",
            "Veio debaixo da ponte.",
            "Olha! Uma raposa com um sanduíche!",
            "Ei, esse é o meu almoço!",
            "Vamos correr atrás dela?",
            "Tarde demais. Só sobraram as migalhas."
        ]),
        .init("nl", "Dutch", "nl-NL", "Fenna", story: [
            "Hoorde je dat?",
            "Het kwam onder de brug vandaan.",
            "Kijk! Een vos met een broodje!",
            "Hé, dat is mijn lunch!",
            "Zullen we erachteraan rennen?",
            "Te laat. Er zijn alleen nog kruimels over."
        ]),
        .init("id", "Indonesian", "id-ID", "Gadis", story: [
            "Kamu dengar suara tadi?",
            "Dari bawah jembatan.",
            "Lihat! Ada rubah bawa roti lapis!",
            "Hei, itu makan siangku!",
            "Kita kejar, yuk?",
            "Terlambat. Tinggal remah-remahnya."
        ]),
        .init("th", "Thai", "th-TH", "Premwadee", story: [
            "ได้ยินเสียงเมื่อกี้ไหม",
            "เสียงมาจากใต้สะพาน",
            "ดูสิ! จิ้งจอกคาบแซนด์วิชมา!",
            "เฮ้ นั่นมื้อเที่ยงของฉันนะ!",
            "วิ่งตามไปดีไหม",
            "ไม่ทันแล้ว เหลือแต่เศษขนมปัง"
        ]),
        .init("vi", "Vietnamese", "vi-VN", "HoaiMy", story: [
            "Cậu có nghe thấy tiếng gì không?",
            "Tiếng đó phát ra từ dưới gầm cầu.",
            "Nhìn kìa! Một con cáo đang ngậm bánh mì kẹp!",
            "Ơ, đấy là bữa trưa của tớ mà!",
            "Mình đuổi theo nó nhé?",
            "Muộn rồi. Chỉ còn vụn bánh mì thôi."
        ]),
        .init("ar", "Arabic", "ar-SA", "Zariyah", as: "Modern Standard Arabic", story: [
            "هل سمعت ذلك الصوت؟",
            "جاء من تحت الجسر.",
            "انظر! ثعلب يحمل شطيرة!",
            "مهلًا، هذا غدائي!",
            "هل نركض خلفه؟",
            "فات الأوان. لم يبقَ إلا الفتات."
        ]),
        .init("tr", "Turkish", "tr-TR", "Emel", story: [
            "O sesi duydun mu?",
            "Köprünün altından geldi.",
            "Bak! Ağzında sandviç olan bir tilki!",
            "Hey, o benim öğle yemeğim!",
            "Peşinden koşalım mı?",
            "Çok geç. Geriye sadece kırıntılar kaldı."
        ]),
        .init("hi", "Hindi", "hi-IN", "Swara", as: "Hindi in Devanagari script", story: [
            "तुमने वो आवाज़ सुनी?",
            "पुल के नीचे से आई थी।",
            "देखो! लोमड़ी के मुँह में सैंडविच है!",
            "अरे, वो तो मेरा दोपहर का खाना है!",
            "उसके पीछे भागें?",
            "अब देर हो गई। बस चूरा बचा है।"
        ]),
        .init("pl", "Polish", "pl-PL", "Zofia", story: [
            "Słyszysz to?",
            "Ten dźwięk dochodził spod mostu.",
            "Patrz! Lis z kanapką!",
            "Hej, to mój obiad!",
            "Gonimy go?",
            "Za późno. Zostały tylko okruszki."
        ]),
        .init("da", "Danish", "da-DK", "Christel", story: [
            "Hørte du det?",
            "Lyden kom fra under broen.",
            "Se! En ræv med en sandwich!",
            "Hov, det er min frokost!",
            "Skal vi løbe efter den?",
            "For sent. Der er kun krummer tilbage."
        ]),
        .init("no", "Norwegian (Bokmål)", "nb-NO", "Pernille", story: [
            "Hørte du det?",
            "Det kom fra under brua.",
            "Se! En rev med ei brødskive!",
            "Hei, det er lunsjen min!",
            "Skal vi løpe etter den?",
            "For sent. Det er bare smuler igjen."
        ]),
        .init("fi", "Finnish", "fi-FI", "Noora", story: [
            "Kuulitko tuon?",
            "Se kuului sillan alta.",
            "Katso! Ketulla on voileipä suussa!",
            "Hei, se on minun lounaani!",
            "Juostaanko sen perään?",
            "Liian myöhäistä. Vain murut ovat jäljellä."
        ]),
        .init("uk", "Ukrainian", "uk-UA", "Polina", story: [
            "Чуєш цей звук?",
            "Він долинав з-під мосту.",
            "Дивись! Лисиця з бутербродом!",
            "Гей, це ж мій обід!",
            "Побіжимо за нею?",
            "Запізно. Лишилися тільки крихти."
        ]),
        .init("el", "Greek", "el-GR", "Athina", story: [
            "Το άκουσες αυτό;",
            "Ακούστηκε κάτω από τη γέφυρα.",
            "Κοίτα! Μια αλεπού με ένα σάντουιτς!",
            "Έι, αυτό είναι το μεσημεριανό μου!",
            "Να την κυνηγήσουμε;",
            "Πολύ αργά. Μόνο ψίχουλα έμειναν."
        ]),
        .init("ru", "Russian", "ru-RU", "Svetlana", story: [
            "Слышишь этот звук?",
            "Он доносился из-под моста.",
            "Смотри! Лиса с бутербродом!",
            "Эй, это же мой обед!",
            "Побежим за ней?",
            "Поздно. Одни крошки остались."
        ])
    ]
}

struct StudioSample {
    let speaker: String
    private let turn: Int

    static let all = StudioLanguage.named("en").story.indices.map {
        StudioSample(speaker: $0.isMultiple(of: 2) ? "Scout" : "Hiker", turn: $0)
    }

    func line(_ languageID: String) -> String {
        StudioLanguage.named(languageID).story[turn]
    }
}

/// Reading coverage, measured against the line on screen. Speech recognizers
/// often split compounds or supply punctuation in different places.
struct StudioMatch {
    let percent: Int
    let pieces: [(text: String, matched: Bool?)]
    let canScore: Bool
    private let scores: [Double?]
    private let heardNames: Set<[String]>

    init(target: String, heard: String, ignoring names: [String] = []) {
        let ignored = names.map { Self.parts($0).compactMap(\.key) }.filter { !$0.isEmpty }
        let source = Self.parts(target)
        let targetWords = Self.scoredWords(source, ignoring: ignored)
        let spoken = Self.scoredWords(Self.parts(heard), ignoring: ignored)
        let credit = Self.coverage(targetWords.words.map(\.key), spoken.words.map(\.key))
        var scores = [Double?](repeating: nil, count: source.count)
        for (word, value) in zip(targetWords.words, credit) { scores[word.offset] = value }
        self.init(text: source.map(\.text), scores: scores, heardNames: spoken.names)
    }

    private init(text: [String], scores: [Double?], heardNames: Set<[String]>) {
        self.scores = scores
        self.heardNames = heardNames
        pieces = zip(text, scores).map { (word, score) in (word, score.map { $0 == 1 }) }
        let credit = scores.compactMap { $0 }
        canScore = !credit.isEmpty
        percent = canScore ? Int(floor(100 * credit.reduce(0, +) / Double(credit.count) + 1e-9)) : 0
    }

    /// A recognizer may send the same partial many times. Each position earns
    /// its best score just once, even if several positions spell the same word.
    func accumulating(_ prior: StudioMatch?) -> StudioMatch {
        guard let prior, pieces.elementsEqual(prior.pieces, by: {
            $0.text == $1.text && ($0.matched == nil) == ($1.matched == nil)
        }) else { return self }
        let best = zip(scores, prior.scores).map { current, old -> Double? in
            guard let current, let old else { return nil }
            return max(current, old)
        }
        return Self(text: pieces.map(\.text), scores: best, heardNames: heardNames.union(prior.heardNames))
    }

    private struct Part {
        let text: String
        let key: String?
    }

    private static func parts(_ text: String) -> [Part] {
        var parts: [Part] = []
        var word = ""
        func finishWord() {
            guard !word.isEmpty else { return }
            let folded = word.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
            // Arabic vowel marks and the dotted I's combining dot are often
            // missing in transcripts. Preserve vowels and tones in other scripts.
            let key = folded.unicodeScalars.filter {
                !(0x064B...0x065F).contains($0.value) && $0.value != 0x0640 && $0.value != 0x0307
            }
            var normalized = String(key).precomposedStringWithCanonicalMapping
            if let value = normalized.unicodeScalars.first?.value, (0x30A1...0x30F6).contains(value) {
                normalized = normalized.applyingTransform(.hiraganaToKatakana, reverse: true) ?? normalized
            }
            parts.append(Part(text: word, key: normalized.isEmpty ? nil : normalized))
            word = ""
        }
        for character in text {
            guard character.isLetter || character.isNumber else {
                finishWord()
                parts.append(Part(text: String(character), key: nil))
                continue
            }
            // Keep the learner’s original graphemes. In these scripts a space
            // can separate arbitrary groups, or be absent from the entire line.
            switch character.unicodeScalars.first!.value {
            case 0x0E00...0x0E7F, 0x3040...0x30FF, 0x3400...0x9FFF,
                 0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x323AF:
                finishWord()
                word.append(character)
                finishWord()
            default:
                word.append(character)
            }
        }
        finishWord()
        return parts
    }

    private static func scoredWords(_ parts: [Part], ignoring names: [[String]])
        -> (words: [(offset: Int, key: String)], names: Set<[String]>) {
        let words = parts.enumerated().compactMap { offset, part in
            part.key.map { (offset: offset, key: $0) }
        }
        guard !names.isEmpty else { return (words, []) }
        let keys = words.map(\.key)
        var skipped = Set<Int>()
        var found = Set<[String]>()
        for name in names where name.count <= keys.count {
            for start in keys.indices where keys[start...].starts(with: name) {
                skipped.formUnion(start..<(start + name.count))
                found.insert(name)
            }
        }
        return (words.indices.filter { !skipped.contains($0) }.map { words[$0] }, found)
    }

    // Use the same boundaries for color and scoring. “Ann” can light up in
    // both lines, but never in “Anna”, and never adds to the denominator.
    func nameRanges(in text: String) -> [Range<Int>] {
        guard !heardNames.isEmpty else { return [] }
        let pieces = Self.parts(text)
        let scored = Set(Self.scoredWords(pieces, ignoring: Array(heardNames)).words.map(\.offset))
        var start = 0
        return pieces.enumerated().compactMap { i, piece in
            let end = start + piece.text.count
            defer { start = end }
            guard piece.key != nil, !scored.contains(i) else { return nil }
            return start..<end
        }
    }

    private static func coverage(_ target: [String], _ heard: [String]) -> [Double] {
        var credit = align(target, heard)
        guard !heard.isEmpty, credit.contains(where: { $0 < 1 }) else { return credit }
        // Even a short retry can contain a compound split by the recognizer.
        let compounds = Set(target.filter { $0.count >= 5 })
        if !compounds.isEmpty && heard.count > 1 {
            var joined: [String] = []
            var i = 0
            while i < heard.count {
                var end = i + 1
                var word = heard[i]
                for j in end..<min(i + 6, heard.count) {
                    word += heard[j]
                    if compounds.contains(word) { end = j + 1 }
                }
                joined.append(heard[i..<end].joined())
                i = end
            }
            if joined.count < heard.count {
                let candidate = align(target, joined)
                if candidate.reduce(0, +) > credit.reduce(0, +) { credit = candidate }
            }
        }
        #if os(macOS)
        // Only try Japanese readings if kana are present. Pure Chinese text
        // stays on the literal path. Don't double-count alternate readings.
        let all = target + heard
        if all.contains(where: { $0.first?.isKana == true }),
           all.contains(where: { $0.first?.isKanji == true }) {
            let expected = readings(target)
            let spoken = readings(heard)
            let aligned = align(expected.flatMap(\.sounds), spoken.flatMap(\.sounds))
            var candidate = [Double](repeating: 0, count: target.count)
            var index = 0
            for group in expected {
                let end = index + group.sounds.count
                if aligned[index..<end].allSatisfy({ $0 == 1 }) {
                    for i in group.indices { candidate[i] = 1 }
                }
                index = end
            }
            if candidate.reduce(0, +) > credit.reduce(0, +) { credit = candidate }
        }
        #endif
        return credit
    }

    #if os(macOS)
    private typealias Reading = (indices: Range<Int>, sounds: [String])

    private static func readings(_ keys: [String]) -> [Reading] {
        var groups: [Reading] = []
        let text = keys.joined() as CFString
        // Only complete tokens whose boundaries coincide with display pieces
        // can replace literal text. CFStringTokenizer reports UTF-16 offsets.
        var indexAt = [0: 0]
        var offset = 0
        for (i, key) in keys.enumerated() {
            offset += key.utf16.count
            indexAt[offset] = i + 1
        }
        var cursor = 0
        func appendLiteral(until end: Int) {
            for i in cursor..<end { groups.append((i..<(i+1), [keys[i]])) }
        }
        if let tokenizer = CFStringTokenizerCreate(nil, text, CFRangeMake(0, offset),
                kCFStringTokenizerUnitWord, Locale(identifier: "ja") as CFLocale) {
            while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
                let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
                guard let start = indexAt[token.location], start >= cursor,
                      let end = indexAt[token.location + token.length],
                      keys[start..<end].contains(where: { $0.first?.isKanji == true }),
                      let latin = CFStringTokenizerCopyCurrentTokenAttribute(
                        tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String,
                      let kana = latin.applyingTransform(.latinToHiragana, reverse: false),
                      !kana.isEmpty, kana.allSatisfy(\.isKana) else { continue }
                appendLiteral(until: start)
                groups.append((start..<end, kana.map(String.init)))
                cursor = end
            }
        }
        appendLiteral(until: keys.count)
        return groups
    }
    #endif

    /// Align in order so one occurrence cannot satisfy two repeated words.
    /// Score gaps between exact matches separately, including split compounds.
    private static func align(_ target: [String], _ heard: [String]) -> [Double] {
        guard !target.isEmpty else { return [] }
        if target.joined() == heard.joined() { return Array(repeating: 1, count: target.count) }
        var credit = Array(repeating: 0.0, count: target.count)
        guard !heard.isEmpty else { return credit }
        // Eliminate words without a counterpart before finding exact matches.
        // This keeps unrelated long transcripts in different scripts inexpensive.
        let shared = Set(target).intersection(heard)
        let left = target.indices.filter { shared.contains(target[$0]) }
        let right = heard.indices.filter { shared.contains(heard[$0]) }
        let edits = right.map { heard[$0] }.difference(from: left.map { target[$0] })
        var omitted = Set<Int>()
        var added = Set<Int>()
        for edit in edits {
            switch edit {
            case .remove(let i, _, _): omitted.insert(left[i])
            case .insert(let i, _, _): added.insert(right[i])
            }
        }
        let anchors = left.filter { !omitted.contains($0) } + [target.count]
        let positions = right.filter { !added.contains($0) } + [heard.count]
        var first = 0
        var spokenFirst = 0
        for (end, spokenEnd) in zip(anchors, positions) {
            if end < target.count { credit[end] = 1 }
            if first < end && spokenFirst < spokenEnd {
                let expected = target[first..<end]
                let spoken = heard[spokenFirst..<spokenEnd]
                if expected.joined() == spoken.joined() {
                    for i in expected.indices { credit[i] = 1 }
                } else if expected.count == spoken.count {
                    for (i, word) in zip(expected.indices, spoken) {
                        credit[i] = typoCredit(target[i], word)
                    }
                } else if expected.count == 1 || spoken.count == 1 {
                    let fraction = typoCredit(expected.joined(), spoken.joined())
                    for i in expected.indices { credit[i] = fraction }
                }
            }
            first = end + 1
            spokenFirst = spokenEnd + 1
        }
        return credit
    }

    private static func typoCredit(_ target: String, _ heard: String) -> Double {
        let length = target.count
        guard (5...100).contains(length), abs(length - heard.count) <= 1 else { return 0 }
        let changes = heard.difference(from: target)
        guard changes.count <= 2 else { return 0 }
        if case let .remove(a, _, _)? = changes.removals.first,
           case let .insert(b, _, _)? = changes.insertions.first, abs(a - b) > 1 { return 0 }
        return 1 - 1 / Double(length)
    }
}

#if os(macOS)
private extension Character {
    var isKana: Bool { (0x3040...0x30FF).contains(unicodeScalars.first!.value) }
    var isKanji: Bool { (0x3400...0x9FFF).contains(unicodeScalars.first!.value) }
}
#endif
