import CoreGraphics
import Darwin
import Foundation

/// Starting choices for the game window. Players can change the languages
/// and draw a different rectangle before sharing dialogue.
enum StudioGameProfile: String, CaseIterable, Identifiable {
    case black, silver, white, platinum, fire, emerald, sky

    var id: String { rawValue }

    var name: String {
        switch self {
        case .black: "Black"
        case .silver: "SoulSilver"
        case .white: "White"
        case .platinum: "Platinum"
        case .fire: "FireRed"
        case .emerald: "Emerald"
        case .sky: "Explorers of Sky"
        }
    }

    var source: String {
        switch self {
        case .black, .white, .platinum: "ja"
        case .silver, .fire, .emerald, .sky: "en"
        }
    }

    var target: String {
        switch self {
        case .black, .white, .platinum: "en"
        case .silver: "ko"
        case .fire: "it"
        case .emerald, .sky: "es"
        }
    }

    var practiceOriginal: Bool { source == "ja" }
    var dualScreen: Bool { self != .fire && self != .emerald }
    var prefersBottomScreen: Bool { self == .sky }

    // Fractions of ONE game screen, measured from its upper-left corner.
    var region: CGRect {
        switch self {
        case .black, .white:
            CGRect(x: 0.02, y: 0.76, width: 0.96, height: 0.23)
        case .silver, .platinum:
            CGRect(x: 0.035, y: 0.76, width: 0.89, height: 0.23)
        case .fire, .emerald:
            CGRect(x: 0.03, y: 0.695, width: 0.94, height: 0.29)
        case .sky:
            CGRect(x: 0.04, y: 0.675, width: 0.92, height: 0.27)
        }
    }

    // Other common positions on the same screen. Only use these when selected.
    var alternateRegion: CGRect? {
        switch self {
        case .black, .white: CGRect(x: 0.02, y: 0.01, width: 0.96, height: 0.23)
        case .sky: CGRect(x: 0.22, y: 0.34, width: 0.75, height: 0.32)
        default: nil
        }
    }

    /// Read only the selected cartridge's four-byte game code. A region or
    /// fan translation can change the language, so this identifies the game only.
    static func identify(_ url: URL) throws -> Self? {
        guard url.isFileURL else { return nil }
        let suffix = url.pathExtension.lowercased()
        guard suffix == "nds" || suffix == "gba" else { return nil }
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        var bytes = [UInt8](repeating: 0, count: 4)
        let count = pread(fd, &bytes, 4, suffix == "nds" ? 0x0c : 0xac)
        guard count >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard count == 4, bytes.allSatisfy({ (65...90).contains($0) || (48...57).contains($0) }) else {
            return nil
        }
        switch (suffix, String(decoding: bytes.prefix(3), as: UTF8.self)) {
        case ("nds", "IRB"): return .black
        case ("nds", "IPG"): return .silver
        case ("nds", "IRA"): return .white
        case ("nds", "CPU"): return .platinum
        case ("nds", "C2S"): return .sky
        case ("gba", "BPR"): return .fire
        case ("gba", "BPE"): return .emerald
        default: return nil
        }
    }
}
