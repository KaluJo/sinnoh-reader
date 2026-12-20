import Foundation

@main
struct PhraseChecks {
    static func main() {
        let languages = StudioLanguage.all.map(\.id)
        for language in languages {
            for (turn, sample) in StudioSample.all.enumerated() {
                let parts = StudioPhrases.parts(turn: turn, language: language)
                precondition(!parts.isEmpty && parts.map(\.text).joined() == sample.line(language), "\(language) turn \(turn)")
                precondition(parts.allSatisfy { (0...5).contains($0.group) && !$0.text.isEmpty })
            }
        }
        precondition(StudioPhrases.parts(turn: -1, language: "en").isEmpty)
        precondition(StudioPhrases.parts(turn: StudioSample.all.count, language: "en").isEmpty)
        precondition(StudioPhrases.parts(turn: 0, language: "unknown").isEmpty)

        func group(_ turn: Int, _ language: String, _ word: String) -> Int {
            StudioPhrases.parts(turn: turn, language: language).first { $0.text.contains(word) }!.group
        }
        let hearing = group(0, "en", "hear")
        precondition(hearing == group(0, "de", "gehört") && hearing == group(0, "sv", "Hörde"))
        precondition(group(1, "gsw", "isch") == group(1, "gsw", "cho"))
        let sandwich = group(2, "en", "sandwich")
        precondition(sandwich == group(2, "ja", "サンドイッチ") && sandwich == group(2, "ko", "샌드위치"))
        precondition(sandwich != group(2, "ja", "キツネ"))
        precondition(group(4, "en", "chase") == group(4, "ko", "쫓아갈까"))
        precondition(group(5, "en", "crumbs") == group(5, "gsw", "Brösmeli"))

        func check(_ text: String, _ groups: [String], _ expected: [Int], line: UInt = #line) {
            let parts = StudioPhrases.parts(text: text, groups: groups)
            precondition(parts.map(\.text).joined().utf8.elementsEqual(text.utf8), line: line)
            precondition(parts.map(\.group) == expected, line: line)
            for part in parts where part.group >= 0 {
                precondition(part.text == groups[part.group], line: line)
            }
        }
        check("Hast du das gehört?", ["Hast du", "gehört", "das"], [0, -1, 2, -1, 1, -1])
        check("🍙 橋の下から。", ["", "", "の下から", "橋"], [-1, 3, 2, -1])
        check("집에서 만나요!", ["만나요", "집에서"], [1, -1, 0, -1])
        check("go, go!", ["go", "", "go"], [0, -1, 2, -1])
        check("a fox, a", ["a", "a fox"], [1, -1, 0])
        check("go home, go!", ["go", "go home"], [1, -1, 0, -1])
        check("Café + re\u{301}sume\u{301}", ["résumé", "Café"], [1, -1, 0])
        check("six five four three two one", ["one", "two", "three", "four", "five", "six"],
              [5, -1, 4, -1, 3, -1, 2, -1, 1, -1, 0])
        for invalid in [[], [""], ["", "   "], ["fox", "fox"], ["fox", "absent"],
                        ["a fox", "fox"], ["a", "", "", "", "", "", "fox"]] {
            precondition(StudioPhrases.parts(text: "a fox", groups: invalid).isEmpty, "\(invalid)")
        }
        precondition(StudioPhrases.parts(text: "", groups: ["x"]).isEmpty)
        precondition(StudioPhrases.parts(text: "e\u{301}", groups: ["e"]).isEmpty)
        print("Passed \(languages.count * StudioSample.all.count) story lines and live phrase order, gaps, repeats and overlaps.")
    }
}
