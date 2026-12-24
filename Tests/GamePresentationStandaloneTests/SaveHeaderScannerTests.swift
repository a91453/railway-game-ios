import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1595: the streaming save-header scan (decision 1456) takes an
/// empty chunk from its reader as the end of the file, as it takes `nil`,
/// so a reader that keeps answering with no bytes ends the scan at once
/// instead of keeping it going round for ever.
final class SaveHeaderScannerTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("SaveHeaderScannerTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A reader handing out `chunks` in turn, then empty chunks; it counts
    /// its calls, and after `limit` answers `nil` so a scan that would not
    /// stop at an empty chunk ends (and fails the count) instead of hanging.
    private final class Reader {
        private let chunks: [Data]
        private let limit: Int
        private(set) var calls = 0

        init(_ chunks: [Data], limit: Int = 100) {
            self.chunks = chunks
            self.limit = limit
        }

        func read() -> Data? {
            calls += 1
            guard calls <= limit else { return nil }
            return calls <= chunks.count ? chunks[calls - 1] : Data()
        }
    }

    private func saveData() throws -> Data {
        let entry = try SaveLibrary(directory: directory).save(.newGame(), as: .autosave, at: Date(timeIntervalSince1970: 1_790_000_000))
        return try Data(contentsOf: directory.appendingPathComponent(entry.id))
    }

    func testEmptyChunksAfterAWholeSaveEndTheScanAtOnce() throws {
        let data = try saveData()
        let third = data.count / 3
        let pieces = [data.prefix(third), data.dropFirst(third).prefix(third), data.dropFirst(2 * third)].map { Data($0) }
        XCTAssertTrue(pieces.allSatisfy { !$0.isEmpty })
        let reader = Reader(pieces)

        let streamed = try SaveHeaderScanner.scan(readChunk: reader.read, includeAutosaveMap: true)
        let whole = try XCTUnwrap(SaveHeaderScanner.scan(data: data, includeAutosaveMap: true))
        XCTAssertEqual(reader.calls, pieces.count + 1, "the first empty chunk is the end")
        XCTAssertEqual(streamed.headerJSON, whole.headerJSON)
        XCTAssertEqual(streamed.autosaveMapJSON, whole.autosaveMapJSON)
        XCTAssertEqual(streamed.worldByteRange, whole.worldByteRange)
    }

    func testEmptyChunksInsideASaveEndItAsCutShort() throws {
        let data = try saveData()
        let reader = Reader([Data(data.prefix(data.count / 2))])
        XCTAssertThrowsError(try SaveHeaderScanner.scan(readChunk: reader.read, includeAutosaveMap: false)) { error in
            guard case SaveHeaderScanner.ScanError.invalidJSON = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(reader.calls, 2, "half a save, then the end")
    }

    func testAReaderOfOnlyEmptyChunksIsAnEmptyFile() {
        let reader = Reader([])
        XCTAssertThrowsError(try SaveHeaderScanner.scan(readChunk: reader.read, includeAutosaveMap: false)) { error in
            guard case SaveHeaderScanner.ScanError.invalidJSON = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(reader.calls, 1)
    }
}
