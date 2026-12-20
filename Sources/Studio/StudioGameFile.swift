import Foundation

enum StudioGameFile {
    // Only trust a local selection made by FullDex. Never open paths supplied
    // by an event, and never search the user's other folders.
    static func fullDexGame() -> URL? {
        let fm = FileManager.default
        let folder = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Pokemon DS Widescreen")
        let selection = folder.appendingPathComponent("last-game.txt")
        guard let info = try? fm.attributesOfItem(atPath: selection.path), info[.type] as? FileAttributeType == .typeRegular,
              let length = info[.size] as? NSNumber, length.intValue < 4096,
              let path = try? String(contentsOf: selection, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              path.hasPrefix("/") else { return nil }
        let file = URL(fileURLWithPath: path).standardizedFileURL
        let roms = folder.appendingPathComponent("roms", isDirectory: true)
        guard file.deletingLastPathComponent().path == roms.path, file.resolvingSymlinksInPath().path == file.path,
              ["nds", "gba", "gb", "gbc"].contains(file.pathExtension.lowercased()),
              fm.fileExists(atPath: file.path) else { return nil }
        return file
    }

    struct Stamp: Equatable {
        let path: String
        let file: UInt64
        let size: UInt64
        let modified: Date
    }

    static func stamps(_ file: URL) -> [Stamp] {
        var inputs = [file]
        if file.pathExtension.lowercased() != "json" {
            inputs += ["scenes.json", "dialogue.txt", "dialogue.tsv"].map { file.deletingPathExtension().appendingPathExtension($0) }
            if file.pathExtension.lowercased() == "nds" {
                inputs.append(StudioFeed.defaultURL.deletingLastPathComponent().appendingPathComponent("GameScriptIndex.json"))
            }
        }
        return inputs.compactMap { url in
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let id = attrs[.systemFileNumber] as? NSNumber,
                  let size = attrs[.size] as? NSNumber,
                  let modified = attrs[.modificationDate] as? Date else { return nil }
            return Stamp(path: url.path, file: id.uint64Value, size: size.uint64Value, modified: modified)
        }
    }

    // Only the signed app's bundled helper runs, never a file in the game folder.
    static func build(_ game: URL, helper: URL? = Bundle.main.url(forResource: "index_game", withExtension: "py")) async throws -> URL {
        guard game.isFileURL, let helper else {
            throw StudioIssue("Build the app with build.command to read game files, or choose a scene list.")
        }
        let task = Task.detached(priority: .utility) {
            let files = FileManager.default
            let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let output = directory.appendingPathComponent("scenes.json")
            try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            do {
                try Task.checkCancellation()
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                process.arguments = ["-I", "-B", helper.path, "--output", output.path, "--", game.path]
                process.environment = ["PATH": "/usr/bin:/bin", "HOME": files.homeDirectoryForCurrentUser.path,
                                       "LC_ALL": "en_US.UTF-8"]
                process.currentDirectoryURL = directory
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                try process.run()
                defer {
                    if process.isRunning { process.terminate() }
                    process.waitUntilExit()
                }
                let deadline = ContinuousClock.now + .seconds(25)
                while process.isRunning {
                    try Task.checkCancellation()
                    guard ContinuousClock.now < deadline else { throw StudioIssue("Reading this game took too long. Try a scene list.") }
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard process.terminationStatus == 0 else {
                    throw StudioIssue("No readable scenes found. Choose a matching scene list or follow live dialogue to learn from replays.")
                }
                return output
            } catch {
                try? files.removeItem(at: directory)
                throw error
            }
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: { task.cancel() }
    }
}
