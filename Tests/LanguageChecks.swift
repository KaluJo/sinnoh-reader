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
        print("Checked \(languages.count) language tracks, \(languages.count * StudioSample.all.count) original lines, Unicode, names and scoring.")
    }
}
