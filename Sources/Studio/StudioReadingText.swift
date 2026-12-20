import SwiftUI

extension StudioMatch {
    fileprivate static func correctColor(dark: Bool) -> Color {
        dark ? Color(red: 0.24, green: 0.92, blue: 0.51) : Color(red: 0, green: 0.46, blue: 0.21)
    }

    func colored(_ base: AttributedString, live: Bool, dark: Bool) -> AttributedString {
        guard pieces.map(\.text).joined() == String(base.characters) else { return base }
        var result = base
        var index = result.startIndex
        for piece in pieces {
            let next = result.characters.index(index, offsetBy: piece.text.count)
            if piece.matched == true {
                result[index..<next].foregroundColor = Self.correctColor(dark: dark)
            } else if piece.matched == false && !live {
                result[index..<next].foregroundColor = dark ? Color(red: 1, green: 0.5, blue: 0.5) : Color(red: 0.74, green: 0.16, blue: 0.13)
                result[index..<next].underlineStyle = .single
            }
            index = next
        }
        return result
    }
}

// Ranges index the spoken text only. A phrase replay adds its offset in the
// displayed line after resolving the current word.
enum StudioSpokenRange {
    static func resolve(_ text: String, language: String, system: Range<Int>?,
                        starts: [Double]?, seconds: Double?, fraction: Double?) -> Range<Int>? {
        let chars = Array(text)
        guard !chars.isEmpty else { return nil }
        if let system, !system.isEmpty, system.lowerBound >= 0, system.upperBound <= chars.count {
            return system
        }
        let position: Int
        if let starts, starts.count == chars.count, let seconds, seconds.isFinite,
           starts.allSatisfy({ $0.isFinite && $0 >= 0 }), zip(starts, starts.dropFirst()).allSatisfy({ $0 <= $1 }) {
            guard let i = starts.lastIndex(where: { $0 <= seconds }) else { return nil }
            position = i
        } else {
            guard let fraction, fraction.isFinite else { return nil }
            position = min(Int(min(1, max(0, fraction)) * Double(chars.count)), chars.count - 1)
        }
        // On a space hold the preceding word. Expanding from the space
        // itself would join both neighboring words into one highlight.
        var start = position
        while start > 0 && chars[start].isWhitespace { start -= 1 }
        guard !chars[start].isWhitespace else { return nil }
        var end = start + 1
        if !["ja", "zh-Hans", "zh-Hant", "th"].contains(language) {
            while start > 0 && !chars[start - 1].isWhitespace { start -= 1 }
            while end < chars.count && !chars[end].isWhitespace { end += 1 }
        }
        return start..<end
    }
}

@MainActor extension StudioSession {
    func reading(_ base: AttributedString, language: String, dark: Bool) -> AttributedString {
        var result = base
        let complete = String(base.characters)
        guard let line = current, line.text(for: language) == complete else { return result }
        if let match {
            if language == practiceLanguage {
                result = match.colored(base, live: listening || transcribing, dark: dark)
            }
            for name in match.nameRanges(in: complete) {
                let a = result.characters.index(result.startIndex, offsetBy: name.lowerBound)
                let b = result.characters.index(a, offsetBy: name.count)
                result[a..<b].foregroundColor = StudioMatch.correctColor(dark: dark)
            }
        }
        guard language == speakingLanguage, let text = spokenText,
              let span = complete.range(of: text) else { return result }
        let starts = speakingStarts ?? (text == complete ? scene?.current?.starts?[language] : nil)
        guard let word = StudioSpokenRange.resolve(text, language: language, system: systemWordRange,
                                                  starts: starts, seconds: playbackSeconds, fraction: voiceProgress)
              else { return result }
        let prefix = complete.distance(from: complete.startIndex, to: span.lowerBound)
        let a = result.characters.index(result.startIndex, offsetBy: prefix + word.lowerBound)
        let b = result.characters.index(a, offsetBy: word.count)
        result[a..<b].backgroundColor = Color(red: 1, green: 0.84, blue: 0.41)
        result[a..<b].foregroundColor = .black
        return result
    }
}
