#if canImport(AVFoundation)
import AVFoundation
#endif
import Foundation
import GamePresentation
#if canImport(UIKit)
import UIKit
#endif

/// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`) + Decision 1228 (five-language PA
/// common audio library & splicing engine) + Decision 1237 (`CAB-VOICE-NO-ELOQUENCE`
/// & `REVIEW-L48 P3-1`) + Decision 1240 (PR-A0b real station audio library):
/// sequential cabin PA speaker for `RailwayGameApp`.
///
/// Architecture:
/// - Decodes bundled pre-recorded `.m4a` phrases and per-region real station
///   `.m4a` clips via ``CabStationAudioLibrary`` / ``stationAudioResolver`` off
///   `@MainActor` with a byte-bounded LRU PCM cache, then plays them through a
///   single shared `AVAudioEngine` + `AVAudioPlayerNode` PA bus:
///   `280 Hz` high-pass + `3.6 kHz` low-pass (`AVAudioUnitEQ`) + `12%` wet
///   `.smallRoom` micro-reverb (`AVAudioUnitReverb`).
/// - Falls back solely for unrecorded/custom station or line names (or missing
///   `.m4a` resources at runtime) to `AVSpeechSynthesizer` with natural-voice
///   ranking (excluding legacy `com.apple.eloquence.*` /
///   `com.apple.speech.synthesis.voice.*` and novelty voices, preferring
///   `.premium` → `.enhanced` → `.default` and female PA voices), tuned rate,
///   and tight splice cadence.
/// - Observes audio session interruptions, route changes, media services resets,
///   and engine configuration changes in read-only mode (never mutating audio
///   session category or active state, preserving `AudioSessionSourceTests`) to
///   safely reset `AVAudioEngine` without hanging continuations or silent stalls.
@MainActor
final class CabAnnouncerSpeaker {
    /// Default non-contextual adapter backed by ``CabStationAudioLibrary/shared``.
    nonisolated static let defaultStationAudioResolver: CabStationAudioResolver =
        CabStationAudioLibrary.shared.defaultResolver

    /// Default contextual adapter backed by ``CabStationAudioLibrary/shared``
    /// using the announcement's region, system ID, and coordinates.
    nonisolated private static let defaultContextualStationAudioResolver: CabContextualStationAudioResolver =
        CabStationAudioLibrary.shared.contextualResolver

    /// Extension hook for pre-recorded station-name `.m4a` clips (PR-A0b).
    /// Defaults to ``CabStationAudioLibrary/shared``. Assigning a custom closure
    /// or `nil` overrides the default contextual library resolver.
    var stationAudioResolver: CabStationAudioResolver? {
        didSet { usesDefaultContextualResolver = false }
    }

    private var usesDefaultContextualResolver: Bool

    /// Decision 2615: told when an announcement begins to speak and when it
    /// ends or is cut off, for the music to step back meanwhile.
    var onSpeakingChanged: ((Bool) -> Void)?

    private var isSpeaking = false {
        didSet { if isSpeaking != oldValue { onSpeakingChanged?(isSpeaking) } }
    }

#if canImport(AVFoundation)
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var eqUnit: AVAudioUnitEQ?
    private var reverbUnit: AVAudioUnitReverb?
    private var busFormat: AVAudioFormat?
    private var engineGeneration: UInt64 = 0

    private var synthesizer: AVSpeechSynthesizer?
    private var synthesizerDelegate: SynthesizerDelegate?

    private var playbackTask: Task<Void, Never>?
    private var playbackGeneration: UInt64 = 0

    private var audioCallbackToken: UInt64 = 0
    private var activeAudioContinuation: CheckedContinuation<Bool, Never>?

    private var activeUtteranceID: ObjectIdentifier?
    private var activeSpeechContinuation: CheckedContinuation<Void, Never>?

    private var decodedBuffers: [URL: CachedDecodedBuffer] = [:]
    private var decodedBufferOrder: [URL] = []
    private var decodedCacheBytes = 0

    private let sessionObservers = NotificationObserverBag()
    private let engineObservers = NotificationObserverBag()

