import AVFoundation
import Foundation

struct Segment: Decodable {
    let start: Double
    let end: Double
    let text: String
}

enum TranscribeError: LocalizedError {
    case limit, server, tooBigFormat, timeout

    var errorDescription: String? {
        switch self {
        case .limit: return "הגעתם לתקרה היומית: 5 שעות הקלטה ביום. אפשר לנסות שוב מחר."
        case .server: return "התמלול לא הצליח. בדקו את החיבור לאינטרנט ונסו שוב."
        case .tooBigFormat: return "הקובץ גדול, ואת הסוג שלו אי אפשר לחתוך באייפון. נסו קובץ קצר יותר."
        case .timeout: return "התמלול לקח יותר מדי זמן. נסו שוב."
        }
    }
}

/// אותו שרת ואותה שיטה כמו בדף התמלול באתר (assets/tamlul.js): קובץ קטן נשלח כמו שהוא,
/// קובץ גדול נחתך לחלקי WAV של 2.5 דקות.
struct TranscribeService {
    private var api: String {
        #if DEBUG
        // לבדיקות אוטומטיות בלבד: שרת דמה
        if let test = ProcessInfo.processInfo.environment["KOL_API"] { return test }
        #endif
        return "https://gilad-hub.gilad4049.workers.dev/tamlul"
    }
    private let rawMax = 6_800_000
    private let rate = 16_000
    private let pieceSeconds = 150

    func transcribe(_ url: URL, progress: @escaping @MainActor (String) -> Void) async throws -> [Segment] {
        let size = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        let seconds = try? await AVURLAsset(url: url).load(.duration).seconds
        if size <= rawMax && (seconds ?? 0) <= 2400 {
            await progress("מתמלל…")
            return try await send(Data(contentsOf: url), seconds: seconds)
        }
        await progress("מכין את ההקלטה…")
        let pieces = try split(url)
        var all: [Segment] = []
        for (index, piece) in pieces.enumerated() {
            await progress("מתמלל חלק \(index + 1) מתוך \(pieces.count)…")
            let segments = try await send(piece.wav, seconds: nil)
            all += segments.map { Segment(start: $0.start + piece.offset, end: $0.end + piece.offset, text: $0.text) }
        }
        return all
    }

    private func request(_ path: String) -> URLRequest {
        var request = URLRequest(url: URL(string: api + path)!)
        // השרת מקבל פניות רק מהאתר שלנו
        request.setValue("https://hakelim.com", forHTTPHeaderField: "Origin")
        return request
    }

    private func send(_ data: Data, seconds: Double?) async throws -> [Segment] {
        var run = request("/run")
        run.httpMethod = "POST"
        run.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["b64": data.base64EncodedString(), "lang": "he"]
        if let seconds, seconds.isFinite, seconds > 0 { body["sec"] = Int(seconds.rounded()) }
        run.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (reply, response) = try await URLSession.shared.data(for: run)
        if (response as? HTTPURLResponse)?.statusCode == 429 { throw TranscribeError.limit }
        struct Started: Decodable { let token: String? }
        guard let token = try JSONDecoder().decode(Started.self, from: reply).token else { throw TranscribeError.server }

        struct Status: Decodable { let status: String?; let segments: [Segment]?; let error: String? }
        let began = Date()
        while Date().timeIntervalSince(began) < 1200 {
            try await Task.sleep(for: .seconds(2))
            let (data, _) = try await URLSession.shared.data(for: request("/status/" + token))
            let status = try JSONDecoder().decode(Status.self, from: data)
            if status.status == "COMPLETED" { return status.segments ?? [] }
            if status.status == "FAILED" || status.status == "CANCELLED" || status.error != nil {
                throw TranscribeError.server
            }
        }
        throw TranscribeError.timeout
    }

    func split(_ url: URL) throws -> [(offset: Double, wav: Data)] {
        guard let file = try? AVAudioFile(forReading: url),
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(rate), channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: file.processingFormat, to: target)
        else { throw TranscribeError.tooBigFormat }

        var pieces: [(offset: Double, wav: Data)] = []
        var pending = Data()
        var offset = 0.0
        let pieceBytes = pieceSeconds * rate * 2
        var finished = false

        while !finished {
            let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(rate))!
            var failure: NSError?
            let state = converter.convert(to: output, error: &failure) { _, inputStatus in
                let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192)!
                if file.framePosition >= file.length || (try? file.read(into: input)) == nil || input.frameLength == 0 {
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                inputStatus.pointee = .haveData
                return input
            }
            if state == .error || failure != nil { throw TranscribeError.tooBigFormat }
            finished = state == .endOfStream
            if let samples = output.int16ChannelData {
                pending.append(Data(bytes: samples[0], count: Int(output.frameLength) * 2))
            }
            while pending.count >= pieceBytes || (finished && !pending.isEmpty) {
                let take = min(pieceBytes, pending.count)
                pieces.append((offset, wav(Data(pending.prefix(take)))))
                offset += Double(take) / Double(rate * 2)
                pending = Data(pending.dropFirst(take))
            }
        }
        return pieces
    }

    private func wav(_ pcm: Data) -> Data {
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: value.utf8) }
        func u32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        text("RIFF"); u32(36 + pcm.count); text("WAVE"); text("fmt "); u32(16); u16(1); u16(1)
        u32(rate); u32(rate * 2); u16(2); u16(16); text("data"); u32(pcm.count)
        data.append(pcm)
        return data
    }
}
