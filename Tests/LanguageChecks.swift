import Foundation

@main
struct LanguageChecks {
    static func main() {
        let languages = StudioLanguage.all
        precondition(Set(languages.map(\.id)).count == languages.count)
        precondition(["ja", "ko", "gsw", "sv", "en", "de"].allSatisfy { StudioLanguage.named($0).id == $0 })
        precondition(StudioLanguage.named("missing").id == "en")
        precondition(StudioLanguage.named("gsw").locale == "de-CH")
        precondition(StudioLanguage.named("de").translationName != StudioLanguage.named("gsw").translationName)
        precondition(StudioSample.all.count >= 4)

        for language in languages {
            precondition(language.azureVoice.hasPrefix(language.locale + "-"))
            precondition(!language.translationName.isEmpty)
            let lines = StudioSample.all.map { $0.line(language.id) }
            precondition(lines.count == Set(lines).count, language.name)
            for line in lines {
                let match = StudioMatch(target: line, heard: line)
                precondition(match.pieces.map(\.text).joined() == line)
                precondition(match.canScore && match.percent == 100, line)
                precondition(!match.pieces.contains { $0.matched == false })
                precondition(StudioMatch(target: line, heard: "").percent == 0)
            }
        }

        let sentence = "Mira förvarar smörgåsarna i RYGG-säcken."
        let skipped = StudioMatch(target: sentence, heard: "förvarar smörgåsarna i ryggsäcken", ignoring: ["Mira"])
        precondition(skipped.percent == 100 && skipped.pieces.first?.matched == nil)
        let misheard = StudioMatch(target: sentence, heard: "Miriam förvarar smörgåsarna i ryggsäken.", ignoring: ["Mira"])
        precondition(misheard.percent >= 90)
        precondition(StudioMatch(target: sentence, heard: "Mira", ignoring: ["Mira"]).percent == 0)
        precondition(StudioMatch(target: "Ann går hem.", heard: "går hem", ignoring: ["Anna"]).percent < 90)
        precondition(StudioMatch(target: "Hej, Blå Måne!", heard: "HEJ", ignoring: ["Blå Måne"]).percent == 100)
        precondition(!StudioMatch(target: "Mira!", heard: "Mira", ignoring: ["Mira"]).canScore)
        precondition(!StudioMatch(target: "…", heard: "…").canScore)
        precondition(!StudioMatch(target: "", heard: "").canScore)
        precondition(StudioMatch(target: "橋の下だよ。", heard: "橋 の 下 だ よ").percent == 100)
        precondition(StudioMatch(target: "ねえ、カル！橋の下だよ。", heard: "ねえ橋の下だよ", ignoring: ["カル"]).percent == 100)
        precondition(StudioMatch(target: "네 점심이야?", heard: "네점심이야").percent == 100)
        precondition(StudioMatch(target: "麵包屑", heard: "麵包").percent == 66)
        precondition(StudioMatch(target: "লাল", heard: "লাল").percent == 100)
        precondition(StudioMatch(target: "هل سمعتَ ذلك؟", heard: "هل سمعت ذلك").percent == 100)
        precondition(StudioMatch(target: "VÄN", heard: "va\u{0308}n").percent == 100)
        precondition(StudioMatch(target: "ＡＢＣ", heard: "abc").percent == 100)
        precondition(StudioMatch(target: "I’m here.", heard: "I'm here!").percent == 100)
        precondition(StudioMatch(target: "en två tre fyra fem sex sju åtta nio tio",
                                 heard: "en två tre fyra fem sex sju åtta nio").percent == 90)
        precondition(StudioMatch(target: "se se se", heard: "se").percent == 33)
        precondition(StudioMatch(target: "one two", heard: "two one").percent == 50)
        precondition(StudioMatch(target: "house", heard: "horse").percent == 80)
        precondition(StudioMatch(target: "rain", heard: "train").percent == 0)
        let long = StudioMatch(target: String(repeating: "猫", count: 4000),
                               heard: "猫" + String(repeating: "鯉", count: 3999))
        precondition(long.percent == 0 && long.pieces.first?.matched == true)
        checkRetries()
        checkPracticeLanguages()
        print("Checked \(languages.count) language tracks, \(languages.count * StudioSample.all.count) original lines, Unicode, names and scoring.")
    }

