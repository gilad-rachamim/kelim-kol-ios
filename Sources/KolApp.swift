import SwiftUI

@main
struct KolApp: App {
    init() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["KOL_RESET"] == "1" {
            UserDefaults.standard.removeObject(forKey: TranscribeModel.consentKey)
        }
        #endif
    }

    @StateObject private var model = TranscribeModel()
    @State private var tab = ProcessInfo.processInfo.environment["KOL_TAB"] == "speak" ? 1 : 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                TranscribeView(model: model)
                    .tabItem { Label("תמלול", systemImage: "waveform") }.tag(0)
                SpeakView()
                    .tabItem { Label("הקראה", systemImage: "speaker.wave.2") }.tag(1)
            }
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "he"))
            .onOpenURL { url in
                tab = 0
                model.start(url)
            }
            .task {
                // לבדיקה אוטומטית בסימולטור בלבד: קובץ לדוגמה שמתומלל בפתיחה
                if let path = ProcessInfo.processInfo.environment["KOL_SAMPLE"] {
                    model.start(URL(fileURLWithPath: path))
                }
            }
        }
    }
}
