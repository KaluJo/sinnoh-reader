import Foundation

enum StudioPhrases {
    typealias Part = (text: String, group: Int)

    // Keep each spoken chunk in reading order. Color numbers describe meaning,
    // so they can move to another position or recur in a split verb.
    private static let story: [String: [[Part]]] = [
        "en": [
            [("Did you ", 0), ("hear ", 1), ("that?", 2)],
            [("It ", 0), ("came ", 1), ("from under ", 2), ("the bridge.", 3)],
            [("Look! ", 0), ("A fox ", 1), ("with ", 2), ("a sandwich!", 3)],
            [("Hey, ", 0), ("that’s ", 1), ("my ", 2), ("lunch!", 3)],
            [("Should we ", 0), ("chase ", 1), ("it?", 2)],
            [("Too late. ", 0), ("There’s nothing left ", 1), ("but ", 2), ("crumbs.", 3)]
        ],
        "de": [
            [("Hast du ", 0), ("das ", 2), ("gehört?", 1)],
            [("Das ", 0), ("kam ", 1), ("von unter ", 2), ("der Brücke.", 3)],
            [("Guck mal! ", 0), ("Ein Fuchs ", 1), ("mit ", 2), ("einem Sandwich!", 3)],
            [("Hey, ", 0), ("das ist ", 1), ("mein ", 2), ("Mittagessen!", 3)],
            [("Sollen wir ", 0), ("ihm ", 2), ("hinterherlaufen?", 1)],
            [("Zu spät. ", 0), ("Nur noch ", 2), ("Krümel ", 3), ("übrig.", 1)]
        ],
        "gsw": [
            [("Häsch ", 0), ("das ", 2), ("ghört?", 1)],
            [("Das ", 0), ("isch ", 1), ("vo under ", 2), ("de Brugg ", 3), ("cho.", 1)],
            [("Lueg! ", 0), ("En Fuchs ", 1), ("mit ", 2), ("eme Sandwich!", 3)],
            [("He, ", 0), ("das isch ", 1), ("min ", 2), ("Zmittag!", 3)],
            [("Sölled mer ", 0), ("em ", 2), ("naaspringe?", 1)],
            [("Z spaat. ", 0), ("S hät ", 1), ("nume no ", 2), ("Brösmeli.", 3)]
        ],
        "sv": [
            [("Hörde ", 1), ("du ", 0), ("det där?", 2)],
            [("Det lät som om ", 4), ("det ", 0), ("kom ", 1), ("från under ", 2), ("bron.", 3)],
            [("Titta! ", 0), ("En räv ", 1), ("med ", 2), ("en macka!", 3)],
            [("Hallå, ", 0), ("det där är ju ", 1), ("min ", 2), ("lunch!", 3)],
            [("Ska vi ", 0), ("springa efter ", 1), ("den?", 2)],
            [("För sent. ", 0), ("Det är ", 1), ("bara ", 2), ("smulor ", 3), ("kvar.", 1)]
        ],
        "ja": [
            [("今の音、", 2), ("聞こえた？", 1)],
            [("橋", 3), ("の下から", 2), ("だよ。", 1)],
            [("見て！", 0), ("キツネが", 1), ("サンドイッチを", 3), ("くわえてる！", 2)],
            [("あっ、", 0), ("それ、", 1), ("私の", 2), ("お昼ごはん！", 3)],
            [("追いかける？", 1)],
            [("もう遅いよ。", 0), ("パンくず", 3), ("しか", 2), ("残ってない。", 1)]
        ],
        "ko": [
            [("방금 그 소리 ", 2), ("들었어?", 1)],
            [("다리 ", 3), ("밑에서 ", 2), ("났어.", 1)],
            [("저기 봐! ", 0), ("여우가 ", 1), ("샌드위치를 ", 3), ("물고 있어!", 2)],
            [("어, ", 0), ("저거 ", 1), ("내 ", 2), ("점심인데!", 3)],
            [("쫓아갈까?", 1)],
            [("이미 늦었어. ", 0), ("빵 부스러기", 3), ("만 ", 2), ("남았네.", 1)]
        ],
        "zh-Hans": [
            [("你", 0), ("听到", 1), ("刚才的声音", 2), ("了吗？", 0)],
            [("是", 0), ("从", 2), ("桥", 3), ("底下", 2), ("传来的。", 1)],
            [("快看！", 0), ("一只狐狸", 1), ("叼着", 2), ("三明治！", 3)],
            [("哎，", 0), ("那是", 1), ("我的", 2), ("午饭！", 3)],
            [("要不要", 0), ("追上去？", 1)],
            [("来不及了。", 0), ("只", 2), ("剩下", 1), ("面包屑", 3), ("了。", 1)]
        ],
        "zh-Hant": [
            [("你有", 0), ("聽到", 1), ("剛剛的聲音", 2), ("嗎？", 0)],
            [("是", 0), ("從", 2), ("橋", 3), ("下", 2), ("傳來的。", 1)],
            [("快看！", 0), ("有隻狐狸", 1), ("叼著", 2), ("三明治！", 3)],
            [("欸，", 0), ("那是", 1), ("我的", 2), ("午餐！", 3)],
            [("要不要", 0), ("追上去？", 1)],
            [("來不及了。", 0), ("只", 2), ("剩", 1), ("麵包屑", 3), ("了。", 1)]
        ],
        "fr": [
            [("T’as ", 0), ("entendu ", 1), ("ça ?", 2)],
            [("Ça ", 0), ("venait ", 1), ("de sous ", 2), ("le pont.", 3)],
            [("Regarde ! ", 0), ("Un renard ", 1), ("avec ", 2), ("un sandwich !", 3)],
            [("Hé, ", 0), ("c’est ", 1), ("mon ", 2), ("déjeuner !", 3)],
            [("On ", 0), ("lui ", 2), ("court après ?", 1)],
            [("Trop tard. ", 0), ("Il ne reste ", 1), ("que ", 2), ("des miettes.", 3)]
        ],
        "it": [
            [("Hai ", 0), ("sentito?", 1)],
            [("Veniva ", 1), ("da sotto ", 2), ("il ponte.", 3)],
            [("Guarda! ", 0), ("Una volpe ", 1), ("con ", 2), ("un panino!", 3)],
            [("Ehi, ", 0), ("quello è ", 1), ("il mio ", 2), ("pranzo!", 3)],
            [("La ", 2), ("inseguiamo?", 1)],
            [("Troppo tardi. ", 0), ("Sono rimaste ", 1), ("solo ", 2), ("le briciole.", 3)]
        ],
        "es": [
            [("¿Has ", 0), ("oído ", 1), ("eso?", 2)],
            [("Venía ", 1), ("de debajo ", 2), ("del puente.", 3)],
            [("¡Mira! ", 0), ("¡Un zorro ", 1), ("con ", 2), ("un bocadillo!", 3)],
            [("¡Eh, ", 0), ("esa es ", 1), ("mi ", 2), ("comida!", 3)],
            [("¿Corremos detrás de ", 1), ("él?", 2)],
            [("Demasiado tarde. ", 0), ("Solo ", 2), ("quedan ", 1), ("las migas.", 3)]
        ],
        "pt": [
            [("Você ", 0), ("ouviu ", 1), ("isso?", 2)],
            [("Veio ", 1), ("debaixo ", 2), ("da ponte.", 3)],
            [("Olha! ", 0), ("Uma raposa ", 1), ("com ", 2), ("um sanduíche!", 3)],
            [("Ei, ", 0), ("esse é ", 1), ("o meu ", 2), ("almoço!", 3)],
            [("Vamos ", 0), ("correr atrás ", 1), ("dela?", 2)],
            [("Tarde demais. ", 0), ("Só ", 2), ("sobraram ", 1), ("as migalhas.", 3)]
        ],
        "nl": [
            [("Hoorde ", 1), ("je ", 0), ("dat?", 2)],
            [("Het ", 0), ("kwam ", 1), ("onder ", 2), ("de brug ", 3), ("vandaan.", 2)],
            [("Kijk! ", 0), ("Een vos ", 1), ("met ", 2), ("een broodje!", 3)],
            [("Hé, ", 0), ("dat is ", 1), ("mijn ", 2), ("lunch!", 3)],
            [("Zullen we ", 0), ("erachteraan rennen?", 1)],
            [("Te laat. ", 0), ("Er zijn ", 1), ("alleen nog ", 2), ("kruimels ", 3), ("over.", 1)]
        ],
        "id": [
            [("Kamu ", 0), ("dengar ", 1), ("suara tadi?", 2)],
            [("Dari bawah ", 2), ("jembatan.", 3)],
            [("Lihat! ", 0), ("Ada rubah ", 1), ("bawa ", 2), ("roti lapis!", 3)],
            [("Hei, ", 0), ("itu ", 1), ("makan siangku!", 3)],
            [("Kita ", 0), ("kejar, ", 1), ("yuk?", 0)],
            [("Terlambat. ", 0), ("Tinggal ", 1), ("remah-remahnya.", 3)]
        ],
        "th": [
            [("ได้ยิน", 1), ("เสียงเมื่อกี้", 2), ("ไหม", 0)],
            [("เสียง", 0), ("มา", 1), ("จากใต้", 2), ("สะพาน", 3)],
            [("ดูสิ! ", 0), ("จิ้งจอก", 1), ("คาบ", 2), ("แซนด์วิช", 3), ("มา!", 2)],
            [("เฮ้ ", 0), ("นั่น", 1), ("มื้อเที่ยง", 3), ("ของฉันนะ!", 2)],
            [("วิ่งตามไป", 1), ("ดีไหม", 0)],
            [("ไม่ทันแล้ว ", 0), ("เหลือ", 1), ("แต่", 2), ("เศษขนมปัง", 3)]
        ],
        "vi": [
            [("Cậu có ", 0), ("nghe thấy ", 1), ("tiếng gì ", 2), ("không?", 0)],
            [("Tiếng đó ", 0), ("phát ra ", 1), ("từ dưới gầm ", 2), ("cầu.", 3)],
            [("Nhìn kìa! ", 0), ("Một con cáo ", 1), ("đang ngậm ", 2), ("bánh mì kẹp!", 3)],
            [("Ơ, ", 0), ("đấy là ", 1), ("bữa trưa ", 3), ("của tớ mà!", 2)],
            [("Mình ", 0), ("đuổi theo ", 1), ("nó ", 2), ("nhé?", 0)],
            [("Muộn rồi. ", 0), ("Chỉ ", 2), ("còn ", 1), ("vụn bánh mì ", 3), ("thôi.", 2)]
        ],
        "ar": [
            [("هل ", 0), ("سمعت ", 1), ("ذلك الصوت؟", 2)],
            [("جاء ", 1), ("من تحت ", 2), ("الجسر.", 3)],
            [("انظر! ", 0), ("ثعلب ", 1), ("يحمل ", 2), ("شطيرة!", 3)],
            [("مهلًا، ", 0), ("هذا ", 1), ("غدائي!", 3)],
            [("هل ", 0), ("نركض ", 1), ("خلفه؟", 2)],
            [("فات الأوان. ", 0), ("لم يبقَ ", 1), ("إلا ", 2), ("الفتات.", 3)]
        ],
        "tr": [
            [("O sesi ", 2), ("duydun ", 1), ("mu?", 0)],
            [("Köprünün ", 3), ("altından ", 2), ("geldi.", 1)],
            [("Bak! ", 0), ("Ağzında ", 2), ("sandviç ", 3), ("olan ", 2), ("bir tilki!", 1)],
            [("Hey, ", 0), ("o ", 1), ("benim ", 2), ("öğle yemeğim!", 3)],
            [("Peşinden ", 2), ("koşalım ", 1), ("mı?", 0)],
            [("Çok geç. ", 0), ("Geriye ", 1), ("sadece ", 2), ("kırıntılar ", 3), ("kaldı.", 1)]
        ],
        "hi": [
            [("तुमने ", 0), ("वो आवाज़ ", 2), ("सुनी?", 1)],
            [("पुल ", 3), ("के नीचे से ", 2), ("आई थी।", 1)],
            [("देखो! ", 0), ("लोमड़ी ", 1), ("के मुँह में ", 2), ("सैंडविच ", 3), ("है!", 2)],
            [("अरे, ", 0), ("वो तो ", 1), ("मेरा ", 2), ("दोपहर का खाना ", 3), ("है!", 1)],
            [("उसके ", 2), ("पीछे भागें?", 1)],
            [("अब देर हो गई। ", 0), ("बस ", 2), ("चूरा ", 3), ("बचा है।", 1)]
        ],
        "pl": [
            [("Słyszysz ", 1), ("to?", 2)],
            [("Ten dźwięk ", 0), ("dochodził ", 1), ("spod ", 2), ("mostu.", 3)],
            [("Patrz! ", 0), ("Lis ", 1), ("z ", 2), ("kanapką!", 3)],
            [("Hej, ", 0), ("to ", 1), ("mój ", 2), ("obiad!", 3)],
            [("Gonimy ", 1), ("go?", 2)],
            [("Za późno. ", 0), ("Zostały ", 1), ("tylko ", 2), ("okruszki.", 3)]
        ],
        "da": [
            [("Hørte ", 1), ("du ", 0), ("det?", 2)],
            [("Lyden ", 0), ("kom ", 1), ("fra under ", 2), ("broen.", 3)],
            [("Se! ", 0), ("En ræv ", 1), ("med ", 2), ("en sandwich!", 3)],
            [("Hov, ", 0), ("det er ", 1), ("min ", 2), ("frokost!", 3)],
            [("Skal vi ", 0), ("løbe efter ", 1), ("den?", 2)],
            [("For sent. ", 0), ("Der er ", 1), ("kun ", 2), ("krummer ", 3), ("tilbage.", 1)]
        ],
        "no": [
            [("Hørte ", 1), ("du ", 0), ("det?", 2)],
            [("Det ", 0), ("kom ", 1), ("fra under ", 2), ("brua.", 3)],
            [("Se! ", 0), ("En rev ", 1), ("med ", 2), ("ei brødskive!", 3)],
            [("Hei, ", 0), ("det er ", 1), ("lunsjen ", 3), ("min!", 2)],
            [("Skal vi ", 0), ("løpe etter ", 1), ("den?", 2)],
            [("For sent. ", 0), ("Det er ", 1), ("bare ", 2), ("smuler ", 3), ("igjen.", 1)]
        ],
        "fi": [
            [("Kuulitko ", 1), ("tuon?", 2)],
            [("Se ", 0), ("kuului ", 1), ("sillan ", 3), ("alta.", 2)],
            [("Katso! ", 0), ("Ketulla ", 1), ("on ", 2), ("voileipä ", 3), ("suussa!", 2)],
            [("Hei, ", 0), ("se on ", 1), ("minun ", 2), ("lounaani!", 3)],
            [("Juostaanko ", 1), ("sen ", 2), ("perään?", 1)],
            [("Liian myöhäistä. ", 0), ("Vain ", 2), ("murut ", 3), ("ovat jäljellä.", 1)]
        ],
        "uk": [
            [("Чуєш ", 1), ("цей звук?", 2)],
            [("Він ", 0), ("долинав ", 1), ("з-під ", 2), ("мосту.", 3)],
            [("Дивись! ", 0), ("Лисиця ", 1), ("з ", 2), ("бутербродом!", 3)],
            [("Гей, ", 0), ("це ж ", 1), ("мій ", 2), ("обід!", 3)],
            [("Побіжимо ", 1), ("за нею?", 2)],
            [("Запізно. ", 0), ("Лишилися ", 1), ("тільки ", 2), ("крихти.", 3)]
        ],
        "el": [
            [("Το ", 2), ("άκουσες ", 1), ("αυτό;", 2)],
            [("Ακούστηκε ", 1), ("κάτω από ", 2), ("τη γέφυρα.", 3)],
            [("Κοίτα! ", 0), ("Μια αλεπού ", 1), ("με ", 2), ("ένα σάντουιτς!", 3)],
            [("Έι, ", 0), ("αυτό είναι ", 1), ("το μεσημεριανό ", 3), ("μου!", 2)],
            [("Να ", 0), ("την ", 2), ("κυνηγήσουμε;", 1)],
            [("Πολύ αργά. ", 0), ("Μόνο ", 2), ("ψίχουλα ", 3), ("έμειναν.", 1)]
        ],
        "ru": [
            [("Слышишь ", 1), ("этот звук?", 2)],
            [("Он ", 0), ("доносился ", 1), ("из-под ", 2), ("моста.", 3)],
            [("Смотри! ", 0), ("Лиса ", 1), ("с ", 2), ("бутербродом!", 3)],
            [("Эй, ", 0), ("это же ", 1), ("мой ", 2), ("обед!", 3)],
            [("Побежим ", 1), ("за ней?", 2)],
            [("Поздно. ", 0), ("Одни ", 2), ("крошки ", 3), ("остались.", 1)]
        ]
    ]

