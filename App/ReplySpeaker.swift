// Modified for Dive from Stardive. See NOTICE.
import AVFoundation

/// Use system speech. The session stops feeding recognition before playback,
/// then resumes only after the voice has finished and the speaker tail has cleared.
@MainActor
final class ReplySpeaker {
    private let voice = AVSpeechSynthesizer()
    private var playback: Task<Void, Never>?
    private var resume: (() -> Void)?

    nonisolated static func phrase(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
    }

    func speak(_ text: String, resume: @escaping () -> Void) {
        cancel()
        self.resume = resume
        let line = AVSpeechUtterance(string: Self.phrase(text))
        line.voice = AVSpeechSynthesisVoice(language: "en-US")
        voice.usesApplicationAudioSession = true
        voice.speak(line)
        playback = Task { [weak self] in
            guard let self else { return }
            do {
                // Allow for asynchronous startup. Bound the pause if playback stalls.
                for i in 0..<300 {
                    try await Task.sleep(for: .milliseconds(100))
                    if i >= 4 && !voice.isSpeaking { break }
                }
                voice.stopSpeaking(at: .immediate)
                try await Task.sleep(for: .milliseconds(350))
                self.resume?()
                self.resume = nil
                playback = nil
            } catch { }
        }
    }

    func cancel() {
        playback?.cancel()
        playback = nil
        resume = nil
        voice.stopSpeaking(at: .immediate)
    }
}
