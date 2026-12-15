import Foundation

public struct CaptureImage: Sendable {
    public let width: Int
    public let height: Int
    fileprivate let bands: [Data]

    public var pixels: Data {
        var result = Data(capacity: width * height * 4)
        for band in bands { result.append(band) }
        return result
    }
}

public struct Stitcher {
    public enum Update: Equatable { case accepted, unchanged, noOverlap, limitReached }

    private let width: Int
    private let height: Int
    private let maximumHeight: Int
    private let edgeRows: Int
    private let columns: [Int]
    private var previous: [UInt8]?
    private var position = 0
    private var top = 0
    private var bottom = 0
    private var topEdge = Data()
    private var above = [Data]()
    private var below = [Data]()
    private var bottomEdge = Data()

    public init(width: Int, height: Int, maximumHeight: Int = 50_000) {
        precondition(width > 0 && height > 0)
        self.width = width
        self.height = height
        edgeRows = height / 8
        // Leave space for encoding and always allow the first frame.
        self.maximumHeight = max(height, min(maximumHeight, 128 * 1024 * 1024 / (width * 4)))
        let count = min(28, width)
        let margin = width / 25
        columns = (0..<count).map { margin + $0 * (width - 2 * margin) / count }
    }

    public var image: CaptureImage {
        let bands = [topEdge] + Array(above.reversed()) + below + [bottomEdge]
        return CaptureImage(width: width, height: bottom - top, bands: bands)
    }

    /// Accepts top-to-bottom BGRA rows. A failed alignment leaves the last good frame in place.
    public mutating func add(_ pixels: UnsafeRawBufferPointer, bytesPerRow: Int) -> Update {
        let signature = makeSignature(pixels, bytesPerRow: bytesPerRow)
        guard let previous else {
            topEdge = copyRows(0..<edgeRows, from: pixels, bytesPerRow: bytesPerRow)
            below.append(copyRows(edgeRows..<(height - edgeRows), from: pixels, bytesPerRow: bytesPerRow))
            bottomEdge = copyRows((height - edgeRows)..<height, from: pixels, bytesPerRow: bytesPerRow)
            bottom = height
            self.previous = signature
            return .accepted
        }

        if previous == signature { return .unchanged }
        guard let offset = align(previous, with: signature) else { return .noOverlap }
        if offset == 0 { return .unchanged }

        let next = position + offset
        let nextBottom = next + height
        guard max(bottom, nextBottom) - min(top, next) <= maximumHeight else { return .limitReached }
        // Keep the outer rows replaceable. A later frame exposes the same content
        // farther inside its viewport, clear of toolbars or clipping at its edges.
        if next < top {
            above.append(copyRows(edgeRows..<(top + edgeRows - next), from: pixels, bytesPerRow: bytesPerRow))
            topEdge = copyRows(0..<edgeRows, from: pixels, bytesPerRow: bytesPerRow)
            top = next
        }
        if nextBottom > bottom {
            let start = bottom - edgeRows - next
            below.append(copyRows(start..<(height - edgeRows), from: pixels, bytesPerRow: bytesPerRow))
            bottomEdge = copyRows((height - edgeRows)..<height, from: pixels, bytesPerRow: bytesPerRow)
            bottom = nextBottom
        }
        position = next
        self.previous = signature
        return .accepted
    }

    private func makeSignature(_ pixels: UnsafeRawBufferPointer, bytesPerRow: Int) -> [UInt8] {
        let bytes = pixels.bindMemory(to: UInt8.self)
        var signature = [UInt8]()
        signature.reserveCapacity(height * columns.count)
        for row in 0..<height {
            let rowStart = row * bytesPerRow
            for column in columns {
                let index = rowStart + column * 4
                let luminance = (Int(bytes[index]) + 2 * Int(bytes[index + 1]) + Int(bytes[index + 2])) / 4
                signature.append(UInt8(luminance))
            }
        }
        return signature
    }

    private func align(_ previous: [UInt8], with frame: [UInt8]) -> Int? {
        let searchLimit = height * 7 / 10
        return previous.withUnsafeBufferPointer { old in
            frame.withUnsafeBufferPointer { new in
                // Rank every displacement cheaply, then verify candidates with denser samples.
                let candidates = (-searchLimit...searchLimit).map { shift in
                    (shift: shift, score: distance(old, new, shift: shift, rows: 24, columnStep: 2))
                }.sorted { $0.score < $1.score }

                let matches = candidates.prefix(12).map { candidate in
                    (shift: candidate.shift, score: distance(old, new, shift: candidate.shift, rows: 100, columnStep: 1))
                }.sorted { $0.score < $1.score }

                guard let best = matches.first, best.score < 3.5 else { return nil }
                if let alternate = matches.first(where: { abs($0.shift - best.shift) > 2 }),
                   alternate.score - best.score < 0.8 { return nil }
                return best.shift
            }
        }
    }

    private func distance(
        _ old: UnsafeBufferPointer<UInt8>, _ new: UnsafeBufferPointer<UInt8>,
        shift: Int, rows: Int, columnStep: Int
    ) -> Double {
        // Match the shared interior, leaving enough rows to distinguish large jumps.
        let sharedRows = height - abs(shift)
        let margin = min(edgeRows, (sharedRows - max(1, height / 5)) / 2)
        let oldStart = max(0, shift) + margin
        let newStart = max(0, -shift) + margin
        let overlap = sharedRows - 2 * margin
        let samples = min(rows, overlap)
        let width = columns.count
        var difference = 0
        for sample in 0..<samples {
            let row = (2 * sample + 1) * overlap / (2 * samples)
            let oldIndex = (oldStart + row) * width
            let newIndex = (newStart + row) * width
            for column in stride(from: 0, to: width, by: columnStep) {
                difference += min(64, abs(Int(old[oldIndex + column]) - Int(new[newIndex + column])))
            }
        }
        return Double(difference) / Double(samples * ((width + columnStep - 1) / columnStep))
    }

    private func copyRows(_ rows: Range<Int>, from pixels: UnsafeRawBufferPointer, bytesPerRow: Int) -> Data {
        let rowSize = width * 4
        let start = pixels.baseAddress!.advanced(by: rows.lowerBound * bytesPerRow)
        if bytesPerRow == rowSize { return Data(bytes: start, count: rows.count * rowSize) }
        var result = Data(count: rows.count * rowSize)
        result.withUnsafeMutableBytes { output in
            for row in 0..<rows.count {
                output.baseAddress!.advanced(by: row * rowSize)
                    .copyMemory(from: start.advanced(by: row * bytesPerRow), byteCount: rowSize)
            }
        }
        return result
    }
}