    /// Hard ceiling (4 MB) for cached 48 kHz stereo float32 decoded PA clips.
    private static let maxDecodedCacheBytes = 4 * 1024 * 1024
    /// Clips larger than 1 MB stay uncached to keep memory pressure predictable.
    private static let maxSingleCachedClipBytes = 1 * 1024 * 1024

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

    convenience init() {
        self.init(
            stationAudioResolver: Self.defaultStationAudioResolver,
            usesDefaultContextualResolver: true
        )
    }

    convenience init(stationAudioResolver: CabStationAudioResolver?) {
        self.init(
            stationAudioResolver: stationAudioResolver,
            usesDefaultContextualResolver: false
        )
    }

    private init(
        stationAudioResolver: CabStationAudioResolver?,
        usesDefaultContextualResolver: Bool
    ) {
        self.stationAudioResolver = stationAudioResolver
        self.usesDefaultContextualResolver = usesDefaultContextualResolver
#if canImport(AVFoundation)
        installSystemObservers()
#endif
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
        let stationAudioContext = announcement.stationAudioContext

        isSpeaking = true
        playbackTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.playbackGeneration == generation {
                    self.pauseEngineIfIdle()
                    self.playbackTask = nil
                    self.isSpeaking = false
                }
            }
            if !segments.isEmpty {
                await self.playSegments(
                    segments,
                    primaryLanguage: primaryLanguage,
                    stationAudioContext: stationAudioContext,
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
        Self.onEngineQueue(audioEngine, playerNode) { engine, player in player.stop(); engine.pause() }

        activeUtteranceID = nil
        if let synthesizer, synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }

        resumePendingContinuations()
        isSpeaking = false
#endif
    }

#if canImport(AVFoundation)
    // MARK: - Read-only audio interruption, route change & memory observers

    private func installSystemObservers() {
#if !os(macOS)
        let interruptionToken = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard let raw, let type = AVAudioSession.InterruptionType(rawValue: raw), let self else { return }
            MainActor.assumeIsolated {
                self.handleAudioSessionInterruption(type)
            }
        }
        sessionObservers.add(interruptionToken)

        let routeChangeToken = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard let raw, let reason = AVAudioSession.RouteChangeReason(rawValue: raw), let self else { return }
            MainActor.assumeIsolated {
                self.handleAudioRouteChange(reason)
            }
        }
        sessionObservers.add(routeChangeToken)

        let mediaResetToken = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.handleMediaServicesReset()
            }
        }
        sessionObservers.add(mediaResetToken)
#endif
#if canImport(UIKit)
        let memoryWarningToken = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.clearDecodedBufferCache()
            }
        }
        sessionObservers.add(memoryWarningToken)
#endif
    }

#if !os(macOS)
    private func handleAudioSessionInterruption(_ type: AVAudioSession.InterruptionType) {
        switch type {
        case .began:
            stop()
            resetAudioEngine()
        case .ended:
            if let engine = audioEngine, activeAudioContinuation == nil, !engine.isRunning {
                resetAudioEngine()
            }
        @unknown default:
            break
        }
    }

    private func handleAudioRouteChange(_ reason: AVAudioSession.RouteChangeReason) {
        switch reason {
        case .newDeviceAvailable,
             .oldDeviceUnavailable,
             .override,
             .wakeFromSleep,
             .noSuitableRouteForCategory,
             .routeConfigurationChange:
            if playbackTask != nil || activeAudioContinuation != nil || activeSpeechContinuation != nil {
                stop()
            }
            if audioEngine != nil {
                resetAudioEngine()
            }
        case .categoryChange, .unknown:
            break
        @unknown default:
            break
        }
    }

    private func handleMediaServicesReset() {
        stop()
        resetAudioEngine()
        clearDecodedBufferCache()
        synthesizer = nil
        synthesizerDelegate = nil
    }
