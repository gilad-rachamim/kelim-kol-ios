import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class TranscribeModel: ObservableObject {
    @Published var status = ""
    @Published var busy = false
    @Published var segments: [Segment] = []

    /// אישור לשליחת הקלטות לתמלול בענן (אפל דורשת אישור מפורש לפני השליחה)
    @Published var askConsent = false
    private var pending: URL?
    static let consentKey = "cloudConsent"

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
        segments = []
        // עותק זמני, כדי שההרשאה לקובץ לא תפוג בזמן שממתינים לאישור
        let scoped = url.startAccessingSecurityScopedResource()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("kol-" + url.lastPathComponent)
        try? FileManager.default.removeItem(at: copy)
        let copied = (try? FileManager.default.copyItem(at: url, to: copy)) != nil
        if scoped { url.stopAccessingSecurityScopedResource() }
        guard copied else { status = "לא הצלחתי לפתוח את הקובץ."; return }
        if UserDefaults.standard.bool(forKey: Self.consentKey) {
            run(copy)
        } else {
            pending = copy
            status = ""
            askConsent = true
        }
    }

    func agree() {
        UserDefaults.standard.set(true, forKey: Self.consentKey)
        askConsent = false
        if let url = pending { pending = nil; run(url) }
    }

    /// סגירת המסך בלי אישור: שום דבר לא נשלח
    func dismissed() {
        guard let url = pending else { return }
        pending = nil
        try? FileManager.default.removeItem(at: url)
        status = "ההקלטה לא נשלחה. בלי אישור אין תמלול."
    }

    private func run(_ copy: URL) {
        busy = true
        status = "פותח את ההקלטה…"
        Task {
            defer {
                try? FileManager.default.removeItem(at: copy)
                busy = false
            }
            do {
                segments = try await TranscribeService().transcribe(copy) { self.status = $0 }
                status = segments.isEmpty ? "לא זוהה דיבור בהקלטה." : ""
            } catch {
                status = (error as? TranscribeError)?.errorDescription ?? TranscribeError.server.errorDescription!
            }
        }
    }
}

struct ConsentView: View {
    @ObservedObject var model: TranscribeModel

    var body: some View {
        VStack(spacing: 18) {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "icloud.and.arrow.up")
                        .font(.system(size: 56))
                        .foregroundStyle(.tint)
                    Text("ההקלטה נשלחת לתמלול בענן")
                        .font(.title2.bold())
                    Text("כדי לתמלל, ההקלטה שבחרתם נשלחת בחיבור מוצפן לשרת של מיזם הכלים, ומשם לשירות תמלול בינה מלאכותית בענן של חברת RunPod.")
                    Text("השרת שלנו לא שומר את ההקלטה או את הטקסט. אצל RunPod הם נשמרים לזמן קצר בלבד, לצורך העיבוד.")
                    Text("ההקראה בקול נעשית בתוך המכשיר ולא נשלחת לשום מקום.")
                    Link("מדיניות הפרטיות", destination: privacyURL)
                }
                .multilineTextAlignment(.center)
                .padding()
            }
            Button { model.agree() } label: {
                Text("מסכימים, לתמלל").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("ButtonFill"))
            Button("לא עכשיו") { model.askConsent = false }
        }
        .controlSize(.large)
        .padding()
    }
}

private let privacyURL = URL(string: "https://hakelim.com/kelim/pratiut/#kol-ios")!

struct TranscribeView: View {
    @ObservedObject var model: TranscribeModel
    @State private var picking = false
    @AppStorage(TranscribeModel.consentKey) private var consented = false
    @State private var stamps = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Button { picking = true } label: {
                        Label("לבחור הקלטה", systemImage: "folder").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
            .tint(Color("ButtonFill"))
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
                    Link(destination: privacyURL) {
                        Text("מדיניות הפרטיות").frame(minWidth: 44, minHeight: 44)
                    }
                    .font(.footnote)
                    if consented {
                        Button { consented = false } label: {
                            Text("לבטל את האישור לתמלול בענן").frame(minHeight: 44)
                        }
                        .font(.footnote)
                    }
                }
                .padding()
            }
            .navigationTitle("תמלול הקלטה")
            .sheet(isPresented: $model.askConsent, onDismiss: { model.dismissed() }) {
                ConsentView(model: model)
                    .environment(\.layoutDirection, .rightToLeft)
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.audio, .movie]) { result in
                if case .success(let url) = result { model.start(url) }
            }
        }
    }
}
