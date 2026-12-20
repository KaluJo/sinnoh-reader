import AppKit
import ScreenCaptureKit
import SwiftUI

/// Listing windows is the only operation that can request screen recording access.
/// Only a user-selected window is ever captured. No display capture fallback.
@MainActor final class StudioGameWindow: ObservableObject {
    struct Choice: Identifiable {
        let id: CGWindowID
        let name: String
        fileprivate let owner: NSRunningApplication
    }

    private enum Failure: String, LocalizedError {
        case access = "Allow screen recording for Sinnoh Studio in System Settings → Privacy & Security. Reopen Studio if macOS asks."
        case missing = "Open the game window and select it again."
        case resized = "The game window changed size. Select the window and mark the dialogue again."
        case capture = "Studio couldn’t read the game window. Check screen recording access and select the window again."
        case region = "Drag around the dialogue in the preview. Leave out the rest of the window."
        case size = "Select a smaller area around the dialogue."
        var errorDescription: String? { rawValue }
    }

    private struct Selection {
        let choice: Choice
        let size: CGSize
        let filter: SCContentFilter
        let configuration: SCStreamConfiguration
    }
    @Published private(set) var windows: [Choice] = []
    private var selection: Selection?
    private var generation = UUID()
    private var verifyAfter = ContinuousClock.now

    private func check(_ token: UUID) throws {
        try Task.checkCancellation()
        guard token == generation else { throw CancellationError() }
    }

    private func available(_ token: UUID) async throws -> [SCWindow] {
        try check(token)
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        } catch {
            try check(token)
            throw Failure.access
        }
        try check(token)
        return content.windows.filter {
            $0.isOnScreen && $0.windowLayer == 0 && $0.frame.width >= 80 && $0.frame.height >= 60 &&
                $0.owningApplication != nil && $0.owningApplication?.processID != ProcessInfo.processInfo.processIdentifier
        }
    }

    func list() async throws {
        try Task.checkCancellation()
        close()
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { throw Failure.access }
        let candidates = try await available(generation)
        var counts = [String: Int]()
        windows = candidates.compactMap { window -> Choice? in
            guard let app = window.owningApplication,
                  let owner = NSRunningApplication(processIdentifier: app.processID), !owner.isTerminated else { return nil }
            let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let base = title.isEmpty || title == app.applicationName ? app.applicationName
                : "\(app.applicationName) · \(title.prefix(96))"
            counts[base, default: 0] += 1
            let number = counts[base] ?? 1
            return Choice(id: window.windowID, name: number > 1 ? "\(base) (\(number))" : base, owner: owner)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func validate(_ choice: Choice, token: UUID) async throws -> SCWindow {
        let current = try await available(token)
        guard !choice.owner.isTerminated, let match = current.first(where: {
            $0.windowID == choice.id && $0.owningApplication?.processID == choice.owner.processIdentifier
        }) else { throw Failure.missing }
        return match
    }

    func choose(_ id: CGWindowID) async throws {
        let token = UUID()
        generation = token
        selection = nil
        guard let choice = windows.first(where: { $0.id == id }) else { throw Failure.missing }
        let window = try await validate(choice, token: token)
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let size = filter.contentRect.size
        let scale = min(CGFloat(filter.pointPixelScale), 1440 / max(size.width, size.height))
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              scale.isFinite, scale > 0 else { throw Failure.capture }
        let config = SCStreamConfiguration()
        config.width = max(1, Int((size.width * scale).rounded()))
        config.height = max(1, Int((size.height * scale).rounded()))
        config.showsCursor = false
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = true
        config.ignoreGlobalClipSingleWindow = true
        config.scalesToFit = true
        if #available(macOS 14.2, *) { config.includeChildWindows = false }
        selection = Selection(choice: choice, size: window.frame.size, filter: filter, configuration: config)
        verifyAfter = .now + .seconds(1)
    }

    func nextFrame() async throws -> CGImage {
        let token = generation
        try check(token)
        guard let current = selection, !current.choice.owner.isTerminated else { throw Failure.missing }
        do {
            // Window enumeration is considerably costlier than checking the process.
            if ContinuousClock.now >= verifyAfter {
                let window = try await validate(current.choice, token: token)
                guard window.frame.size == current.size else { throw Failure.resized }
                verifyAfter = .now + .seconds(1)
            }
            let image = try await SCScreenshotManager.captureImage(contentFilter: current.filter,
                                                                   configuration: current.configuration)
            try check(token)
            guard !current.choice.owner.isTerminated, image.width == current.configuration.width,
                  image.height == current.configuration.height else { throw Failure.capture }
            return image
        } catch {
            try check(token)
            selection = nil
            throw error as? Failure ?? Failure.capture
        }
    }

    func close() {
        generation = UUID()
        selection = nil
        windows = []
    }

    /// A top-left, unit-square selection. Round inward to avoid exporting pixels
    /// from just outside the rectangle the learner saw.
    static func pixelArea(_ image: CGImage, region: CGRect) throws -> CGRect {
        guard region.origin.x.isFinite, region.origin.y.isFinite,
              region.size.width.isFinite, region.size.height.isFinite,
              region.size.width > 0, region.size.height > 0,
              region.minX >= 0, region.minY >= 0, region.maxX <= 1, region.maxY <= 1,
              region.width < 1 || region.height < 1 else { throw Failure.region }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let x = ceil(region.minX * width), y = ceil(region.minY * height)
        let w = floor(region.maxX * width) - x, h = floor(region.maxY * height) - y
        guard w >= 4, h >= 4 else { throw Failure.region }
        guard w * h <= 4_000_000 else { throw Failure.size }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    static func crop(_ image: CGImage, region: CGRect) throws -> Data {
        let rect = try pixelArea(image, region: region)
        guard let part = image.cropping(to: rect),
              let png = NSBitmapImageRep(cgImage: part).representation(using: .png, properties: [:]),
              png.count <= 4_000_000 else { throw Failure.size }
        return png
    }
}

struct StudioGameCropView: View {
    let image: CGImage
    @Binding var region: CGRect
    @GestureState private var drag: CGRect?

    private func selection(_ value: DragGesture.Value, in size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let x = min(1, max(0, value.startLocation.x / size.width))
        let y = min(1, max(0, value.startLocation.y / size.height))
        let endX = min(1, max(0, value.location.x / size.width))
        let endY = min(1, max(0, value.location.y / size.height))
        return CGRect(x: min(x, endX), y: min(y, endY), width: abs(x - endX), height: abs(y - endY))
    }

    var body: some View {
        Image(decorative: image, scale: 1)
            .interpolation(.none).resizable().scaledToFit()
            .overlay {
                // Attach the gesture to the fitted image, excluding any letterboxing.
                GeometryReader { proxy in
                    let size = proxy.size
                    let part = drag ?? region
                    let box = CGRect(x: part.minX * size.width, y: part.minY * size.height,
                                     width: part.width * size.width, height: part.height * size.height)
                    ZStack {
                        Color.clear
                        if !box.isEmpty {
                            Path { path in
                                path.addRect(CGRect(origin: .zero, size: size))
                                path.addRect(box)
                            }.fill(.black.opacity(0.52), style: FillStyle(eoFill: true))
                            Path(box).stroke(.black.opacity(0.85), lineWidth: 4)
                            Path(box).stroke(.mint, lineWidth: 2)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 2)
                        .updating($drag) { value, state, _ in state = selection(value, in: size) }
                        .onEnded { region = selection($0, in: size) })
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Game window preview")
            .accessibilityHint("Drag around the dialogue to select the part Studio reads.")
            .help("Drag around the dialogue. Drag again to change the selection.")
    }
}
