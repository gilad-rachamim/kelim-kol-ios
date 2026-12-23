import AVFoundation
import SwiftUI

/// הקראה עם הקול העברי שבתוך האייפון: בלי שרת ובלי אינטרנט.
struct SpeakView: View {
    @State private var text = ""
    @State private var speed = Double(AVSpeechUtteranceDefaultSpeechRate)
    @State private var synthesizer = AVSpeechSynthesizer()

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                TextEditor(text: $text)
                    .padding(8)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("כתבו או הדביקו כאן טקסט להקראה")
                                .foregroundStyle(.tertiary)
                                .padding(16)
                                .allowsHitTesting(false)
                        }
                    }
                HStack {
                    Text("מהירות")
                    Slider(value: $speed, in: 0.3...0.65)
                }
                VStack(spacing: 10) {
                    Button { speak() } label: {
                        Label("להקריא", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("ButtonFill"))
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button { synthesizer.stopSpeaking(at: .immediate) } label: {
                        Text("לעצור").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }
            .padding()
            .navigationTitle("הקראת טקסט")
        }
    }

    private func speak() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "he-IL")
        utterance.rate = Float(speed)
        synthesizer.speak(utterance)
    }
}
