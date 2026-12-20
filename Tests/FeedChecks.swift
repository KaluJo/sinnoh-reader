import Foundation

@main
struct FeedChecks {
    static func main() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Dialogue.json")

        func read(_ json: String) throws -> StudioEvent? {
            try Data(json.utf8).write(to: file, options: .atomic)
            return try StudioFeed.read(file)
        }

        func reject(_ json: String) {
            do {
                _ = try read(json)
                preconditionFailure("An invalid dialogue file was accepted.")
            } catch {
                precondition(!error.localizedDescription.isEmpty)
            }
        }

        let missing = try StudioFeed.read(file)
        let empty = try read("")
        let inactive = try read(#"{"version":1,"active":false}"#)
        let blank = try read(#"{"version":1,"text":" \t \n "}"#)
        precondition([missing, empty, inactive, blank].allSatisfy { $0 == nil })

        let line = try read(#"{"version":1,"id":"a","text":"  海へ\n行こう！","speaker":"Pia","names":["Pia"," "],"battle":true}"#)
        precondition(line?.text == "海へ 行こう！" && line?.speaker == "Pia")
        precondition(line?.battle == true && line?.names == ["Pia"])
        let repeatRead = try StudioFeed.read(file)
        let sameWords = try read(#"{"version":1,"id":"b","text":"海へ 行こう！"}"#)
        precondition(line == repeatRead && sameWords?.id != line?.id && sameWords?.battle == false)
        precondition(sameWords?.phrases.isEmpty == true)

        let colored = try read(#"{"version":1,"id":"c","text":"Du liest die Karte.","translations":{"en":"You read the map.","ja":"地図を読む。"},"phrases":{"de":["Du","die Karte","liest"],"en":["You","the map","read"],"ja":["","地図を","読む"]}}"#)
        precondition(colored?.phrases["ja"] == ["", "地図を", "読む"])
        precondition(colored?.phrases["en"]?[1] == "the map")
        reject(#"{"version":1,"id":"c","text":"Hi","phrases":{"en":["Hi","Hi","","","","",""]}}"#)
        reject(#"{"version":1,"id":"c","text":"Hi","phrases":{"en":["Bye"]}}"#)
        reject(#"{"version":1,"id":"c","text":"Hi","phrases":{"en":["Hi"],"de":["Hi",""]}}"#)

        let fullDex = #"{"version":1,"pid":512,"session":"one","game":"de","sequence":8,"active":true,"text":"Guten Morgen!","inBattle":true,"bank":1,"message":42,"page":0}"#
        let first = try read(fullDex)
        let second = try read(fullDex.replacingOccurrences(of: "one", with: "two"))
        precondition(first?.id != second?.id && first?.battle == true && first?.text == "Guten Morgen!")
        let closed = try read(fullDex.replacingOccurrences(of: #""active":true"#, with: #""active":false"#))
        precondition(closed == nil)

        reject(#"{"version":1,"text":"No ID"}"#)
        reject(#"{"version":1,"id":" ","text":"Blank ID"}"#)
        reject(#"{"version":1,"id":"c","text":"Half a line"#)
        reject(#"{"version":2,"id":"c","text":"Hi!"}"#)
        reject(#"{"version":1,"id":"c","text":"\#(String(repeating: "x", count: 2001))"}"#)
        reject(String(repeating: " ", count: 65_537))

        let link = folder.appendingPathComponent("Link.json")
        _ = try read(fullDex)
        try manager.createSymbolicLink(at: link, withDestinationURL: file)
        do {
            _ = try StudioFeed.read(link)
            preconditionFailure("The reader followed a symbolic link.")
        } catch {}
        let restored = try StudioFeed.read(file)
        precondition(restored == first)

        // The writer takes an explicit temporary output path. No live file is touched.
        let example = folder.appendingPathComponent("Example.json")
        func publish(_ arguments: [String]) throws -> StudioEvent? {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", "examples/feed.py", "--output", example.path] + arguments
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            precondition(process.terminationStatus == 0)
            return try StudioFeed.read(example)
        }
        let custom = try publish(["--text", "Pia, 같이 가자!", "--speaker", "Scout", "--name", "Pia", "--battle",
                                  "--translation", "de=Pia, lass uns gehen!", "--translation", "ja=ピア、一緒に行こう！"])
        precondition(custom?.text == "Pia, 같이 가자!" && custom?.battle == true)
        precondition(custom?.speaker == "Scout" && custom?.names == ["Pia"])
        precondition(custom?.translations["ja"] == "ピア、一緒に行こう！" && custom?.translations.count == 2)
        let cleared = try publish(["--clear"])
        precondition(cleared == nil)
        let demo = try publish(["--demo", "--interval", "0.1"])
        precondition(demo?.text == "We can take the shortcut through the orchard.")
        precondition(demo?.translations.count == 7 && demo?.translations["en"] == nil)
        precondition(demo?.translations["ja"] == "果樹園を抜ければ近道だよ。")
        precondition(demo?.translations["zh-Hans"] == "我们可以穿过果园抄近路。")
        precondition(demo?.phrases.count == 8 && demo?.phrases["ja"]?.first == "")
        let german = try publish(["--demo", "--demo-source", "de", "--interval", "0.1"])
        precondition(german?.text == "Wir können durch den Obstgarten abkürzen.")
        precondition(german?.translations["en"] == demo?.text)
        print("Passed live dialogue, multilingual phrase matching, and FullDex checks.")
    }
}
