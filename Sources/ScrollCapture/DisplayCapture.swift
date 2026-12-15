import AppKit
import CoreMedia
import ScreenCaptureKit
import ScrollStitch

enum CaptureError: LocalizedError {
    case displayUnavailable
    case noFrames

    var errorDescription: String? {
        switch self {
        case .displayUnavailable: return "The selected display is no longer available."
        case .noFrames: return "No frames arrived from the selected display. Check Screen Recording access and try again."
        }
    }
}

final class DisplayCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private let frames = DispatchQueue(label: "scroll-capture.frames", qos: .userInitiated)
    private let updated: (Stitcher.Update) -> Void
    private let failed: (Error) -> Void
    private var stream: SCStream?
    private var stitcher: Stitcher?
    private var lastUpdate: Stitcher.Update?

    init(updated: @escaping (Stitcher.Update) -> Void, failed: @escaping (Error) -> Void) {
        self.updated = updated
        self.failed = failed
    }

    func start(region: CaptureRegion) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == region.displayID }) else {
            throw CaptureError.displayUnavailable
        }
        // Exclude the region outline and any other Scroll Capture windows.
        let ownApplication = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApplication, exceptingWindows: [])

        let configuration = SCStreamConfiguration()
        configuration.sourceRect = region.rect
        configuration.width = Int((region.rect.width * region.scale).rounded())
        configuration.height = Int((region.rect.height * region.scale).rounded())
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 24)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.showsCursor = false

        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
        self.stream = stream
        try await stream.startCapture()
    }

    func stop() async -> CaptureImage? {
        if let stream {
            do { try await stream.stopCapture() }
            catch {
                // The stream can already have stopped. The assembled rows remain available.
            }
            try? stream.removeStreamOutput(self, type: .screen)
            self.stream = nil
        }
        return frames.sync { stitcher?.image }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in self?.failed(error) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int,
              SCFrameStatus(rawValue: status) == .complete,
              let pixels = buffer.imageBuffer,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddress(pixels) else { return }

        let width = CVPixelBufferGetWidth(pixels)
        let height = CVPixelBufferGetHeight(pixels)
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        if stitcher == nil { stitcher = Stitcher(width: width, height: height) }
        guard let update = stitcher?.add(UnsafeRawBufferPointer(start: address, count: stride * height),
                                         bytesPerRow: stride) else { return }

        // Stationary frames leave the previous alignment state in place.
        guard update != .unchanged, update != lastUpdate else { return }
        lastUpdate = update
        DispatchQueue.main.async { [weak self] in self?.updated(update) }
    }
}
