import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class TranscribeModel: ObservableObject {
    @Published var status = ""
    @Published var busy = false
    @Published var segments: [Segment] = []

    func text(stamps: Bool) -> String {
        var paragraphs: [[Segment]] = []
        var current: [Segment] = []
        for segment in segments {
            if let last = current.last, segment.start - last.end > 2 || current.count >= 6 {
                paragraphs.append(current)
                current = []
            }
            current.append(segment)
        }
        if !current.isEmpty { paragraphs.append(current) }
        return paragraphs.map { paragraph in
            let words = paragraph.map(\.text).joined(separator: " ")
            let start = Int(paragraph[0].start)
            return stamps ? String(format: "[%d:%02d] ", start / 60, start % 60) + words : words
        }.joined(separator: "\n\n")
    }

    func start(_ url: URL) {
        guard !busy else { return }
        busy = true
        segments = []
        status = "פותח את ההקלטה…"
        Task {
            // עותק זמני, כדי שההרשאה לקובץ לא תפוג באמצע
            let scoped = url.startAccessingSecurityScopedResource()
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: copy)
            let copied = (try? FileManager.default.copyItem(at: url, to: copy)) != nil
            if scoped { url.stopAccessingSecurityScopedResource() }
            defer {
                try? FileManager.default.removeItem(at: copy)
                busy = false
            }
            guard copied else { status = "לא הצלחתי לפתוח את הקובץ."; return }
            do {
                segments = try await TranscribeService().transcribe(copy) { self.status = $0 }
                status = segments.isEmpty ? "לא זוהה דיבור בהקלטה." : ""
            } catch {
                status = (error as? TranscribeError)?.errorDescription ?? TranscribeError.server.errorDescription!
            }
        }
    }
}

struct TranscribeView: View {
    @ObservedObject var model: TranscribeModel
    @State private var picking = false
    @State private var stamps = ProcessInfo.processInfo.environment["KOL_STAMPS"] == "1"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Button { picking = true } label: {
                        Label("לבחור הקלטה", systemImage: "folder").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.busy)

                    Text("אפשר גם לשתף הקלטה מווטסאפ ישר לאפליקציה. ההקלטה נשלחת לשרת שלנו לצורך התמלול.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    if model.busy { ProgressView() }
                    if !model.status.isEmpty { Text(model.status).multilineTextAlignment(.center) }

                    if !model.segments.isEmpty {
                        Toggle("להציג זמנים", isOn: $stamps)
                        HStack {
                            Button("להעתיק") { UIPasteboard.general.string = model.text(stamps: stamps) }
                            Spacer()
                            ShareLink("לשתף", item: model.text(stamps: stamps))
                        }
                        .buttonStyle(.bordered)
                        Text(model.text(stamps: stamps))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("מיזם הכלים של גילעד רחמים · בחינם ובלי פרסומות")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)
                }
                .padding()
            }
            .navigationTitle("תמלול הקלטה")
            .fileImporter(isPresented: $picking, allowedContentTypes: [.audio, .movie]) { result in
                if case .success(let url) = result { model.start(url) }
            }
        }
    }
}
