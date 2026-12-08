#if canImport(AVFoundation)
import AVFoundation
#endif
import Foundation
import GamePresentation

/// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`) + Decision 1228 (five-language PA
/// common audio library & splicing engine): sequential cabin PA speaker for
/// `RailwayGameApp`.
///
/// Architecture:
/// - Plays bundled pre-recorded `.m4a` phrases (and optional per-MapPack
///   station-name `.m4a` clips via ``stationAudioResolver``, PR-A0b hook)
///   through a single shared `AVAudioEngine` + `AVAudioPlayerNode` PA bus:
///   `280 Hz` high-pass + `3.6 kHz` low-pass (`AVAudioUnitEQ`) + `12%` wet
///   `.smallRoom` micro-reverb (`AVAudioUnitReverb`).
/// - Falls back solely for unrecorded station/line names (or missing `.m4a`
///   resources at runtime) to `AVSpeechSynthesizer` with strict voice quality
///   ranking (`.premium` → `.enhanced` → `.default`), tuned rate, and tight
///   splice cadence.
/// - Never mutates the shared audio session (preserving `AudioSessionSourceTests`),
///   pauses its audio engine immediately when idle, and cancels any active
///   playback without overlap on stop or next announcement.
@MainActor
final class CabAnnouncerSpeaker {
    /// Extension hook for per-MapPack pre-recorded station-name `.m4a` clips
    /// (PR-A0b). When `nil` or returning `nil`, only the station name itself
    /// falls back to ranked `AVSpeechSynthesizer` while surrounding phrases
    /// stay on pre-recorded `.m4a`.
    var stationAudioResolver: CabStationAudioResolver?

#if canImport(AVFoundation)
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var eqUnit: AVAudioUnitEQ?
    private var reverbUnit: AVAudioUnitReverb?
    private var busFormat: AVAudioFormat?

    private var synthesizer: AVSpeechSynthesizer?
    private var synthesizerDelegate: SynthesizerDelegate?

    private var playbackTask: Task<Void, Never>?
    private var playbackGeneration: UInt64 = 0

    private var audioCallbackToken: UInt64 = 0
    private var activeAudioContinuation: CheckedContinuation<Void, Never>?

    private var activeUtteranceID: ObjectIdentifier?
    private var activeSpeechContinuation: CheckedContinuation<Void, Never>?

    /// Slightly unhurried PA cadence for inline station/line name splices.
    private static let inlineSpeechRate: Float = min(
        max(AVSpeechUtteranceDefaultSpeechRate * 0.94, AVSpeechUtteranceMinimumSpeechRate),
        AVSpeechUtteranceMaximumSpeechRate
    )

    /// Full-text fallback cadence when no pre-recorded segments are available.
    private static let fallbackSpeechRate: Float = min(
        max(AVSpeechUtteranceDefaultSpeechRate * 0.96, AVSpeechUtteranceMinimumSpeechRate),
        AVSpeechUtteranceMaximumSpeechRate
    )

    private static let inlinePostUtteranceDelay: TimeInterval = 0.03
    private static let fallbackPostUtteranceDelay: TimeInterval = 0.15
#endif

    init(stationAudioResolver: CabStationAudioResolver? = nil) {
        self.stationAudioResolver = stationAudioResolver
    }

    /// Plays `announcement` at `volume` (`0...1`), immediately interrupting any
    /// previous announcement so voices never overlap.
    func speak(_ announcement: CabAnnouncement, volume: Float) {
        stop()
#if canImport(AVFoundation)
        let clampedVolume = min(max(volume, 0), 1)
        guard clampedVolume > 0 else { return }

        let segments = announcement.segments
        guard !segments.isEmpty || !announcement.text.isEmpty else { return }

        let generation = playbackGeneration
        let primaryLanguage = announcement.speechLanguages.first
            ?? segments.compactMap(\.language).first

        playbackTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.playbackGeneration == generation {
                    self.pauseEngineIfIdle()
                    self.playbackTask = nil
                }
            }
            if !segments.isEmpty {
                await self.playSegments(
                    segments,
                    primaryLanguage: primaryLanguage,
                    volume: clampedVolume,
                    generation: generation
                )
            } else {
                await self.speakTextFallback(
                    announcement.text,
                    languageTag: announcement.voiceLanguage,
                    volume: clampedVolume,
                    rate: Self.fallbackSpeechRate,
                    postDelay: Self.fallbackPostUtteranceDelay,
                    generation: generation
                )
            }
        }
