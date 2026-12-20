import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct FrameImage: @unchecked Sendable {
    let image: CGImage
}

struct CursorSprites: Sendable {
    let normal: FrameImage
    let pressed: FrameImage
    let tip: CGPoint
}

struct Composition: Sendable {
    let backdrop: FrameImage
    let foregroundOrigin: CGPoint
    let sprites: CursorSprites
    let scale: CGFloat
}

@MainActor
final class CursorTrack {
    private var from: CGPoint
    private var to: CGPoint
    private var start: TimeInterval = 0
    private var duration: TimeInterval = 0
    var pressed = false

    init(at point: CGPoint) {
        from = point
        to = point
    }

    func move(to point: CGPoint, over seconds: TimeInterval) {
        from = position(at: ProcessInfo.processInfo.systemUptime)
        to = point
        start = ProcessInfo.processInfo.systemUptime
        duration = seconds
    }

    func position(at time: TimeInterval) -> CGPoint {
        guard duration > 0 else { return to }
        let progress = Self.easeInOut(min(1, max(0, (time - start) / duration)))
        return CGPoint(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress)
    }

    private static func easeInOut(_ x: Double) -> Double {
        let (x1, x2) = (0.42, 0.58)
        var t = x
        for _ in 0..<8 {
            let current = 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t - x
            let slope = 3 * (1 - t) * (1 - t) * x1 + 6 * (1 - t) * t * (x2 - x1) + 3 * t * t * (1 - x2)
            guard abs(slope) > 1e-6 else { break }
            t -= current / slope
        }
        return 3 * (1 - t) * t * t + t * t * t
    }
}

@MainActor
final class SceneRecorder<Content: View> {
    private let host: NSHostingView<Content>
    private let window: NSWindow
    private let size: CGSize
    private let scale: CGFloat
    private let encoder = DispatchGroup()
    private let encodeQueue = DispatchQueue(label: "readme-shots-encode", qos: .userInitiated, attributes: .concurrent)
    private var captureTask: Task<Void, Never>?
    private var frames: [(time: TimeInterval, file: String)] = []
    private var started: TimeInterval = 0
    private var frameDir: URL?
    private var composition: Composition?
    private var cursor: CursorTrack?

    init(size: CGSize, scale: CGFloat, content: Content) {
        self.size = size
        self.scale = scale
        host = NSHostingView(rootView: content)
        host.frame = NSRect(origin: .zero, size: size)
        window = NSWindow(contentRect: NSRect(x: -30_000, y: -30_000, width: size.width, height: size.height),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
    }

    func close() {
        window.orderOut(nil)
    }

    func capture() -> FrameImage {
        host.layoutSubtreeIfNeeded()
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return FrameImage(image: rep.cgImage!)
    }

    func still(to url: URL) throws {
        try writePNG(capture(), to: url)
    }

    func startRecording(into dir: URL, composition: Composition, cursor: CursorTrack) throws {
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        frameDir = dir
        self.composition = composition
        self.cursor = cursor
        frames = []
        started = ProcessInfo.processInfo.systemUptime
        recordFrame()
        captureTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(8))
                } catch {
                    return
                }
                self?.recordFrame()
            }
        }
    }

    func stopRecording() throws {
        captureTask?.cancel()
        captureTask = nil
        recordFrame()
        encoder.wait()
        guard let frameDir else { preconditionFailure("stopRecording without startRecording") }
        var list = "ffconcat version 1.0\n"
        for (index, frame) in frames.enumerated() {
            let next = index + 1 < frames.count ? frames[index + 1].time : frame.time + 1.0 / 30
            list += "file '\(frame.file)'\nduration \(String(format: "%.4f", max(next - frame.time, 0.001)))\n"
        }
        list += "file '\(frames.last!.file)'\n"
        try list.write(to: frameDir.appendingPathComponent("frames.ffconcat"), atomically: true, encoding: .utf8)
    }

    private func recordFrame() {
        guard let frameDir, let composition, let cursor else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let frame = capture()
        let pointer = cursor.position(at: now)
        let pressed = cursor.pressed
        let file = String(format: "f%05d.png", frames.count)
        frames.append((now - started, file))
        let url = frameDir.appendingPathComponent(file)
        encoder.enter()
        encodeQueue.async { [encoder] in
            do {
                try writePNG(compose(frame, in: composition, pointer: pointer, pressed: pressed), to: url)
            } catch {
                preconditionFailure("could not write \(url.path): \(error)")
            }
            encoder.leave()
        }
    }
}

func compose(_ foreground: FrameImage, in composition: Composition, pointer: CGPoint, pressed: Bool) -> FrameImage {
    let backdrop = composition.backdrop.image
    let scale = composition.scale
    let height = CGFloat(backdrop.height)
    let context = CGContext(data: nil, width: backdrop.width, height: backdrop.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(backdrop, in: CGRect(x: 0, y: 0, width: backdrop.width, height: backdrop.height))
    let fg = foreground.image
    context.draw(fg, in: CGRect(x: composition.foregroundOrigin.x * scale,
                                y: height - composition.foregroundOrigin.y * scale - CGFloat(fg.height),
                                width: CGFloat(fg.width), height: CGFloat(fg.height)))
    let sprite = (pressed ? composition.sprites.pressed : composition.sprites.normal).image
    let tip = composition.sprites.tip
    context.draw(sprite, in: CGRect(x: (pointer.x - tip.x) * scale,
                                    y: height - (pointer.y - tip.y) * scale - CGFloat(sprite.height),
                                    width: CGFloat(sprite.width), height: CGFloat(sprite.height)))
    return FrameImage(image: context.makeImage()!)
}

func writePNG(_ frame: FrameImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
    }
    CGImageDestinationAddImage(destination, frame.image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
    }
}
