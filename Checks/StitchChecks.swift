import Foundation
import ImageIO
import ScrollStitch

@main
struct StitchChecks {
    static func main() throws {
        let checks = StitchChecks()
        checks.testStitchesBothDirectionsWithoutDuplicateRows()
        checks.testIgnoresStationaryFramesAndRecoversAfterLostOverlap()
        checks.testSizeLimitPreservesPreviousCapture()
        try checks.testFixedScreenBandsDoNotRepeatAtStitches(bandRows: 1)
        try checks.testFixedScreenBandsDoNotRepeatAtStitches(bandRows: 3)
        try checks.testPaddedFramesEncodeAsOnePNG()
        print("All stitching and PNG checks passed.")
    }

    private let width = 72
    private let height = 150

    private func pixels(_ rows: Range<Int>) -> Data {
        var bytes = [UInt8]()
        for y in rows {
            for x in 0..<width {
                var value = UInt32(y) &* 0x9E3779B9 &+ UInt32(x) &* 0x85EBCA6B
                value = (value ^ (value >> 16)) &* 0x7FEB352D
                let shade = y % 23 < 11 ? UInt8(249) : UInt8(truncatingIfNeeded: value >> 16)
                bytes.append(contentsOf: [shade, shade, shade, 255])
            }
        }
        return Data(bytes)
    }

    private func accept(_ offset: Int, into stitcher: inout Stitcher) -> Stitcher.Update {
        let data = pixels(offset..<(offset + height))
        return data.withUnsafeBytes { stitcher.add($0, bytesPerRow: width * 4) }
    }

    func testStitchesBothDirectionsWithoutDuplicateRows() {
        var stitcher = Stitcher(width: width, height: height)
        for offset in [100, 141, 181, 130, 76, 27, 67, 168, 251] {
            precondition(accept(offset, into: &stitcher) == .accepted, "position \(offset)")
        }
        precondition(stitcher.image.height == 374)
        precondition(stitcher.image.pixels == pixels(27..<401))
    }

    func testIgnoresStationaryFramesAndRecoversAfterLostOverlap() {
        var stitcher = Stitcher(width: width, height: height)
        precondition(accept(0, into: &stitcher) == .accepted)
        precondition(accept(0, into: &stitcher) == .unchanged)
        precondition(accept(400, into: &stitcher) == .noOverlap)
        precondition(stitcher.image.pixels == pixels(0..<height))
        precondition(accept(51, into: &stitcher) == .accepted)
        precondition(stitcher.image.pixels == pixels(0..<201))
    }

    func testSizeLimitPreservesPreviousCapture() {
        var stitcher = Stitcher(width: width, height: height, maximumHeight: 177)
        precondition(accept(0, into: &stitcher) == .accepted)
        precondition(accept(28, into: &stitcher) == .limitReached)
        precondition(stitcher.image.pixels == pixels(0..<height))
        precondition(accept(27, into: &stitcher) == .accepted)
        precondition(stitcher.image.height == 177)
    }

    func testFixedScreenBandsDoNotRepeatAtStitches(bandRows: Int) throws {
        let rowSize = width * 4
        let fixedBand = Data(repeating: 34, count: bandRows * rowSize)
        var stitcher = Stitcher(width: width, height: height)
        for offset in [80, 114, 157, 112, 72, 34, 73, 155, 200] {
            var frame = pixels(offset..<(offset + height))
            let topBand = 2 * rowSize
            let bottomBand = (height - 5) * rowSize
            frame.replaceSubrange(topBand..<(topBand + fixedBand.count), with: fixedBand)
            frame.replaceSubrange(bottomBand..<(bottomBand + fixedBand.count), with: fixedBand)
            let update = frame.withUnsafeBytes { stitcher.add($0, bytesPerRow: rowSize) }
            guard update == .accepted else {
                throw CheckFailure(description: "Alignment at \(offset) returned \(update)")
            }
        }

        let image = stitcher.image
        guard image.height == 316 else {
            throw CheckFailure(description: "Expected 316 rows, stitched \(image.height)")
        }
        let interior = image.pixels[(5 * rowSize)..<((image.height - 5) * rowSize)]
        guard interior == pixels(39..<345) else {
            throw CheckFailure(description: "Fixed screen bands appeared inside the stitched image")
        }
    }

    func testPaddedFramesEncodeAsOnePNG() throws {
        let stride = width * 4 + 32
        var stitcher = Stitcher(width: width, height: height)
        for offset in [0, 65] {
            var padded = Data(capacity: stride * height)
            let frame = pixels(offset..<(offset + height))
            for row in 0..<height {
                padded.append(frame[(row * width * 4)..<((row + 1) * width * 4)])
                padded.append(Data(repeating: 1, count: 32))
            }
            let update = padded.withUnsafeBytes { stitcher.add($0, bytesPerRow: stride) }
            precondition(update == .accepted)
        }
        let image = stitcher.image
        precondition(image.pixels == pixels(0..<215))

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("scroll.png")
        try PNGWriter.write(image, to: url)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { preconditionFailure("PNG could not be decoded") }
        precondition(CGImageSourceGetCount(source) == 1)
        precondition(decoded.width == width && decoded.height == 215)
    }
}

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}