    private static func checkPracticeLanguages() {
        let cases = [
            ("ミナ、もう帰ろう。", "ミナ", "もう", "帰ろう"),
            ("민수야, 우산을 가지고 가.", "민수", "야 우산을", "가지고가"),
            ("Lia, dove hai lasciato l’ombrello?", "Lia", "Dove hai", "lasciato l'ombrello"),
            ("Nico, ¿dónde dejaste las llaves?", "Nico", "Dónde dejaste", "las llaves")
        ]
        for (target, name, start, end) in cases {
            let partial = StudioMatch(target: target, heard: start, ignoring: [name])
            precondition((1...99).contains(partial.percent))
            let rest = StudioMatch(target: target, heard: end, ignoring: [name])
            let combined = rest.accumulating(partial)
            precondition(combined.percent == 100 && combined.pieces.allSatisfy { $0.matched != false })
            let onlyName = StudioMatch(target: target, heard: name, ignoring: [name])
            precondition(onlyName.percent == 0 && !onlyName.nameRanges(in: target).isEmpty)
            precondition(!combined.accumulating(onlyName).nameRanges(in: target).isEmpty)
        }
        let names = StudioMatch(target: "Ann, vamos.", heard: "Ann", ignoring: ["Ann"])
        precondition(names.nameRanges(in: "Anna, then Ann and ANN.") == [11..<14, 19..<22])
        precondition(StudioMatch(target: "Ann, vamos.", heard: "Anna", ignoring: ["Ann"])
            .nameRanges(in: "Ann, vamos.").isEmpty)
    }

    private static func checkRetries() {
        let sentence = "Vi hittade en jordgubbstårta på verandan."
        let start = StudioMatch(target: sentence, heard: "Vi hittade en").accumulating(nil)
        let end = StudioMatch(target: sentence, heard: "Jord gubbs tårta på verandan.")
        let all = end.accumulating(start)
        precondition(start.percent == 50 && end.percent == 50 && all.percent == 100)
        precondition(all.pieces.map(\.text).joined() == sentence)
        precondition(all.pieces.allSatisfy { $0.matched != false })
        precondition(StudioMatch(target: sentence, heard: "").accumulating(all).percent == 100)

        let phrase = "Go, go home!"
        let once = StudioMatch(target: phrase, heard: "go")
        let replay = once.accumulating(once).accumulating(once)
        precondition(replay.percent == 33)
        precondition(replay.pieces.filter { $0.matched == true }.count == 1)
        let home = StudioMatch(target: phrase, heard: "home").accumulating(replay)
        precondition(home.percent == 66)
        precondition(StudioMatch(target: phrase, heard: "go go").accumulating(home).percent == 100)
        precondition(StudioMatch(target: "Go, go now!", heard: "now").accumulating(home).percent == 33)
        let name = StudioMatch(target: "Mira, stop!", heard: "Mira")
        let skip = StudioMatch(target: "Mira, stop!", heard: "Mira", ignoring: ["Mira"])
        precondition(skip.accumulating(name).percent == 0 && skip.pieces.first?.matched == nil)
        let typo = StudioMatch(target: "My house.", heard: "My horse.")
        precondition(typo.accumulating(typo).percent == 90)
        precondition(StudioMatch(target: "My house.", heard: "house").accumulating(typo).percent == 100)

        #if os(macOS)
        let question = "やまのうえだよ"
        for heard in ["山の上だよ", "ヤマノウエダヨ", "やまのうえだよ"] {
            precondition(StudioMatch(target: question, heard: heard).percent == 100)
        }
        let target = "ねえ！ ミナはかせに はなを おくろう！ あすのあさね！"
        func match(_ text: String) -> StudioMatch {
            StudioMatch(target: target, heard: text, ignoring: ["ミナ"])
        }
        let first = match("ねえ、ミナ博士に花をおくろう。")
        let full = match("あすの朝ね。").accumulating(first)
        precondition(full.percent == 100 && full.pieces.map(\.text).joined() == target)
        precondition(full.pieces.filter { $0.matched == nil }.map(\.text).joined().contains("ミナ"))
        let partial = match("ねえ、ミナハセに花をおくろう。あすの朝ね。")
        precondition(partial.percent == 94)
        precondition(partial.pieces.filter { $0.matched == false }.map(\.text) == ["か"])
        precondition(match("はかせ").accumulating(partial).percent == 100)
        precondition(StudioMatch(target: "忘れ物！", heard: "わすれもの").percent == 100)
        #endif
    }
}
