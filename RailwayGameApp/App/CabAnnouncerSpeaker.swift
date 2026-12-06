import AVFoundation
import GamePresentation

/// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): native iOS system TTS speaker for
/// in-train cabin announcements using `AVSpeechSynthesizer`.
///
/// Uses the application's existing ambient audio session (never mutates the
/// shared audio session on the main thread), degrades gracefully
/// when no system voice is installed (such as stripped iOS Simulator runtimes),
/// and immediately silences active speech on unfollow, pause, fast-forward,
/// mute, or app backgrounding.
@MainActor
final class CabAnnouncerSpeaker {
    private var synthesizer: AVSpeechSynthesizer?

    /// Slightly unhurried PA cadence relative to the system default rate.
    private static let speechRate: Float = min(
        max(AVSpeechUtteranceDefaultSpeechRate * 0.96, AVSpeechUtteranceMinimumSpeechRate),
        AVSpeechUtteranceMaximumSpeechRate
    )

    init() {}

    /// Speaks `announcement` at `volume` (`0...1`) if a matching system voice is installed.
    func speak(_ announcement: CabAnnouncement, volume: Float) {
        let clampedVolume = min(max(volume, 0), 1)
        guard clampedVolume > 0,
              !announcement.text.isEmpty,
              let voice = Self.voice(for: announcement.voiceLanguage)
        else {
            stop()
            return
        }

        let synth = synthesizer ?? {
            let created = AVSpeechSynthesizer()
            synthesizer = created
            return created
        }()

        if synth.isSpeaking || synth.isPaused {
            synth.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: announcement.text)
        utterance.voice = voice
        utterance.volume = clampedVolume
        utterance.rate = Self.speechRate
        utterance.pitchMultiplier = 1.0
        utterance.postUtteranceDelay = 0.15
        synth.speak(utterance)
    }

    /// Immediately stops any ongoing or paused cabin announcement.
    func stop() {
        guard let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused else { return }
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// Resolves a system voice for BCP-47 `languageTag`, returning `nil` cleanly
    /// if the device/simulator has no voices installed for that language.
    private static func voice(for languageTag: String) -> AVSpeechSynthesisVoice? {
        if let exact = AVSpeechSynthesisVoice(language: languageTag) {
            return exact
        }
        let primary = languageTag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { String($0).lowercased() }
        guard let primary else { return nil }
        let installed = AVSpeechSynthesisVoice.speechVoices()
        if let regionMatch = installed.first(where: { $0.language.caseInsensitiveCompare(languageTag) == .orderedSame }) {
            return regionMatch
        }
        return installed.first { voice in
            voice.language.lowercased().hasPrefix(primary)
        }
    }
}