#endif

    private func handleEngineConfigurationChange(generation: UInt64) {
        guard generation == engineGeneration, audioEngine != nil else { return }
        if playbackTask != nil || activeAudioContinuation != nil {
            stop()
        }
        resetAudioEngine()
    }

    // MARK: - Sequential segment runner

    private func playSegments(
        _ segments: [CabSpeechSegment],
        primaryLanguage: CabSpeechLanguage?,
        stationAudioContext: CabStationAudioContext,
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
                if let resolvedURL = await resolveStationAudioURLOffMain(
                    rawName: rawName,
                    language: language,
                    context: stationAudioContext
                ),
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

    private func resolveStationAudioURLOffMain(
        rawName: String,
        language: CabSpeechLanguage,
        context: CabStationAudioContext
    ) async -> URL? {
        let work: (@Sendable () -> URL?)?
        if usesDefaultContextualResolver {
            work = {
                Self.defaultContextualStationAudioResolver(rawName, language, context)
            }
        } else if let customResolver = stationAudioResolver {
            work = {
                customResolver(rawName, language)
            }
        } else {
            work = nil
        }
        guard let work else { return nil }
        let resolveTask = Task.detached(priority: .userInitiated) {
            work()
        }
        return await withTaskCancellationHandler {
            await resolveTask.value
        } onCancel: {
            resolveTask.cancel()
        }
    }

    // MARK: - Shared PA AVAudioEngine bus (280 Hz HPF + 3.6 kHz LPF + 12% small-room reverb)

    private nonisolated static func makePABusFormat() -> AVAudioFormat? {
        AVAudioFormat(
            standardFormatWithSampleRate: CabPAFilterSpec.busSampleRateHz,
            channels: 2
        )
    }

    private func ensurePAEngine() -> (engine: AVAudioEngine, player: AVAudioPlayerNode, format: AVAudioFormat)? {
        if let audioEngine, let playerNode, let busFormat {
            return (audioEngine, playerNode, busFormat)
        }
        guard let format = Self.makePABusFormat() else {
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
        // Decision 1256: prepared and started on ``sessionQueue``
        // (``start(_:on:volume:finished:failed:)``), not here on the main thread.

        engineGeneration &+= 1
        let expectedEngineGeneration = engineGeneration
        engineObservers.removeAll()
        let configToken = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.handleEngineConfigurationChange(generation: expectedEngineGeneration)
            }
        }
        engineObservers.add(configToken)

        self.audioEngine = engine
        self.playerNode = player
        self.eqUnit = eq
        self.reverbUnit = reverb
        self.busFormat = format
        return (engine, player, format)
    }

    /// Decision 1256 (`[AVAudioSession Hang Risk]`): the PA engine is
    /// prepared, started, paused and stopped only on this serial queue.
    /// Starting it makes the audio session active, which waits for the
    /// system's audio server, as ``GameAudio``'s session does on its own
    /// queue (MENUSTALL); one queue keeps a pause sent first ahead of the
    /// next start.
    ///
    /// Decision 2615: so is its player node. `play()` on a node whose
    /// engine has stopped raises an Objective-C exception Swift cannot
    /// catch; with the check, the buffer and `play()` in one turn of this
    /// queue, no pause or stop of the game's own comes between them.
    private nonisolated static let sessionQueue = DispatchQueue(label: "RailwayGame.cabAnnouncerEngine", qos: .userInitiated)

    /// The engine and its player handed to ``sessionQueue``, touched only
    /// there.
    private struct BusHandle: @unchecked Sendable {
        let engine: AVAudioEngine
        let player: AVAudioPlayerNode
    }

    private nonisolated static func onEngineQueue(
        _ engine: AVAudioEngine?, _ player: AVAudioPlayerNode?, _ work: @escaping @Sendable (AVAudioEngine, AVAudioPlayerNode) -> Void
    ) {
        guard let engine, let player else { return }
        let bus = BusHandle(engine: engine, player: player)
        sessionQueue.async { work(bus.engine, bus.player) }
    }

    /// Starts the engine unless it runs, and plays `clip` from its
    /// beginning, all in one turn of ``sessionQueue``. One of the two is
    /// told: `finished` once the clip has sounded (or was stopped),
    /// `failed` when the engine does not run. After `failed` a `finished`
    /// can still come, for the buffer then thrown away.
    private nonisolated static func start(
        _ clip: DecodedAudioBuffer, on bus: BusHandle, volume: Float,
        finished: @escaping @Sendable () -> Void, failed: @escaping @Sendable () -> Void
    ) {
        sessionQueue.async {
            let engine = bus.engine, player = bus.player
            if !engine.isRunning {
                engine.prepare()
                guard (try? engine.start()) != nil else { return failed() }
            }
            guard player.engine === engine, engine.isRunning else { return failed() }
            player.stop()
            player.volume = volume
            player.scheduleBuffer(clip.buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { _ in finished() }
            // The system stops the engine on a thread of its own when the
            // route changes: looked at again at the last moment.
            guard engine.isRunning else { return failed() }
            player.play()
        }
    }

    private func pauseEngineIfIdle() {
        guard activeAudioContinuation == nil else { return }
        Self.onEngineQueue(audioEngine, playerNode) { engine, player in player.stop(); engine.pause() }
    }

    private func resetAudioEngine() {
        engineGeneration &+= 1
        engineObservers.removeAll()
        Self.onEngineQueue(audioEngine, playerNode) { engine, player in player.stop(); engine.stop() }
        audioEngine = nil
        playerNode = nil
        eqUnit = nil
        reverbUnit = nil
        busFormat = nil
    }

    // MARK: - Bounded LRU decoded PCM cache & off-main-thread decoding

    private func cachedBuffer(for url: URL) -> AVAudioPCMBuffer? {
        let key = url.standardizedFileURL
        guard let entry = decodedBuffers[key] else { return nil }
        if let index = decodedBufferOrder.firstIndex(of: key) {
            decodedBufferOrder.remove(at: index)
            decodedBufferOrder.append(key)
        }
        return entry.buffer
    }

    private func storeCachedBuffer(_ buffer: AVAudioPCMBuffer, for url: URL) {
        let bytes = Int(buffer.frameLength) * Int(buffer.format.channelCount) * MemoryLayout<Float>.size
        guard bytes > 0, bytes <= Self.maxSingleCachedClipBytes else { return }

        let key = url.standardizedFileURL
        if let existing = decodedBuffers.removeValue(forKey: key) {
            decodedCacheBytes -= existing.bytes
            if let index = decodedBufferOrder.firstIndex(of: key) {
                decodedBufferOrder.remove(at: index)
            }
        }

        while decodedCacheBytes + bytes > Self.maxDecodedCacheBytes, !decodedBufferOrder.isEmpty {
            let oldestKey = decodedBufferOrder.removeFirst()
            if let removed = decodedBuffers.removeValue(forKey: oldestKey) {
                decodedCacheBytes -= removed.bytes
            }
        }

        decodedBuffers[key] = CachedDecodedBuffer(buffer: buffer, bytes: bytes)
        decodedBufferOrder.append(key)
        decodedCacheBytes += bytes
    }

    private func clearDecodedBufferCache() {
        decodedBuffers.removeAll()
        decodedBufferOrder.removeAll()
        decodedCacheBytes = 0
    }

    /// Decodes `url` off `@MainActor` into the shared stereo PA bus format and
    /// plays it to completion. Returns `false` if cancelled, if the file cannot
    /// be decoded, or if the audio engine cannot start, allowing the caller to
    /// fall back smoothly to system TTS when not cancelled.
    private func playAudioFile(
        at url: URL,
        volume: Float,
        generation: UInt64
    ) async -> Bool {
        guard !Task.isCancelled, playbackGeneration == generation else { return false }

        let buffer: AVAudioPCMBuffer
        if let cached = cachedBuffer(for: url) {
            buffer = cached
        } else {
            let decodeTask = Task.detached(priority: .userInitiated) {
                Self.decodeBufferOffMain(at: url)
            }
            let decoded = await withTaskCancellationHandler {
                await decodeTask.value
            } onCancel: {
                decodeTask.cancel()
            }
            guard !Task.isCancelled, playbackGeneration == generation else { return false }
            guard let decoded else { return false }
            buffer = decoded.buffer
            storeCachedBuffer(buffer, for: url)
        }

        guard let bus = ensurePAEngine() else { return false }
        // Decision 1256: started on ``sessionQueue`` (starting the engine
        // makes the audio session active and waits for the audio server),
        // after any pause or stop already sent there. Decision 2615: played
        // there too; a ``stop()`` from here on is sent after it.
        let clip = DecodedAudioBuffer(buffer: buffer)
        let handle = BusHandle(engine: bus.engine, player: bus.player)
        let played = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            audioCallbackToken &+= 1
            let token = audioCallbackToken
            activeAudioContinuation = continuation
            Self.start(clip, on: handle, volume: volume) { [weak self] in
                Task { @MainActor [weak self] in self?.completeAudioPlayback(token: token) }
            } failed: { [weak self] in
                Task { @MainActor [weak self] in self?.failAudioPlayback(token: token) }
            }
        }
        return played && !Task.isCancelled && playbackGeneration == generation
    }

    /// The engine did not run: the graph is let go of, so that the next
    /// clip after a route change or an interruption builds a new one, and
    /// the late callback of a buffer already handed over is not heard.
    private func failAudioPlayback(token: UInt64) {
        guard token == audioCallbackToken, let continuation = activeAudioContinuation else { return }
        audioCallbackToken &+= 1
        activeAudioContinuation = nil
        resetAudioEngine()
        continuation.resume(returning: false)
    }

    private func completeAudioPlayback(token: UInt64) {
        guard token == audioCallbackToken else { return }
        guard let continuation = activeAudioContinuation else { return }
        activeAudioContinuation = nil
        continuation.resume(returning: true)
    }

    /// Reads an `.m4a` (or any `AVAudioFile`-supported format) off `@MainActor`
    /// and converts it to the shared `48 kHz` stereo float32 PA bus format,
    /// duplicating mono channels to center-panned stereo so the PA bus never
    /// encounters format mismatches.
    private nonisolated static func decodeBufferOffMain(at url: URL) -> DecodedAudioBuffer? {
        guard !Task.isCancelled, let targetFormat = makePABusFormat() else { return nil }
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
        guard !Task.isCancelled, sourceBuffer.frameLength > 0 else { return nil }

        if sourceFormat == targetFormat {
            return DecodedAudioBuffer(buffer: sourceBuffer)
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
        guard !Task.isCancelled, status != .error, conversionError == nil, outputBuffer.frameLength > 0 else {
            return nil
        }
        return DecodedAudioBuffer(buffer: outputBuffer)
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
            audioContinuation.resume(returning: false)
        }
        if let speechContinuation = activeSpeechContinuation {
            activeSpeechContinuation = nil
            speechContinuation.resume()
        }
    }

    /// Resolves the highest-quality installed natural system voice for `languageTag`,
    /// excluding legacy robotic (`com.apple.eloquence.*`, `com.apple.speech.synthesis.voice.*`)
    /// and novelty voices via ``CabVoiceSelection``. Falls back to
    /// `AVSpeechSynthesisVoice(language:)` when no natural standard voice matches.
    private static func rankedVoice(for languageTag: String) -> AVSpeechSynthesisVoice? {
        let installed = AVSpeechSynthesisVoice.speechVoices()
        if !installed.isEmpty {
            let candidates = installed.map { voice in
                CabVoiceCandidate(
                    identifier: voice.identifier,
                    language: voice.language,
                    quality: candidateQuality(voice.quality),
                    isNovelty: voice.voiceTraits.contains(.isNoveltyVoice),
                    gender: candidateGender(voice.gender),
                    name: voice.name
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

    private static func candidateGender(_ gender: AVSpeechSynthesisVoiceGender) -> CabVoiceCandidate.Gender {
        switch gender {
        case .female: return .female
        case .male: return .male
        case .unspecified: return .unspecified
        @unknown default: return .unspecified
        }
    }

    private struct CachedDecodedBuffer {
        let buffer: AVAudioPCMBuffer
        let bytes: Int
    }

    /// Transfer box for a freshly decoded, read-only `AVAudioPCMBuffer` handed
    /// from the detached decode task back to `@MainActor` with zero shared mutable state.
    private struct DecodedAudioBuffer: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer
    }

    /// Thread-safe holder for `NotificationCenter` observer tokens so teardown
    /// never requires accessing `@MainActor`-isolated state from `deinit`.
    private final class NotificationObserverBag: @unchecked Sendable {
        private let lock = NSLock()
        private var tokens: [NSObjectProtocol] = []

        func add(_ token: NSObjectProtocol) {
            lock.lock()
            tokens.append(token)
            lock.unlock()
        }

        func removeAll() {
            lock.lock()
            let current = tokens
            tokens.removeAll()
            lock.unlock()
            for token in current {
                NotificationCenter.default.removeObserver(token)
            }
        }

        deinit {
            removeAll()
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