#endif
    }

    /// Immediately stops any ongoing pre-recorded PA audio, pause sleep, or
    /// system TTS utterance cleanly with zero lingering continuations.
    func stop() {
#if canImport(AVFoundation)
        playbackGeneration &+= 1
        playbackTask?.cancel()
        playbackTask = nil

        audioCallbackToken &+= 1
        playerNode?.stop()
        audioEngine?.pause()

        activeUtteranceID = nil
        if let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }

        resumePendingContinuations()
#endif
    }

#if canImport(AVFoundation)
    // MARK: - Sequential segment runner

    private func playSegments(
        _ segments: [CabSpeechSegment],
        primaryLanguage: CabSpeechLanguage?,
        volume: Float,
        generation: UInt64
    ) async {
        for segment in segments {
            guard !Task.isCancelled, playbackGeneration == generation else { return }
            switch segment {
            case .pause(let milliseconds):
                guard milliseconds > 0 else { continue }
                try? await Task.sleep(for: .milliseconds(milliseconds))

            case .phrase(let phrase):
                if let url = CabAnnouncerAudio.url(for: phrase),
                   await playAudioFile(at: url, volume: volume, generation: generation)
                {
                    continue
                }
                guard !Task.isCancelled, playbackGeneration == generation else { return }
                // Runtime safety fallback if a resource file is missing or unreadable.
                await speakTextFallback(
                    phrase.fallbackText,
                    languageTag: phrase.language.bcp47,
                    volume: volume,
                    rate: Self.inlineSpeechRate,
                    postDelay: Self.inlinePostUtteranceDelay,
                    generation: generation
                )

            case .stationName(let rawName, let spokenText, let language):
                if let resolvedURL = stationAudioResolver?(rawName, language),
                   FileManager.default.fileExists(atPath: resolvedURL.path),
                   await playAudioFile(at: resolvedURL, volume: volume, generation: generation)
                {
                    continue
                }
                guard !Task.isCancelled, playbackGeneration == generation else { return }
                let effectiveLanguage = CabVoiceSelection.effectiveSpeechLanguage(
                    for: language,
                    text: spokenText,
                    primaryLanguage: primaryLanguage
                )
                let textToSpeak = (effectiveLanguage == language)
                    ? spokenText
                    : effectiveLanguage.spokenName(rawName)
                await speakTextFallback(
                    textToSpeak,
                    languageTag: effectiveLanguage.bcp47,
                    volume: volume,
                    rate: Self.inlineSpeechRate,
                    postDelay: Self.inlinePostUtteranceDelay,
                    generation: generation
                )

            case .spokenText(let text, let language):
                let effectiveLanguage = CabVoiceSelection.effectiveSpeechLanguage(
                    for: language,
                    text: text,
                    primaryLanguage: primaryLanguage
                )
                await speakTextFallback(
                    text,
                    languageTag: effectiveLanguage.bcp47,
                    volume: volume,
                    rate: Self.inlineSpeechRate,
                    postDelay: Self.inlinePostUtteranceDelay,
                    generation: generation
                )
            }
        }
    }

    // MARK: - Shared PA AVAudioEngine bus (280 Hz HPF + 3.6 kHz LPF + 12% small-room reverb)

    private func ensurePAEngine() -> (engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat)? {
        if let audioEngine, let playerNode, let busFormat {
            return (audioEngine, playerNode, busFormat)
        }
        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: CabPAFilterSpec.busSampleRateHz,
            channels: 2
        ) else {
            return nil
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let eq = AVAudioUnitEQ(numberOfBands: 2)
        let reverb = AVAudioUnitReverb()

        // Band 0: 280 Hz high-pass removing low-end rumble and cabin mud.
        let highPass = eq.bands[0]
        highPass.filterType = .highPass
        highPass.frequency = CabPAFilterSpec.highPassHz
        highPass.bandwidth = CabPAFilterSpec.filterBandwidthOctaves
        highPass.bypass = false

        // Band 1: 3.6 kHz low-pass modelling ceiling PA transducer roll-off.
        let lowPass = eq.bands[1]
        lowPass.filterType = .lowPass
        lowPass.frequency = CabPAFilterSpec.lowPassHz
        lowPass.bandwidth = CabPAFilterSpec.filterBandwidthOctaves
        lowPass.bypass = false

        // Subtle small-room car-interior micro-reverb (12% wet).
        reverb.loadFactoryPreset(.smallRoom)
        reverb.wetDryMix = CabPAFilterSpec.reverbWetDryMixPercent

        engine.attach(player)
        engine.attach(eq)
        engine.attach(reverb)

        engine.connect(player, to: eq, format: format)
        engine.connect(eq, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
        engine.prepare()

        self.audioEngine = engine
        self.playerNode = player
        self.eqUnit = eq
        self.reverbUnit = reverb
        self.busFormat = format
        return (engine, player, format)
    }

    private func pauseEngineIfIdle() {
        guard activeAudioContinuation == nil else { return }
        playerNode?.stop()
        audioEngine?.pause()
    }

    private func resetAudioEngine() {
        playerNode?.stop()
        audioEngine?.stop()
        audioEngine = nil
        playerNode = nil
        eqUnit = nil
        reverbUnit = nil
        busFormat = nil
    }

    /// Decodes `url` into the shared stereo PA bus format and plays it to completion.
    /// Returns `false` if the file cannot be decoded or the audio engine cannot start,
    /// allowing the caller to fall back smoothly to system TTS.
    private func playAudioFile(
        at url: URL,
        volume: Float,
        generation: UInt64
    ) async -> Bool {
        guard !Task.isCancelled, playbackGeneration == generation else { return false }
        guard let bus = ensurePAEngine() else { return false }
        guard let buffer = Self.decodeBuffer(at: url, targetFormat: bus.format) else {
            return false
        }

        if !bus.engine.isRunning {
            do {
                try bus.engine.start()
            } catch {
                // Reset cached engine graph so a subsequent call after an audio
                // route change or interruption rebuilds cleanly.
                resetAudioEngine()
                return false
            }
        }
        guard !Task.isCancelled, playbackGeneration == generation else { return false }

        audioCallbackToken &+= 1
        let expectedToken = audioCallbackToken
        bus.player.stop()
        bus.player.volume = volume

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.activeAudioContinuation = continuation
            bus.player.scheduleBuffer(
                buffer,
                at: nil,
                options: [],
                completionCallbackType: .dataPlayedBack
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.completeAudioPlayback(token: expectedToken)
                }
            }
            if !bus.player.isPlaying {
                bus.player.play()
            }
        }
        return true
    }

    private func completeAudioPlayback(token: UInt64) {
        guard token == audioCallbackToken else { return }
        guard let continuation = activeAudioContinuation else { return }
        activeAudioContinuation = nil
        continuation.resume()
    }

    /// Reads an `.m4a` (or any `AVAudioFile`-supported format) and converts it
    /// to `targetFormat` (`48 kHz` stereo float32), duplicating mono channels to
    /// center-panned stereo so the PA bus never encounters format mismatches.
    private static func decodeBuffer(at url: URL, targetFormat: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let sourceLength = file.length
        guard sourceLength > 0, sourceLength <= Int64(UInt32.max) else { return nil }
        let frameCount = AVAudioFrameCount(sourceLength)
        let sourceFormat = file.processingFormat
        guard let sourceBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: frameCount) else {
            return nil
        }
        do {
            try file.read(into: sourceBuffer)
        } catch {
            return nil
        }
        guard sourceBuffer.frameLength > 0 else { return nil }

        if sourceFormat == targetFormat {
            return sourceBuffer
        }

        guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            return nil
        }
        if sourceFormat.channelCount == 1 && targetFormat.channelCount == 2 {
            converter.channelMap = [0, 0]
        }

        let ratio = targetFormat.sampleRate / sourceFormat.sampleRate
        let estimatedFrames = AVAudioFrameCount(ceil(Double(sourceBuffer.frameLength) * ratio)) + 512
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: estimatedFrames) else {
            return nil
        }

        var supplied = false
        var conversionError: NSError?
        let status = converter.convert(to: outputBuffer, error: &conversionError) { _, outStatus in
            if supplied {
                outStatus.pointee = .endOfStream
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return sourceBuffer
        }
        guard status != .error, conversionError == nil, outputBuffer.frameLength > 0 else {
            return nil
        }
        return outputBuffer
    }

    // MARK: - Ranked AVSpeechSynthesizer fallback

    private func ensureSynthesizer() -> AVSpeechSynthesizer {
        if let synthesizer {
            return synthesizer
        }
        let created = AVSpeechSynthesizer()
        let delegate = SynthesizerDelegate { [weak self] utteranceID in
            Task { @MainActor [weak self] in
                self?.completeSpeechPlayback(utteranceID: utteranceID)
            }
        }
        created.delegate = delegate
        self.synthesizer = created
        self.synthesizerDelegate = delegate
        return created
    }

    private func speakTextFallback(
        _ text: String,
        languageTag: String,
        volume: Float,
        rate: Float,
        postDelay: TimeInterval,
        generation: UInt64
    ) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !Task.isCancelled,
              playbackGeneration == generation,
              let voice = Self.rankedVoice(for: languageTag)
        else {
            return
        }

        let synth = ensureSynthesizer()
        if synth.isSpeaking || synth.isPaused {
            synth.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = voice
        utterance.volume = volume
        utterance.rate = rate
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = postDelay

        let utteranceID = ObjectIdentifier(utterance)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            self.activeUtteranceID = utteranceID
            self.activeSpeechContinuation = continuation
            synth.speak(utterance)
        }
    }

    private func completeSpeechPlayback(utteranceID: ObjectIdentifier) {
        guard utteranceID == activeUtteranceID else { return }
        activeUtteranceID = nil
        guard let continuation = activeSpeechContinuation else { return }
        activeSpeechContinuation = nil
        continuation.resume()
    }

    private func resumePendingContinuations() {
        if let audioContinuation = activeAudioContinuation {
            activeAudioContinuation = nil
            audioContinuation.resume()
        }
        if let speechContinuation = activeSpeechContinuation {
            activeSpeechContinuation = nil
            speechContinuation.resume()
        }
    }

    /// Resolves the highest-quality installed system voice for `languageTag`,
    /// strictly ranked `.premium` → `.enhanced` → `.default` via ``CabVoiceSelection``.
    private static func rankedVoice(for languageTag: String) -> AVSpeechSynthesisVoice? {
        let installed = AVSpeechSynthesisVoice.speechVoices()
        if !installed.isEmpty {
            let candidates = installed.map { voice in
                CabVoiceCandidate(
                    identifier: voice.identifier,
                    language: voice.language,
                    quality: candidateQuality(voice.quality),
                    isNovelty: voice.voiceTraits.contains(.isNoveltyVoice)
                )
            }
            if let best = CabVoiceSelection.bestVoice(for: languageTag, from: candidates) {
                if let matched = installed.first(where: { $0.identifier == best.identifier }) {
                    return matched
                }
                if let byIdentifier = AVSpeechSynthesisVoice(identifier: best.identifier) {
                    return byIdentifier
                }
            }
        }
        return AVSpeechSynthesisVoice(language: languageTag)
    }

    private static func candidateQuality(_ quality: AVSpeechSynthesisVoiceQuality) -> CabVoiceCandidate.Quality {
        switch quality {
        case .premium: return .premium
        case .enhanced: return .enhanced
        case .default: return .default
        @unknown default: return .default
        }
    }

    private final class SynthesizerDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        private let onUtteranceEnded: @Sendable (ObjectIdentifier) -> Void

        init(onUtteranceEnded: @escaping @Sendable (ObjectIdentifier) -> Void) {
            self.onUtteranceEnded = onUtteranceEnded
        }

        nonisolated func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didFinish utterance: AVSpeechUtterance
        ) {
            onUtteranceEnded(ObjectIdentifier(utterance))
        }

        nonisolated func speechSynthesizer(
            _ synthesizer: AVSpeechSynthesizer,
            didCancel utterance: AVSpeechUtterance
        ) {
            onUtteranceEnded(ObjectIdentifier(utterance))
        }
    }
#endif
}