    static func parts(turn: Int, language: String) -> [Part] {
        guard let lines = story[language], lines.indices.contains(turn),
              StudioSample.all.indices.contains(turn) else { return [] }
        let parts = lines[turn]
        guard parts.map(\.text).joined() == StudioSample.all[turn].line(language) else { return [] }
        return parts
    }

    /// A feed supplies up to six phrases in meaning order. Empty slots preserve
    /// color numbering when a translation omits a subject or object.
    static func parts(text: String, groups: [String]) -> [Part] {
        guard !text.isEmpty, (1...6).contains(groups.count) else { return [] }
        let slots = groups.indices.filter { !groups[$0].allSatisfy(\.isWhitespace) }
        guard !slots.isEmpty else { return [] }
        let full = slots.reduce(0) { $0 | (1 << $1) }
        typealias Placement = (range: Range<String.Index>, group: Int)
        // For each subset, only the earliest ending placement can leave the
        // most room for other phrases. This handles repeated or nested literals
        // without choosing a short match inside a longer one too early.
        var best: [Int: [Placement]] = [0: []]
        for mask in 0..<full {
            guard let previous = best[mask] else { continue }
            let start = previous.last?.range.upperBound ?? text.startIndex
            for slot in slots where mask & (1 << slot) == 0 {
                guard let range = text[start...].firstRange(of: groups[slot]) else { continue }
                let next = mask | (1 << slot)
                if let last = best[next]?.last, last.range.upperBound <= range.upperBound { continue }
                best[next] = previous + [(range, slot)]
            }
        }
        guard let placements = best[full] else { return [] }
        var result: [Part] = []
        var cursor = text.startIndex
        for (range, group) in placements {
            if cursor < range.lowerBound { result.append((String(text[cursor..<range.lowerBound]), -1)) }
            result.append((String(text[range]), group))
            cursor = range.upperBound
        }
        if cursor < text.endIndex { result.append((String(text[cursor...]), -1)) }
        return result
    }
}
