import AVFoundation
import XCTest
@testable import Kol

final class KolTests: XCTestCase {
    /// הקלטה סינתטית: 400 שניות, 44.1kHz סטריאו
    private func recording(seconds: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("long-\(seconds).wav")
        try? FileManager.default.removeItem(at: url)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100)!
        buffer.frameLength = 44_100
        for _ in 0..<seconds { try file.write(from: buffer) }
        return url
    }

    func testSplitLongRecording() throws {
        let pieces = try TranscribeService().split(recording(seconds: 400))
        XCTAssertEqual(pieces.count, 3)
        XCTAssertEqual(pieces.map { Int($0.offset.rounded()) }, [0, 150, 300])
        var total = 0
        for piece in pieces {
            XCTAssertEqual(String(decoding: piece.wav.prefix(4), as: UTF8.self), "RIFF")
            let declared = piece.wav.subdata(in: 40..<44).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            XCTAssertEqual(Int(declared), piece.wav.count - 44)
            XCTAssertLessThan(piece.wav.count, 6_800_000)
            total += piece.wav.count - 44
        }
        XCTAssertEqual(Double(total) / 32_000, 400, accuracy: 1)
    }

    func testSplitRejectsGarbage() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bad.opus")
        try Data(repeating: 7, count: 100).write(to: url)
        XCTAssertThrowsError(try TranscribeService().split(url))
    }

    @MainActor
    func testParagraphsAndStamps() {
        let model = TranscribeModel()
        model.segments = [Segment(start: 0, end: 1, text: "שלום"),
                          Segment(start: 65, end: 66, text: "וברכה")]
        XCTAssertEqual(model.text(stamps: false), "שלום\n\nוברכה")
        XCTAssertEqual(model.text(stamps: true), "[0:00] שלום\n\n[1:05] וברכה")
    }
}
