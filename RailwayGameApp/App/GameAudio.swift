import AVFoundation
import GameCore
import GamePresentation
import Observation
import os
import SwiftUI
import UIKit

/// Plays the game's music and sounds (`Resources/Audio/`, made by
/// `tools/audio/make_game_audio.py`): the soundtrack of the first promo
/// video, so the game sounds as the video does. Decision 219: an arrival
/// rings the station's chime (local, metro or tourist), or its motif at
/// high speed. The music plays while the
/// app is in the foreground; the sounds play for the session's cues
/// (``SoundCue``). The player turns either off in the game menu, and the
/// choice is kept on the device, never in a save. Decision 219, stage 2:
/// under the switches, three volumes (``SoundVolumes``): the music, the
/// station chimes and the other effects, also kept on the device.
///
/// The audio session is ambient: the game mixes with whatever else is
/// playing, and the ring/silent switch silences it.
@MainActor
@Observable
final class GameAudio {
    /// Whether the music plays.
    private(set) var musicOn: Bool
    /// Whether the sounds play.
    private(set) var soundsOn: Bool
    /// The player's three volumes (decision 219, stage 2).
    private(set) var volumes: SoundVolumes
    /// Decision 1088 (REF-MUSIC-MOOD-POOLS): automatic or manually locked mood mode.
    private(set) var moodMode: MusicMoodMode
    /// Decision 1088 (REF-MUSIC-MOOD-POOLS): currently active zone × period pool.
    private(set) var activeMoodPool: MusicMoodPool
    @ObservationIgnored private var moodTracker: MusicMoodTracker
    @ObservationIgnored private var moodDwellTask: Task<Void, Never>?
    /// Decision 219, stage 2: the factor on the music while a followed
    /// train runs into an interchange (``MusicDuck``), or a quiet night is
    /// skipped (decision 372); 1 otherwise.
    @ObservationIgnored private var musicDuck = 1.0
    /// Decision 343: the followed train's running sound the session last
    /// asked for (``RunningSound``), `nil` for none.
    @ObservationIgnored private var running: RunningSound?
    /// Its loops, made when first heard.
    @ObservationIgnored private var runningLoops: [RunningSound.Loop: AVAudioPlayer] = [:]
    /// Decision 2070: each running loop's copy with its recorded joints
    /// patched over (decision 1968), made off the main thread the first
    /// time the loop is heard; kept once begun, so it is made only once.
    @ObservationIgnored private var jointlessLoads: [RunningSound.Loop: Task<Void, Never>] = [:]
    /// The loop heard now, `nil` for none.
    @ObservationIgnored private var audibleLoop: RunningSound.Loop?
    /// Decision 664: the motor loops over the wheels, made when first
    /// heard, and the one heard now.
    @ObservationIgnored private var motorLoops: [MotorSound.Loop: AVAudioPlayer] = [:]
    @ObservationIgnored private var audibleMotor: MotorSound.Loop?
    /// Decision 1180: steel truss bridge low-frequency boom over the running loop.
    @ObservationIgnored private var bridgePlayer: AVAudioPlayer?
    @ObservationIgnored private var audibleBridge = false
    /// Decision 1968: the rail joints, the wind, the tunnel and the blasts
    /// of air of the followed train, made as it runs.
    @ObservationIgnored private let speedAcoustics = SpeedAcousticPlayer()
    /// Decision 346: the sound of the weather the session last asked for
    /// (``WeatherSound``), `nil` for a clear sky.
    @ObservationIgnored private var weather: WeatherSound?
    /// Decision 346 + 1243: the weather's loop key (`"<name>.<ext>"`), keyed by
    /// resource so steady cab rain (`rain-cab-light.m4a`) and storm cab rain
    /// (`rain-cab.caf`) stay distinct while preserving `WeatherSound.Loop`.
    @ObservationIgnored private var weatherLoops: [String: AVAudioPlayer] = [:]
    /// The weather's loop key heard now, `nil` for none.
    @ObservationIgnored private var audibleWeatherKey: String?
    /// The players of the thunder across rotating variants, two each so a
    /// clap can ring into the next.
    @ObservationIgnored private var thunderPlayers: [String: [AVAudioPlayer]] = [:]
    @ObservationIgnored private var thunderVariantIndex = 0
    /// Waits for each clap of thunder while a storm is heard.
    @ObservationIgnored private var thunderTask: Task<Void, Never>?
    /// Decision 437: the evening garbage truck's tune as the 3D map last
    /// asked for it (``Map3DGarbageTruck/Sound``), `nil` for none near.
    @ObservationIgnored private var garbageTruck: Map3DGarbageTruck.Sound?
    /// Its loop, made when first heard.
    @ObservationIgnored private var garbageTruckPlayer: AVAudioPlayer?
    /// Decision 831: Santa's sleigh's bells as the 3D map last asked for
    /// them (``SantaFlight/Sound``), `nil` for none near; and their loop.
    @ObservationIgnored private var sleighBells: SantaFlight.Sound?
    @ObservationIgnored private var sleighBellsPlayer: AVAudioPlayer?
    /// Decision 1180: station crowd murmur loop heard near platforms or when standing.
    @ObservationIgnored private var platformAmbience: PlatformAmbienceSound?
    @ObservationIgnored private var platformPlayer: AVAudioPlayer?
    /// Decision 1243 (PR-A1): 3D biome ambience beds, river-bridge water layer,
    /// and sparse natural accents (`18–45 s`).
    @ObservationIgnored private var biomeAmbience: BiomeAmbienceSound?
    @ObservationIgnored private var biomeBedPlayers: [BiomeAmbienceSound.Bed: AVAudioPlayer] = [:]
    @ObservationIgnored private var biomeAccentPlayers: [BiomeAmbienceSound.Accent: [AVAudioPlayer]] = [:]
    @ObservationIgnored private var biomeAccentTask: Task<Void, Never>?
    @ObservationIgnored private var lastBiomeAccent: BiomeAmbienceSound.Accent?
    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): native system TTS cabin announcer.
    @ObservationIgnored private let cabAnnouncer = CabAnnouncerSpeaker()
    /// Decision 1195 (`MELODY-WORKSHOP-SOUND-HUB`): chosen 1-bar cabin announcement chime.
    private(set) var cabChimeMode: CabChimeSelection
    /// Decision 1243 (PR-A3): device-side shared instrument timbre for player
    /// departure melodies and 1-bar cab chimes (`UserDefaults` only).
    private(set) var melodyTimbre: PlayerMelodySynth.Timbre
    /// Pending lead-in timer between the 1-bar cab chime and spoken TTS.
    @ObservationIgnored private var cabAnnouncementTask: Task<Void, Never>?
    @ObservationIgnored private var cabAnnouncementSerial = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var music: AVAudioPlayer?
    /// Decision 1088 (later): outgoing zone soundtrack player fading out
    /// during a 2.5-second crossfade to a new mood zone.
    @ObservationIgnored private var fadingOutMusic: AVAudioPlayer?
    @ObservationIgnored private var fadingOutMusicTask: Task<Void, Never>?
    /// Decision 815: what `music` plays (``MusicPlay``): from 1 December
    /// to 6 January the winter tune and the theme in turns, the theme
    /// looping otherwise.
    @ObservationIgnored private var musicPlay: MusicPlay?
    @ObservationIgnored private var musicTrack: GamePresentation.MusicTrack?
    /// Tells this object when a turn of the music has played to its end
    /// (made with the first player).
    @ObservationIgnored private var musicEnd: MusicEnd?
    /// Decision 815's later note (``MusicTurnChange``): the rest before
    /// the next turn of the music.
    @ObservationIgnored private var musicRest: Task<Void, Never>?
    /// Decision 379: the cues' players, played on a queue of their own.
    @ObservationIgnored private let cues: CuePlayers
    @ObservationIgnored private var lastPlayed: [SoundCue: ContinuousClock.Instant] = [:]
    /// Whether the app is active and the audio session set for it: only
    /// then is anything played (``setActive(_:)``).
    @ObservationIgnored private var isActive = false
    /// Whether the app is active, as the scene last said.
    @ObservationIgnored private var appIsActive = false
    /// Decision 2615: whether a call or another app has the sound now.
    @ObservationIgnored private var isInterrupted = false
    /// Decision 2615: how far a cabin announcement has the music down.
    @ObservationIgnored private var cabDuck = 1.0
    /// Half, -6 dB: the voice stands clear and the tune goes on under it.
    private static let cabAnnouncementDuck = 0.5
    /// Decision 184: the latest tap of the phone a cue asked for, which
    /// the app's scene gives (`sensoryFeedback`): a refusal, a warning or
    /// something put up.
    private(set) var haptic: HapticPulse?

    /// A tap of the phone, numbered so the same kind twice is two taps.
    struct HapticPulse: Equatable {
        let feedback: SensoryFeedback
        let serial: Int
    }
    /// Whether anything is played at all: not in UI tests (see `init`).
    @ObservationIgnored private let plays: Bool

    private enum Key {
        static let music = "audio.music"
        static let sounds = "audio.sounds"
    }

    /// `plays` false keeps the switches working and plays nothing: the UI
    /// tests' Simulator runs on a 3-core runner, and the music, on by
    /// default, looped through every test. On #211's run the audio I/O
    /// thread reported "skipping cycle due to overload" while XCTest's
    /// queries took 1 to 2 s each and a test timed out, though the app's
    /// main thread answered every one in time.
    init(defaults: UserDefaults = .standard, plays: Bool = true) {
        self.defaults = defaults
        self.plays = plays
        musicOn = defaults.object(forKey: Key.music) as? Bool ?? true
        soundsOn = defaults.object(forKey: Key.sounds) as? Bool ?? true
        volumes = SoundVolumes(stored: { defaults.object(forKey: $0) })
        let storedMood = MusicMoodMode(rawValue: defaults.string(forKey: MusicMoodMode.storageKey))
        let tracker = MusicMoodTracker(initialPool: .defaultPool, mode: storedMood)
        moodMode = storedMood
        moodTracker = tracker
        activeMoodPool = tracker.activePool
        cabChimeMode = CabChime.load(stored: { defaults.object(forKey: $0) })
        let storedTimbre = PlayerMelodySynth.Timbre.load(stored: { defaults.object(forKey: $0) })
        melodyTimbre = storedTimbre
        cues = CuePlayers(initialTimbre: storedTimbre)
        // A call, an alarm or another app can stop the music while the app
        // stays active (a call declined from its banner): pick it up again
        // when iOS says the interruption is over. The observer lives as
        // long as the app, as this object does.
        _ = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard let raw, let type = AVAudioSession.InterruptionType(rawValue: raw), let self else { return }
            // Delivered on the main queue.
            MainActor.assumeIsolated {
                switch type {
                case .began: self.interruptionBegan()
                case .ended: self.interruptionEnded()
                @unknown default: break
                }
            }
        }
        // Decision 2615: headphones in or out, a Bluetooth speaker gone: a
        // player the change stopped starts again.
        _ = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard let raw, let reason = AVAudioSession.RouteChangeReason(rawValue: raw), let self else { return }
            MainActor.assumeIsolated {
                self.routeChanged(reason)
            }
        }
        // Decision 2615: a restart of the audio server leaves every player
        // made before it silent for good.
        _ = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.mediaServicesWereReset()
            }
        }
        // Decision 2615: the music steps back while the cabin speaks.
        cabAnnouncer.onSpeakingChanged = { [weak self] speaking in
            self?.setCabAnnouncementDucking(speaking)
        }
        // Decision 1690: memory running short lets go of the cues' players
        // and the melody instruments' samples not sounding now, made again
        // when next played. On the cues' own queue, so nothing waits on the
        // main thread and a cue playing goes on.
        let players = cues
        _ = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            players.releaseMemory()
        }
    }

    /// Decision 2171: the copies still being made are of no use without it.
    deinit {
        jointlessLoads.values.forEach { $0.cancel() }
    }

    /// Decision 2615: a call or Siri has taken the sound. What waits to
    /// sound (the next turn of the music, thunder, a bird, a cabin
    /// announcement) is called off, and the loops stop where they are. Nothing
    /// is barred until the end: iOS does not always tell of it, and then the
    /// next change of a sound is what brings it back.
    private func interruptionBegan() {
        isInterrupted = true
        stopWaiting()
        stopFadingOutMusic()
        music?.pause()
        pauseLoops()
    }

    /// Calls off whatever waits to sound; ``updatePlayers()`` sets each
    /// going again that is still asked for.
    private func stopWaiting() {
        musicRest?.cancel()
        musicRest = nil
        thunderTask?.cancel()
        thunderTask = nil
        biomeAccentTask?.cancel()
        biomeAccentTask = nil
        stopCabAnnouncement()
    }

    /// The loops there are, heard or not.
    private var loops: [AVAudioPlayer] {
        var all = [bridgePlayer, garbageTruckPlayer, sleighBellsPlayer, platformPlayer].compactMap { $0 }
        all.append(contentsOf: runningLoops.values)
        all.append(contentsOf: motorLoops.values)
        all.append(contentsOf: weatherLoops.values)
        all.append(contentsOf: biomeBedPlayers.values)
        return all
    }

    /// Decision 2615: stops every loop now, without its fade: in the
    /// background there is no time left for one.
    private func pauseLoops() {
        for player in loops where player.isPlaying { player.pause() }
    }

    /// Decision 1256 (`[AVAudioSession Hang Risk]`): after an interruption
    /// the session is made active again on ``sessionQueue`` before the
    /// music resumes, so the player's `play()` does not make it active on
    /// the main thread itself. Decision 2615: the loops resume with it.
    private func interruptionEnded() {
        isInterrupted = false
        guard plays, isActive else {
            updatePlayers()
            return
        }
        Self.sessionQueue.async {
            _ = try? AVAudioSession.sharedInstance().setActive(true)
            Task { @MainActor in self.updatePlayers() }
        }
    }

    private func routeChanged(_ reason: AVAudioSession.RouteChangeReason) {
        switch reason {
        case .newDeviceAvailable, .oldDeviceUnavailable, .override, .wakeFromSleep, .noSuitableRouteForCategory, .routeConfigurationChange:
            // A call changes the route too; its end brings the sound back.
            if plays, isActive, !isInterrupted { interruptionEnded() }
        case .categoryChange, .unknown:
            // The game's own setting of the session.
            break
        @unknown default:
            break
        }
    }

    /// Decision 2615: the audio server started again. The players made
    /// before are let go of, the session is set anew, and each sound still
    /// asked for gets a new player.
    private func mediaServicesWereReset() {
        isInterrupted = false
        stopWaiting()
        discardPlayers()
        cues.discardPlayers()
        isActive = false
        guard plays, appIsActive else { return }
        setSession()
    }

    private func discardPlayers() {
        fadingOutMusicTask?.cancel()
        fadingOutMusicTask = nil
        fadingOutMusic = nil
        music?.delegate = nil
        music = nil
        musicTrack = nil
        jointlessLoads.values.forEach { $0.cancel() }
        jointlessLoads.removeAll()
        runningLoops.removeAll()
        motorLoops.removeAll()
        bridgePlayer = nil
        weatherLoops.removeAll()
        thunderPlayers.removeAll()
        garbageTruckPlayer = nil
        sleighBellsPlayer = nil
        platformPlayer = nil
        biomeBedPlayers.removeAll()
        biomeAccentPlayers.removeAll()
    }

    func setMusicOn(_ on: Bool) {
        musicOn = on
        defaults.set(on, forKey: Key.music)
        updateMusic()
    }

    func setSoundsOn(_ on: Bool) {
        soundsOn = on
        defaults.set(on, forKey: Key.sounds)
        if !on {
            stopCabAnnouncement()
        }
        updateRunning()
        updateWeather()
        updateGarbageTruck()
        updateSleighBells()
        updatePlatformAmbience()
        updateBiomeAmbience()
    }

    /// Sets one of the three volumes (decision 219, stage 2); the music
    /// follows at once, a sound from its next play.
    func setVolume(_ level: Double, of category: SoundCategory) {
        volumes.setLevel(level, of: category)
        defaults.set(volumes.level(of: category), forKey: SoundVolumes.key(for: category))
        if category == .music {
            music?.volume = musicLevel
        }
        if category == .effects {
            if volumes.level(of: .effects) <= 0 {
                stopCabAnnouncement()
            }
            updateRunning()
            updateWeather()
            updateGarbageTruck()
            updateSleighBells()
            updatePlatformAmbience()
            updateBiomeAmbience()
        }
    }

    /// Plays the followed train's running sound (decision 343), or stops
    /// it with `nil`: the loop fades in, follows the train's speed, and
    /// fades out when it stops or is no longer followed.
    func setRunning(_ sound: RunningSound?) {
        guard sound != running else { return }
        running = sound
        updateRunning()
    }

    /// Plays the sound of the weather the map shows (decision 346), or
    /// stops it with `nil`: the rain fades in and out with the day's
    /// weather, and in a storm thunder follows each flash of lightning.
    func setWeather(_ sound: WeatherSound?) {
        guard sound != weather else { return }
        weather = sound
        updateWeather()
        updateSpeedAcoustics()
    }

    /// Plays the evening garbage truck's tune as heard from the 3D map's
    /// camera (decision 437), or fades it out with `nil`: one loop, its
    /// volume and side following the truck.
    func setGarbageTruck(_ sound: Map3DGarbageTruck.Sound?) {
        guard sound != garbageTruck else { return }
        garbageTruck = sound
        updateGarbageTruck()
    }

    /// Plays Santa's sleigh's bells as heard from the 3D map's camera
    /// (decision 831), or fades them out with `nil`.
    func setSleighBells(_ sound: SantaFlight.Sound?) {
        guard sound != sleighBells else { return }
        sleighBells = sound
        updateSleighBells()
    }

    /// Decision 1180: starts, moves or silences the station platform crowd murmur.
    func setPlatformAmbience(_ sound: PlatformAmbienceSound?) {
        guard sound != platformAmbience else { return }
        platformAmbience = sound
        updatePlatformAmbience()
    }

    /// Decision 1243 (PR-A1): starts, crossfades or silences the 3D biome ambience layers.
    func setBiomeAmbience(_ sound: BiomeAmbienceSound?) {
        guard sound != biomeAmbience else { return }
        biomeAmbience = sound
        updateBiomeAmbience()
    }

    /// Decision 1195: updates and persists the player's 1-bar cabin announcement chime.
    func setCabChimeMode(_ selection: CabChimeSelection) {
        let valid: CabChimeSelection
        if case .custom(let notes, _) = selection, !CabChime.isValid(notes) {
            valid = .automatic
        } else {
            valid = selection
        }
        cabChimeMode = valid
        CabChime.save(valid, to: defaults)
    }

    /// Decision 1243 (PR-A3): updates and persists the player's synthesized melody timbre.
    func setMelodyTimbre(_ timbre: PlayerMelodySynth.Timbre) {
        guard timbre != melodyTimbre else { return }
        melodyTimbre = timbre
        PlayerMelodySynth.Timbre.save(timbre, to: defaults)
        cues.setTimbre(timbre)
    }

    /// Stops any in-flight cab chime, pending TTS lead-in, and active speech together.
    private func stopCabAnnouncement() {
        cabAnnouncementTask?.cancel()
        cabAnnouncementTask = nil
        cabAnnouncementSerial &+= 1
        cues.stopCabChime()
        cabAnnouncer.stop()
    }

    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`) + 1195 (`MELODY-WORKSHOP-SOUND-HUB`):
    /// lightly rings the selected 1-bar cab chime then speaks the cabin announcement
    /// via native iOS TTS when active and unmuted, or dual-stops immediately on `nil`.
    func handleCabAnnouncement(_ announcement: CabAnnouncement?) {
        stopCabAnnouncement()
        guard let announcement, plays, isActive, soundsOn else { return }
        let level = volumes.volume(Self.cabAnnouncementVolume, for: .effects)
        guard level > 0 else { return }
        guard let chimeNotes = cabChimeMode.notes(for: announcement.key.phase, isTerminus: announcement.isTerminus) else {
            cabAnnouncer.speak(announcement, volume: level)
            return
        }
        let chimeLevel = volumes.volume(Self.cabChimeVolume, for: .effects)
        guard chimeLevel > 0 else {
            cabAnnouncer.speak(announcement, volume: level)
            return
        }
        cues.play(.cabChime(chimeNotes), volume: chimeLevel)
        let expectedSerial = cabAnnouncementSerial
        cabAnnouncementTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(CabChime.speechLeadInSeconds))
            guard let self,
                  !Task.isCancelled,
                  self.cabAnnouncementSerial == expectedSerial,
                  self.plays,
                  self.isActive,
                  self.soundsOn else { return }
            let currentLevel = self.volumes.volume(Self.cabAnnouncementVolume, for: .effects)
            guard currentLevel > 0 else { return }
            self.cabAnnouncer.speak(announcement, volume: currentLevel)
        }
    }

    /// Takes the music down by `gain` (``MusicDuck``), or brings it back
    /// with 1: the follow duck's steps over half a second, the quiet
    /// night's larger move more slowly (decision 372,
    /// ``MusicDuck/fadeSeconds(from:to:)``).
    func duckMusic(_ gain: Double) {
        guard gain != musicDuck else { return }
        let fade = MusicDuck.fadeSeconds(from: musicDuck, to: gain)
        musicDuck = gain
        music?.setVolume(musicLevel, fadeDuration: fade)
    }

    /// Decision 2615: takes the music down by half (-6 dB) while a cabin
    /// announcement speaks, and brings it back when it ends or is cut off,
    /// whatever else has the music down (``duckMusic(_:)``).
    func setCabAnnouncementDucking(_ speaking: Bool) {
        let gain = speaking ? Self.cabAnnouncementDuck : 1
        guard gain != cabDuck else { return }
        cabDuck = gain
        // Quickly out of the voice's way, back more gently.
        music?.setVolume(musicLevel, fadeDuration: speaking ? 0.3 : 0.8)
    }

    /// Decision 1088 (REF-MUSIC-MOOD-POOLS): switches between automatic
    /// scenery/time tracking and a player-locked mood pool, persisted on device.
    func setMoodMode(_ mode: MusicMoodMode) {
        guard mode != moodMode else { return }
        moodMode = mode
        defaults.set(mode.rawValue, forKey: MusicMoodMode.storageKey)
        moodDwellTask?.cancel()
        moodDwellTask = nil
        let now = ProcessInfo.processInfo.systemUptime
        if moodTracker.setMode(mode, at: now) {
            activeMoodPool = moodTracker.activePool
            applyMoodPool(crossfade: MusicMoodPool.crossfadeSeconds)
        }
    }

    /// Decision 1088 (REF-MUSIC-MOOD-POOLS): feeds the scene's target mood pool
    /// into the hysteresis tracker, scheduling a dwell commit if the camera
    /// settles in a new zone.
    func updateMoodTarget(_ target: MusicMoodPool, at timestamp: Double) {
        if moodTracker.update(target: target, at: timestamp) {
            moodDwellTask?.cancel()
            moodDwellTask = nil
            activeMoodPool = moodTracker.activePool
            applyMoodPool(crossfade: MusicMoodPool.crossfadeSeconds)
            return
        }
        guard let wait = moodTracker.pendingDwellRemaining(at: timestamp),
              let pending = moodTracker.pendingTarget else {
            moodDwellTask?.cancel()
            moodDwellTask = nil
            return
        }
        moodDwellTask?.cancel()
        moodDwellTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait + 0.05))
            guard !Task.isCancelled, let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if self.moodTracker.update(target: pending, at: now) {
                self.activeMoodPool = self.moodTracker.activePool
                self.applyMoodPool(crossfade: MusicMoodPool.crossfadeSeconds)
            }
        }
    }

    /// What the music plays at: its own volume, the player's, the duck and the
    /// active mood pool's period balance.
    private var musicLevel: Float {
        volumes.volume(Self.musicVolume, for: .music) * Float(musicDuck * cabDuck) * activeMoodPool.profile.volumeScale
    }

    /// Follows the app in and out of the foreground: the music plays only
    /// while it is active, and resumes where it stopped.
    ///
    /// MENUSTALL: the audio session is set off the main thread. Setting
    /// its category and making it active wait for the system's audio
    /// server; on CI's Simulator that held the main thread 3.2 s each time
    /// the app became active (run 41409109160). Nothing plays until it is
    /// set: the default session (solo ambient) would stop the player's own
    /// music, which the ambient one mixes with.
    func setActive(_ active: Bool) {
        guard active != appIsActive else { return }
        appIsActive = active
        guard active else {
            // The next time the app is active sets the session again.
            // A sound the player asked for stops with the app.
            cues.stopPreviews()
            stopCabAnnouncement()
            isActive = false
            isInterrupted = false
            // Decision 2615: now, not at the end of a fade the app may not
            // be there for.
            pauseLoops()
            updatePlayers()
            return
        }
        // With nothing to play (the UI tests) no session is needed.
        guard plays else {
            isActive = true
            updatePlayers()
            return
        }
        setSession()
    }

    /// Sets the audio session on ``sessionQueue``, then plays.
    private func setSession() {
        Self.sessionQueue.async {
            let session = AVAudioSession.sharedInstance()
            _ = try? session.setCategory(.ambient)
            _ = try? session.setActive(true)
            Task { @MainActor in self.sessionIsSet() }
        }
    }

    /// The queue the audio session is set on.
    private static let sessionQueue = DispatchQueue(label: "RailwayGame.audioSession", qos: .userInitiated)

    /// The session is set: play, unless the app has left the foreground
    /// since.
    private func sessionIsSet() {
        guard appIsActive, !isActive else { return }
        isActive = true
        updatePlayers()
    }

    private func updatePlayers() {
        updateMusic()
        updateRunning()
        updateWeather()
        updateGarbageTruck()
        updateSleighBells()
        updatePlatformAmbience()
        updateBiomeAmbience()
    }

    /// Plays the sound for `cue`, unless sounds are off, the app is not
    /// active, or the same sound played too recently: at high speed many
    /// trains arrive within a second, and one chime stands for them. The
    /// trains the player is not looking at ring quieter and at most every
    /// few seconds, so a busy network does not ring all the time.
    ///
    /// Decision 184: a refusal, a warning and something put up also tap
    /// the phone (the system's haptics setting decides whether it does),
    /// with the sounds off too.
    func play(_ cue: SoundCue) {
        guard plays, isActive else { return }
        let now = ContinuousClock.now
        // Decision 219: the chimes of all stations share their spacing.
        let spaced = Self.spacingKey(of: cue)
        if let last = lastPlayed[spaced], now - last < Self.spacing(of: cue) { return }
        if let feedback = Self.feedback(for: cue) {
            haptic = HapticPulse(feedback: feedback, serial: (haptic?.serial ?? 0) &+ 1)
        }
        // Decision 219, stage 2: a volume at nothing plays nothing.
        let volume = volumes.volume(Self.baseVolume(of: cue), for: cue.category)
        guard soundsOn, volume > 0 else {
            lastPlayed[spaced] = now
            return
        }
        lastPlayed[spaced] = now
        if case .arrival(true, _, _) = cue {
            // The others' chime would only echo it.
            lastPlayed[.arrival(watched: false)] = now
        }
        guard case .passingTrain = cue else {
            strikeSpeedAcoustics(for: cue)
            cues.play(cue, volume: volume)
            return
        }
        // Decision 1968: as hard as the two trains met.
        let blast = TrainPassingRelay.take()?.meeting(inTunnel: runsInTunnel)
        if let blast { speedAcoustics.strike(.blast(blast), volume: speedAcousticsVolume) }
        cues.play(cue, volume: volume * Float(blast?.cueGain ?? 1), passing: blast)
    }

    /// Decision 883 (later): plays the sound for `cue` because the player asked
    /// to hear it (a station's bell or melody tried from its panel, the
    /// workshop's play button): with the sounds switched off too, however
    /// lately the same one played, and never quieter than
    /// ``previewLevel`` of its own volume, so a press always answers. The
    /// arrivals and departures that follow keep their spacing from it.
    ///
    /// Decision 883 (later, the third note): it plays in the game's own
    /// session, as every other sound, so it follows the phone's silent
    /// switch. The second note switched the session to playback for as
    /// long as it lasted and back after, pausing the game's other
    /// sounds meanwhile; on 0.6.0 (157) the owner's iPhone recorded the
    /// main thread standing still 4.7 to 8.5 s at those previews
    /// (2026-12-01), which a player took for a crash. Nothing here
    /// touches the session.
    func preview(_ cue: SoundCue) {
        guard plays, isActive else { return }
        lastPlayed[Self.spacingKey(of: cue)] = .now
        let level = max(Float(volumes.level(of: cue.category)), Self.previewLevel)
        cues.play(cue, volume: Self.baseVolume(of: cue) * level, again: true)
    }

    /// The least share of a sound's own volume a preview plays at
    /// (decision 883, later), for a player whose slider is at or near nothing.
    private static let previewLevel: Float = 0.5

    /// Decision 815: the tune is chosen by the device's date each time
    /// the music starts, a turn ends or the app comes back to the
    /// foreground, so the winter tune begins on 1 December and gives way
    /// on 7 January; in between it and the theme take turns.
    /// Decision 1088: checks bundled real-instrument mood tracks (`.caf` /
    /// `.m4a`) whenever playing a theme slot (year-round or alternating with
    /// the winter tune during 1 Dec–6 Jan), crossfading smoothly over
    /// `crossfade` seconds when switching zones, and applies the active
    /// ``MusicMoodPool`` volume and subtle tempo balance.
    private func updateMusic(crossfade: Double = 0) {
        musicRest?.cancel()
        musicRest = nil
        if plays && musicOn && isActive {
            let play = MusicTune.play(at: Date(), continuing: musicPlay)
            let track = resolvedMusicTrack(for: play)
            let loopsSeamlessly = play.loopsSeamlessly(playing: track)
            let needsNewPlayer = music == nil || musicTrack != track
            if needsNewPlayer {
                let outgoing = music
                let useCrossfade = crossfade > 0 && outgoing?.isPlaying == true
                if useCrossfade, let outgoing {
                    stopFadingOutMusic()
                    outgoing.delegate = nil
                    fadingOutMusic = outgoing
                    outgoing.setVolume(0, fadeDuration: crossfade)
                    fadingOutMusicTask = Task { @MainActor [weak self, weak outgoing] in
                        try? await Task.sleep(for: .seconds(crossfade + 0.1))
                        guard !Task.isCancelled, let self, let outgoing,
                              self.fadingOutMusic === outgoing else { return }
                        outgoing.stop()
                        self.fadingOutMusic = nil
                        self.fadingOutMusicTask = nil
                    }
                } else {
                    stopFadingOutMusic()
                    outgoing?.stop()
                }
                let startVolume: Float = useCrossfade ? 0 : musicLevel
                let incoming = Self.player(named: track.name, extension: track.fileExtension, volume: startVolume, rate: true)
                music = incoming
                musicTrack = track
                if musicEnd == nil {
                    musicEnd = MusicEnd { [weak self] player in self?.musicEnded(player) }
                }
                incoming?.delegate = musicEnd
                incoming?.rate = musicRate(for: play, track: track)
                incoming?.numberOfLoops = loopsSeamlessly ? -1 : 0
                musicPlay = play
                incoming?.play()
                if useCrossfade {
                    incoming?.setVolume(musicLevel, fadeDuration: crossfade)
                }
            } else {
                music?.rate = musicRate(for: play, track: track)
                music?.numberOfLoops = loopsSeamlessly ? -1 : 0
                musicPlay = play
                music?.play()
            }
        } else {
            stopFadingOutMusic()
            music?.pause()
        }
    }

    private func stopFadingOutMusic() {
        fadingOutMusicTask?.cancel()
        fadingOutMusicTask = nil
        fadingOutMusic?.stop()
        fadingOutMusic = nil
    }

    /// Decision 1088 & 1775: checks whether a bespoke real-instrument pool or
    /// zone track is bundled for any theme turn (both year-round and
    /// alternating with the winter tune during 1 Dec–6 Jan); falls back
    /// cleanly to ``MusicPlay/track``.
    private func resolvedMusicTrack(for play: MusicPlay) -> GamePresentation.MusicTrack {
        guard play.tune == .theme else { return play.track }
        for candidate in activeMoodPool.bundledTracks {
            if Bundle.main.url(forResource: candidate.name, withExtension: candidate.fileExtension) != nil {
                return candidate
            }
        }
        return play.track
    }

    /// The rate `track` plays at: the pool's slight tempo balance only
    /// for the shared theme recording. A zone's own track is already
    /// written for its place and plays at its own speed; slowing it
    /// stretched its harp and piano and made dusk and night sound heavier
    /// on a phone (decision 1088, later).
    private func musicRate(for play: MusicPlay, track: GamePresentation.MusicTrack) -> Float {
        play.tune == .theme && track == play.track ? activeMoodPool.profile.tempoRate : 1.0
    }

    /// Smoothly transitions the main soundtrack to ``activeMoodPool``,
    /// crossfading over `crossfade` seconds when switching between bundled
    /// zone recordings.
    private func applyMoodPool(crossfade: Double) {
        guard plays && musicOn && isActive else { return }
        if let play = musicPlay {
            let track = resolvedMusicTrack(for: play)
            if let musicTrack, musicTrack != track {
                updateMusic(crossfade: crossfade)
                return
            }
            music?.rate = musicRate(for: play, track: track)
        }
        music?.setVolume(musicLevel, fadeDuration: crossfade)
    }

    /// A turn of the music has played to its end: after a rest, the next
    /// one starts.
    private func musicEnded(_ player: ObjectIdentifier) {
        guard let music, ObjectIdentifier(music) == player, let finished = musicPlay?.tune else { return }
        self.music = nil
        musicPlay = MusicTune.play(after: finished, at: Date())
        // A turn rings out at its end; a short rest, then the next
        // (``MusicTurnChange``).
        musicRest?.cancel()
        musicRest = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(MusicTurnChange.rest))
            guard !Task.isCancelled, let self else { return }
            self.updateMusic()
        }
    }

    /// Starts, moves or fades out the running loops (decision 343): the
    /// one the train calls for at its volume and rate, fading over half a
    /// second as the music's duck does; the other, and both when sounds
    /// are off or the app is not active, faded to nothing and then paused.
    private func updateRunning() {
        let level = running.map { volumes.volume(Self.runningVolume * Float($0.volume), for: .effects) } ?? 0
        let playing = plays && soundsOn && isActive && level > 0 ? running?.loop : nil
        audibleLoop = playing
        let wheels = running?.acoustics.map {
            Float(SpeedAcousticEngine.structureProfile(surface: $0.surface, speedKMH: Double($0.speedKMH)).wheels)
        } ?? 1
        for loop in RunningSound.Loop.allCases {
            if loop == playing, let running {
                guard let player = runningLoops[loop] ?? loadRunning(loop) else { continue }
                player.rate = Float(running.rate)
                if !player.isPlaying {
                    player.volume = 0
                    player.play()
                }
                // Decision 1968: louder in a tunnel, smoother on a viaduct.
                player.setVolume(min(level * wheels, 1), fadeDuration: 0.5)
            } else if let player = runningLoops[loop], player.isPlaying {
                player.setVolume(0, fadeDuration: 0.5)
                // Paused once faded, unless it was asked for again since.
                Task { @MainActor [weak self, weak player] in
                    try? await Task.sleep(for: .milliseconds(600))
                    guard let self, let player, self.audibleLoop != loop else { return }
                    player.pause()
                }
            }
        }
        // Decision 664: the motors over the wheels, the same way: a change
        // of loop as the speed passes between two cross-fades them.
        let motor = running?.motor
        // Decision 1968: as its class of train sings.
        let singing = running?.acoustics?.motors
        let motorLevel = motor.map { volumes.volume(Self.runningVolume * Float($0.volume * (singing?.gain ?? 1)), for: .effects) } ?? 0
        let motorPlaying = plays && soundsOn && isActive && motorLevel > 0 ? motor?.loop : nil
        audibleMotor = motorPlaying
        for loop in MotorSound.Loop.allCases {
            if loop == motorPlaying, let motor {
                guard let player = motorLoops[loop] ?? loadMotor(loop) else { continue }
                player.rate = Float(min(max(motor.rate * (singing?.pitch ?? 1), 0.5), 2))
                if !player.isPlaying {
                    player.volume = 0
                    player.play()
                }
                player.setVolume(motorLevel, fadeDuration: 0.5)
            } else if let player = motorLoops[loop], player.isPlaying {
                player.setVolume(0, fadeDuration: 0.5)
                Task { @MainActor [weak self, weak player] in
                    try? await Task.sleep(for: .milliseconds(600))
                    guard let self, let player, self.audibleMotor != loop else { return }
                    player.pause()
                }
            }
        }
        // Decision 1180: bridge low-frequency rumble layered beneath running wheels.
        let bridge = running?.bridge
        let bridgeLevel = bridge.map { volumes.volume(Self.bridgeVolume * Float($0.volume), for: .effects) } ?? 0
        let bridgePlaying = plays && soundsOn && isActive && bridgeLevel > 0
        audibleBridge = bridgePlaying
        if bridgePlaying, let bridge {
            if bridgePlayer == nil {
                let file = RunningSound.Bridge.resource
                bridgePlayer = Self.player(named: file.name, extension: file.extension, volume: 0, rate: true)
                bridgePlayer?.numberOfLoops = -1
            }
            if let player = bridgePlayer {
                player.rate = Float(bridge.rate)
                if !player.isPlaying {
                    player.volume = 0
                    player.play()
                }
                player.setVolume(bridgeLevel, fadeDuration: 0.5)
            }
        } else if let player = bridgePlayer, player.isPlaying {
            player.setVolume(0, fadeDuration: 0.5)
            Task { @MainActor [weak self, weak player] in
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, let player, !self.audibleBridge else { return }
                player.pause()
            }
        }
        updateSpeedAcoustics()
    }

    /// Decision 1968: the joints, the wind and the structure under the
    /// followed train as it runs now, or nothing with the sounds off, the
    /// app away or no train heard.
    private func updateSpeedAcoustics() {
        guard plays, soundsOn, isActive, speedAcousticsVolume > 0 else {
            speedAcoustics.silence()
            return
        }
        // Standing, there is nothing to make: the engine rests.
        guard let acoustics = running?.acoustics, acoustics.speedKMH > 0 else {
            speedAcoustics.play(nil)
            return
        }
        let hazard = weather.map { $0.thunders ? 1 : 0.4 } ?? 0
        speedAcoustics.play(SpeedAcousticMix(
            acoustics, weatherHazard: hazard, volume: Double(speedAcousticsVolume)
        ))
    }

    /// Decision 1968: what a cue adds to the synthesizer: the air as a
    /// fast train runs into a tunnel, a dull blow at a turnout.
    private func strikeSpeedAcoustics(for cue: SoundCue) {
        guard let acoustics = running?.acoustics else { return }
        switch cue {
        case .tunnelEntry:
            let pulse = SpeedAcousticEngine.tunnelEntryPulse(
                surface: acoustics.surface == .undergroundMetro ? .undergroundMetro : .longTunnel,
                speedKMH: Double(acoustics.speedKMH), inCab: acoustics.inCab
            )
            guard pulse > 0 else { return }
            speedAcoustics.strike(.portal(pulse), volume: speedAcousticsVolume)
        case .turnoutCross:
            speedAcoustics.strike(.gap, volume: speedAcousticsVolume)
        default:
            break
        }
    }

    private var runsInTunnel: Bool {
        running?.acoustics.map { !$0.surface.isOpenAir } ?? false
    }

    private var speedAcousticsVolume: Float { volumes.volume(Self.speedAcousticVolume, for: .effects) }
    /// The synthesizer's own volume, before the player's: under the
    /// running loops.
    private static let speedAcousticVolume: Float = 0.35

    /// Starts, moves or fades out the weather's loops (decision 346) as
    /// ``updateRunning()`` does the running loops, over a second and a
    /// half, as a shower comes and goes; and waits for each clap of
    /// thunder while a storm is heard.
    private func updateWeather() {
        let level = weather.map { volumes.volume(Self.weatherVolume * Float($0.volume), for: .effects) } ?? 0
        let activeFile = plays && soundsOn && isActive && level > 0 ? weather?.resource : nil
        let playingKey = activeFile.map(Self.resourceKey)
        audibleWeatherKey = playingKey
        if let activeFile, let playingKey {
            if let player = weatherLoops[playingKey] ?? loadWeather(activeFile, key: playingKey) {
                if !player.isPlaying {
                    player.volume = 0
                    player.play()
                }
                player.setVolume(level, fadeDuration: 1.5)
            }
        }
        for (key, player) in weatherLoops where key != playingKey && player.isPlaying {
            player.setVolume(0, fadeDuration: 1.5)
            Task { @MainActor [weak self, weak player] in
                try? await Task.sleep(for: .milliseconds(1600))
                guard let self, let player, self.audibleWeatherKey != key else { return }
                player.pause()
            }
        }
        if playingKey != nil, weather?.thunders == true {
            guard thunderTask == nil else { return }
            thunderTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    // The clock the map's lightning flashes by.
                    let now = Date().timeIntervalSinceReferenceDate
                    let clap = WeatherSound.thunder(after: now)
                    try? await Task.sleep(for: .seconds(clap.time - now))
                    guard !Task.isCancelled, let self else { return }
                    self.playThunder(clap)
                }
            }
        } else {
            thunderTask?.cancel()
            thunderTask = nil
        }
    }

    /// Starts, moves or fades out the garbage truck's tune (decision 437)
    /// as ``updateRunning()`` does a running loop, over half a second;
    /// paused once faded out, so it starts again from where it stopped.
    private func updateGarbageTruck() {
        let level = garbageTruck.map { volumes.volume(Self.garbageTruckVolume * Float($0.volume), for: .effects) } ?? 0
        if plays, soundsOn, isActive, level > 0, let garbageTruck {
            let file = Map3DGarbageTruck.Sound.resource
            if garbageTruckPlayer == nil {
                garbageTruckPlayer = Self.player(named: file.name, extension: file.extension, volume: 0)
                garbageTruckPlayer?.numberOfLoops = -1
            }
            guard let player = garbageTruckPlayer else { return }
            player.pan = Float(garbageTruck.pan)
            if !player.isPlaying {
                player.volume = 0
                player.play()
            }
            player.setVolume(level, fadeDuration: 0.5)
        } else if let player = garbageTruckPlayer, player.isPlaying {
            player.setVolume(0, fadeDuration: 0.5)
            Task { @MainActor [weak self, weak player] in
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, let player, !self.garbageTruckHeard else { return }
                player.pause()
            }
        }
    }

    /// Starts, moves or fades out Santa's sleigh's bells (decision 831) as
    /// the garbage truck's tune.
    private func updateSleighBells() {
        let level = sleighBells.map { volumes.volume(Self.sleighBellsVolume * Float($0.volume), for: .effects) } ?? 0
        if plays, soundsOn, isActive, level > 0, let sleighBells {
            let file = SantaFlight.Sound.resource
            if sleighBellsPlayer == nil {
                sleighBellsPlayer = Self.player(named: file.name, extension: file.extension, volume: 0)
                sleighBellsPlayer?.numberOfLoops = -1
            }
            guard let player = sleighBellsPlayer else { return }
            player.pan = Float(sleighBells.pan)
            if !player.isPlaying {
                player.volume = 0
                player.play()
            }
            player.setVolume(level, fadeDuration: 0.5)
        } else if let player = sleighBellsPlayer, player.isPlaying {
            player.setVolume(0, fadeDuration: 0.5)
            Task { @MainActor [weak self, weak player] in
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, let player, !self.sleighBellsHeard else { return }
                player.pause()
            }
        }
    }

    /// The bells' own volume at their loudest, before the player's: as the
    /// garbage truck's loudspeaker.
    private static let sleighBellsVolume: Float = 0.4

    /// Decision 1180: station crowd murmur loop, blended gently under chimes.
    private func updatePlatformAmbience() {
        let level = platformAmbience.map { volumes.volume(Self.platformVolume * Float($0.volume), for: .effects) } ?? 0
        if plays, soundsOn, isActive, level > 0, let platformAmbience {
            if platformPlayer == nil {
                let file = PlatformAmbienceSound.resource
                platformPlayer = Self.player(named: file.name, extension: file.extension, volume: 0)
                platformPlayer?.numberOfLoops = -1
            }
            guard let player = platformPlayer else { return }
            player.pan = Float(platformAmbience.pan)
            if !player.isPlaying {
                player.volume = 0
                player.play()
            }
            player.setVolume(level, fadeDuration: 0.8)
        } else if let player = platformPlayer, player.isPlaying {
            player.setVolume(0, fadeDuration: 0.8)
            Task { @MainActor [weak self, weak player] in
                try? await Task.sleep(for: .milliseconds(900))
                guard let self, let player, !self.platformAmbienceHeard else { return }
                player.pause()
            }
        }
    }

    private static let platformVolume: Float = 0.25
    private static let biomeVolume: Float = 0.25
    private static let biomeAccentVolume: Float = 0.30
    private static let bridgeVolume: Float = 0.28
    /// Decision 1190: cabin PA loudness before the effects slider, clear over wheels/motors.
    private static let cabAnnouncementVolume: Float = 0.72
    /// Decision 1195: gentle 1-bar cab chime sitting cleanly under spoken announcements.
    private nonisolated static let cabChimeVolume: Float = 0.42

    /// Decision 1243 (PR-A1): crossfades 3D biome beds, mountain wind, and river-bridge
    /// water layer over 1.2 s, plus sparse `18–45 s` accents. Keeps zero players when `plays == false`.
    private func updateBiomeAmbience() {
        let enabled = plays && soundsOn && isActive
        let active = enabled ? biomeAmbience : nil
        var targets: [BiomeAmbienceSound.Bed: Float] = [:]
        if let active {
            let primaryLevel = volumes.volume(Self.biomeVolume * Float(active.primaryVolume), for: .effects)
            if primaryLevel > 0 {
                targets[active.primaryBed] = primaryLevel
            }
            if let secondary = active.secondaryBed {
                let secondaryLevel = volumes.volume(Self.biomeVolume * Float(active.secondaryVolume), for: .effects)
                if secondaryLevel > 0 {
                    targets[secondary] = secondaryLevel
                }
            }
            if let stream = active.streamBed {
                let streamLevel = volumes.volume(Self.biomeVolume * Float(active.streamVolume), for: .effects)
                if streamLevel > 0 {
                    targets[stream] = streamLevel
                }
            }
        }
        for (bed, level) in targets {
            guard let player = biomeBedPlayers[bed] ?? loadBiomeBed(bed) else { continue }
            if !player.isPlaying {
                player.volume = 0
                player.play()
            }
            player.setVolume(level, fadeDuration: 1.2)
        }
        for (bed, player) in biomeBedPlayers where targets[bed] == nil && player.isPlaying {
            player.setVolume(0, fadeDuration: 1.2)
            Task { @MainActor [weak self, weak player] in
                try? await Task.sleep(for: .milliseconds(1300))
                guard let self, let player, !self.shouldPlayBiomeBed(bed) else { return }
                player.pause()
            }
        }
        if !enabled {
            for pool in biomeAccentPlayers.values {
                for player in pool where player.isPlaying {
                    player.stop()
                }
            }
        }
        if let active, !active.accents.isEmpty,
           volumes.volume(Self.biomeAccentVolume * Float(active.accentVolume), for: .effects) > 0 {
            if biomeAccentTask == nil {
                biomeAccentTask = Task { @MainActor [weak self] in
                    var rng = SystemRandomNumberGenerator()
                    while !Task.isCancelled {
                        let delay = BiomeAmbienceSound.nextAccentInterval(using: &rng)
                        try? await Task.sleep(for: .seconds(delay))
                        guard !Task.isCancelled, let self else { return }
                        self.playBiomeAccent(using: &rng)
                    }
                }
            }
        } else {
            biomeAccentTask?.cancel()
            biomeAccentTask = nil
        }
    }

    private func shouldPlayBiomeBed(_ bed: BiomeAmbienceSound.Bed) -> Bool {
        guard plays, soundsOn, isActive, let active = biomeAmbience else { return false }
        let matches = active.primaryBed == bed || active.secondaryBed == bed || active.streamBed == bed
        return matches && volumes.volume(Self.biomeVolume, for: .effects) > 0
    }

    private func loadBiomeBed(_ bed: BiomeAmbienceSound.Bed) -> AVAudioPlayer? {
        let file = bed.resource
        guard let player = Self.player(named: file.name, extension: file.extension, volume: 0) else { return nil }
        player.numberOfLoops = -1
        biomeBedPlayers[bed] = player
        return player
    }

    private func playBiomeAccent(using rng: inout SystemRandomNumberGenerator) {
        guard plays, soundsOn, isActive,
              let active = biomeAmbience,
              let picked = BiomeAmbienceSound.pickAccent(from: active.accents, excluding: lastBiomeAccent, using: &rng)
        else { return }
        let level = volumes.volume(Self.biomeAccentVolume * Float(active.accentVolume), for: .effects)
        guard level > 0 else { return }
        lastBiomeAccent = picked
        if biomeAccentPlayers[picked] == nil {
            let file = picked.resource
            biomeAccentPlayers[picked] = (0..<2).compactMap { _ in Self.player(named: file.name, extension: file.extension, volume: 0) }
        }
        let pool = biomeAccentPlayers[picked] ?? []
        guard let player = pool.first(where: { !$0.isPlaying }) ?? pool.first else { return }
        player.volume = level
        player.currentTime = 0
        player.play()
    }

    /// Whether the garbage truck's tune is asked for and can be heard.
    private var garbageTruckHeard: Bool {
        plays && soundsOn && isActive && garbageTruck != nil && volumes.level(of: .effects) > 0
    }

    /// The same of the sleigh's bells and the platform's murmur. With the
    /// effects at nothing none is heard, and its loop rests (decision 2615).
    private var sleighBellsHeard: Bool {
        plays && soundsOn && isActive && sleighBells != nil && volumes.level(of: .effects) > 0
    }

    private var platformAmbienceHeard: Bool {
        plays && soundsOn && isActive && platformAmbience != nil && volumes.level(of: .effects) > 0
    }

    /// The tune's own volume at its loudest, before the player's (decision
    /// 437): a street's loudspeaker, under a watched train's chime. Its file
    /// is mastered loud (-7.9 LUFS), so it plays lower than its place in the
    /// mix would say (decision 2615; 0.3 before).
    private static let garbageTruckVolume: Float = 0.18

    /// Plays one clap of thunder on a free player, rotating across the bundled variants.
    private func playThunder(_ clap: WeatherSound.Thunder) {
        let file = WeatherSound.thunderResource(at: thunderVariantIndex)
        thunderVariantIndex &+= 1
        let key = Self.resourceKey(file)
        if thunderPlayers[key] == nil {
            thunderPlayers[key] = (0..<2).compactMap { _ in Self.player(named: file.name, extension: file.extension, volume: 0, rate: true) }
        }
        let pool = thunderPlayers[key] ?? []
        guard let player = pool.first(where: { !$0.isPlaying }) ?? pool.first else { return }
        player.volume = volumes.volume(Self.thunderVolume * Float(clap.volume), for: .effects)
        player.rate = Float(clap.rate)
        player.currentTime = 0
        player.play()
    }

    private func loadWeather(_ file: (name: String, extension: String), key: String) -> AVAudioPlayer? {
        guard let player = Self.player(named: file.name, extension: file.extension, volume: 0) else { return nil }
        player.numberOfLoops = -1
        weatherLoops[key] = player
        return player
    }

    private static func resourceKey(_ file: (name: String, extension: String)) -> String {
        "\(file.name).\(file.extension)"
    }

    /// The weather's own volumes, before the player's (decision 346): the
    /// rain under the running sound, so a followed train is heard through
    /// it; the nearest thunder under a watched train's chime.
    private static let weatherVolume: Float = 0.25
    private static let thunderVolume: Float = 0.5

    /// The loop as recorded, at once; decision 2070: its copy without the
    /// recorded joints takes over when ready (``prepareWithoutJoints(_:)``).
    private func loadRunning(_ loop: RunningSound.Loop) -> AVAudioPlayer? {
        let file = loop.resource
        guard let player = Self.player(named: file.name, extension: file.extension, volume: 0, rate: true) else { return nil }
        player.numberOfLoops = -1
        runningLoops[loop] = player
        prepareWithoutJoints(loop)
        return player
    }

    /// Decision 2070: decoding the loop (some 400 KB), patching its joints
    /// and writing it out again took long enough on the main thread to drop
    /// frames as a followed train first ran. It is done on a background
    /// task; meanwhile the loop plays as recorded, and the copy takes over
    /// where that has got to (``useWithoutJoints(_:for:)``).
    private func prepareWithoutJoints(_ loop: RunningSound.Loop) {
        guard loop.firstJointSeconds != nil, jointlessLoads[loop] == nil else { return }
        jointlessLoads[loop] = Task { [weak self] in
            let work = Task.detached(priority: .utility) { () -> Data? in
                guard !Task.isCancelled else { return nil }
                return Self.wavWithoutJoints(loop)
            }
            // Decision 2171: a detached task does not hear of this one's
            // cancelling by itself.
            let data = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled, let self else { return }
            self.useWithoutJoints(data, for: loop)
        }
    }

    /// Decision 1968: a running loop with the joints made into it patched
    /// over, so that only those locked to the ground are heard, as a WAV
    /// file; `nil` for a loop with none, or one that cannot be read.
    /// Decision 2070: off the main actor, touching nothing of this object.
    private nonisolated static func wavWithoutJoints(_ loop: RunningSound.Loop) -> Data? {
        guard let firstJoint = loop.firstJointSeconds,
              let url = Bundle.main.url(forResource: loop.resource.name, withExtension: loop.resource.extension),
              let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let channels = buffer.floatChannelData,
              !Task.isCancelled
        else { return nil }
        let rate = file.processingFormat.sampleRate
        // Both channels are the same.
        let frames = Array(UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength)))
        let patched = SpeedAcousticEngine.withoutRecordedJoints(frames, sampleRate: rate, firstJoint: firstJoint)
        return Data(SpeedAcousticEngine.wav(patched, sampleRate: Int(rate)))
    }

    /// Decision 2070: the loop without its recorded joints in place of the
    /// one as recorded. One sounding now hands over where it has got to,
    /// the two cross-faded over half a second as ``updateRunning()`` fades;
    /// the recorded one stays where the copy cannot be read.
    ///
    /// Decision 2171: one no longer heard (the sounds just turned off, the
    /// app just gone from the foreground, another loop taking over) still
    /// plays while it fades out. It goes on to the end of its fade, and the
    /// copy takes its place without a sound, to be played when the loop is
    /// next heard: started here, it would have woken the audio of an app in
    /// the background.
    private func useWithoutJoints(_ data: Data?, for loop: RunningSound.Loop) {
        guard let data, let patched = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue) else { return }
        // The rate can be set only before the player is prepared.
        patched.enableRate = true
        patched.volume = 0
        patched.numberOfLoops = -1
        patched.prepareToPlay()
        let recorded = runningLoops[loop]
        runningLoops[loop] = patched
        guard let recorded, recorded.isPlaying else {
            recorded?.stop()
            return
        }
        patched.rate = recorded.rate
        patched.currentTime = min(recorded.currentTime, max(patched.duration - 0.05, 0))
        let isHeard = plays && soundsOn && isActive && audibleLoop == loop
        if isHeard { patched.play() }
        recorded.setVolume(0, fadeDuration: 0.5)
        Task { @MainActor [recorded] in
            try? await Task.sleep(for: .milliseconds(600))
            recorded.stop()
        }
        // The copy to the loop's volume now.
        if isHeard { updateRunning() }
    }

    private func loadMotor(_ loop: MotorSound.Loop) -> AVAudioPlayer? {
        let file = loop.resource
        guard let player = Self.player(named: file.name, extension: file.extension, volume: 0, rate: true) else { return nil }
        player.numberOfLoops = -1
        motorLoops[loop] = player
        return player
    }

    /// The running loops' own volume at full speed, before the player's
    /// (decision 343): under a watched train's chime, so the arrival is
    /// heard over it.
    private static let runningVolume: Float = 0.35

    /// The music's own volume, before the player's (decision 219, stage 2).
    private static let musicVolume: Float = 0.45

    /// A cue's own volume, before the player's (decision 219, stage 2).
    fileprivate nonisolated static func baseVolume(of cue: SoundCue) -> Float {
        switch cue {
        case .arrival(true, _, _): 0.55
        case .arrival(false, _, _): 0.2
        case .track: 0.7
        case .transition: 0.3
        case .built: 0.6
        case .income: 0.35
        case .refused: 0.5
        case .warning: 0.45
        // Decision 256: as loud as a watched train's chime, which it
        // shares its phrase with.
        // Decision 675: Kenney's jingle is a plucked tune; a little softer.
        case .goalMet: 0.45
        // Decision 315: as loud as the goal-met tune.
        case .lineAcquired: 0.55
        case .ticketIssued: 0.5
        // Decision 566: as loud as the line-acquired tune.
        case .newTrain: 0.55
        // Decision 1044: its file is about 3 LU quieter than the new-train
        // tune (measure_music.py: -17.9 against -14.6 LUFS), so louder here.
        case .lineOpened: 0.75
        // Decision 675: the button sounds sit well under the game's own
        // (a click is pressed again and again), the jingle's file is the
        // goal-met tune's.
        case .uiTap: 0.22
        case .uiToggle: 0.25
        case .uiConfirm: 0.3
        case .uiCancel: 0.25
        case .uiOpen: 0.2
        // Decision 403 (續二): over the running sound (0.35), a little
        // under a watched train's chime, which comes after it at the stop.
        case .horn: 0.45
        // Decision 853: a little under the arrival chime of the watched
        // train; the file itself is 2 LU quieter than the chimes.
        case .departure: 0.5
        // Decision 883: as loud as an official one (the same peak).
        case .playerDeparture: 0.5
        case .notchClick: 0.35
        case .airBrake: 0.42
        case .brakeRelease: 0.40
        case .passingTrain: 0.58
        case .doorLock: 0.48
        case .cabChime: Self.cabChimeVolume
        case .tunnelEntry: 0.46
        case .levelCrossingBell: 0.44
        case .curveSqueal(let inCab, _): inCab ? 0.34 : 0.42
        case .turnoutCross: 0.38
        case .compressor: 0.30
        case .airPurge: 0.36
        case .stopSettle: 0.38
        // Decision 1652: demolition and heavy works SFX, sitting under rail-joint (0.7).
        case .demolished: 0.52
        case .dismantled: 0.50
        case .heavyWorks: 0.58
        }
    }


    /// What a cue's spacing is kept by: an arrival by whether it is
    /// watched and a motif, whichever station's chime it is.
    private static func spacingKey(of cue: SoundCue) -> SoundCue {
        if case .arrival(let watched, _, let motif) = cue { return .arrival(watched: watched, motif: motif) }
        // Decision 853: every line's melody shares one spacing.
        if case .departure = cue { return .departure(.a) }
        // Decision 883: every player melody shares one spacing, its own,
        // so the workshop's play button answers each press.
        if case .playerDeparture = cue { return .playerDeparture([]) }
        // Decision 1195: custom cab chimes share spacing across presets.
        if case .cabChime = cue { return .cabChime([]) }
        // Decision 1243: squeal and turnout variants share spacing.
        if case .curveSqueal(let inCab, _) = cue { return .curveSqueal(inCab: inCab, variant: 0) }
        if case .turnoutCross = cue { return .turnoutCross(variant: 0) }
        return cue
    }

    /// The least time between two plays of a sound.
    private static func spacing(of cue: SoundCue) -> Duration {
        switch cue {
        // Decision 219: the motif plays at 600× and faster, at most every
        // 1.5 s (the research note's §6).
        case .arrival(true, _, true): .milliseconds(1500)
        case .arrival(true, _, false): .milliseconds(500)
        case .arrival(false, _, _): .seconds(6)
        case .track: .milliseconds(100)
        case .transition: .milliseconds(250)
        case .built: .milliseconds(150)
        // At high speed an hour settles every second or two: one ding
        // stands for several.
        case .income: .seconds(3)
        // Decision 184: a burst of refusals (a drag across water) or of
        // worries (a new day's) sounds once.
        case .refused: .milliseconds(600)
        case .warning: .seconds(2)
        // Decision 256: goals met at the same midnight sound once.
        case .goalMet: .seconds(2)
        case .lineAcquired: .seconds(2)
        case .ticketIssued: .milliseconds(700)
        // Decision 566: one card after another, a fanfare each.
        case .newTrain: .seconds(1)
        case .lineOpened: .seconds(3)
        // Decision 403 (續二): a tap while the horn still sounds blows it
        // again, but not faster than about two blows a second.
        case .horn: .milliseconds(450)
        // Decision 675: one press never sounds twice, and a quick run of
        // presses stays a soft patter.
        case .uiTap, .uiToggle, .uiConfirm, .uiCancel: .milliseconds(90)
        case .uiOpen: .milliseconds(250)
        // Decision 853: one melody a call; another train's, right after,
        // waits.
        case .departure: .seconds(4)
        // Decision 883: a press of the workshop's play button plays it
        // again from the start (``CuePlayers``).
        case .playerDeparture: .milliseconds(300)
        case .notchClick: .milliseconds(35)
        case .airBrake, .brakeRelease: .milliseconds(200)
        case .passingTrain: .seconds(1)
        case .doorLock: .seconds(2)
        case .cabChime: .milliseconds(200)
        case .tunnelEntry: .seconds(2)
        case .levelCrossingBell: .seconds(8)
        case .curveSqueal: .seconds(6)
        case .turnoutCross: .milliseconds(900)
        case .compressor: .seconds(15)
        case .airPurge: .seconds(3)
        case .stopSettle: .seconds(3)
        case .demolished: .milliseconds(250)
        case .dismantled: .milliseconds(120)
        case .heavyWorks: .milliseconds(180)
        }
    }

    /// The tap a cue gives, if any (decision 184).
    private static func feedback(for cue: SoundCue) -> SensoryFeedback? {
        switch cue {
        case .refused: .error
        case .warning: .warning
        case .built, .goalMet, .lineAcquired, .newTrain, .lineOpened, .heavyWorks: .success
        case .arrival, .track, .transition, .income, .ticketIssued, .horn,
             .uiTap, .uiToggle, .uiConfirm, .uiCancel, .uiOpen, .departure, .playerDeparture,
             .notchClick, .airBrake, .brakeRelease, .passingTrain, .doorLock, .cabChime,
             .tunnelEntry, .levelCrossingBell, .curveSqueal, .turnoutCross,
             .compressor, .airPurge, .stopSettle, .demolished, .dismantled: nil
        }
    }

    fileprivate nonisolated static func player(named name: String, extension ext: String, volume: Float, rate: Bool = false) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let player = try? AVAudioPlayer(contentsOf: url)
        else { return nil }
        // The rate can be set only before the player is prepared.
        player.enableRate = rate
        player.volume = volume
        player.prepareToPlay()
        return player
    }
}

/// Decision 815: the music player's delegate, which hands the end of a
/// turn (a tune played once) to ``GameAudio`` on the main actor. A
/// player stopped by the game does not call it.
private final class MusicEnd: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    private let ended: @MainActor @Sendable (ObjectIdentifier) -> Void

    init(_ ended: @escaping @MainActor @Sendable (ObjectIdentifier) -> Void) {
        self.ended = ended
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let player = ObjectIdentifier(player)
        let ended = ended
        Task { @MainActor in ended(player) }
    }
}

private extension Array where Element == Float {
    /// Decision 883: the frames as a WAV file ``AVAudioPlayer`` plays.
    var wavData: Data { Data(PlayerMelodySynth.wav(self)) }
}

/// Decision 1968: plays ``SpeedAcousticSynth``: one source node into the
/// engine's mixer, 48 kHz and one channel. The engine is started and
/// stopped on a queue of its own (starting it waits for the audio server),
/// and only runs while there is something to hear. The audio thread owns
/// the synthesizer; what it is to sound like is handed over under a lock
/// it only tries, never waits for.
private final class SpeedAcousticPlayer: @unchecked Sendable {
    enum Strike: Sendable {
        case blast(TrainPassingBlast)
        case portal(Double)
        case gap
    }

    /// What the audio thread has not taken yet.
    private struct Orders: Sendable {
        var mix = SpeedAcousticMix()
        var blast: TrainPassingBlast?
        var portal: Double?
        var gap = false
    }

    /// Touched only by the audio thread once the node plays.
    private final class Voice: @unchecked Sendable {
        var synth = SpeedAcousticSynth(sampleRate: SpeedAcousticPlayer.sampleRate)
    }

    private static let sampleRate = 48_000.0
    /// How long the engine runs on after the last sound was asked for, so
    /// that it fades out and a blast ends.
    private static let restSeconds = 1.0

    private let orders = OSAllocatedUnfairLock(initialState: Orders())
    private let queue = DispatchQueue(label: "RailwayGame.speedAcoustics", qos: .userInitiated)
    /// All below only on ``queue``.
    private var engine: AVAudioEngine?
    private var observers: [any NSObjectProtocol] = []
    private var isWanted = false
    private var restAfter = DispatchTime.now()

    /// Sounds like `mix`, or fades out with `nil`; a blast still sounding
    /// ends on its own.
    func play(_ mix: SpeedAcousticMix?) {
        orders.withLock { orders in
            if let mix {
                orders.mix = mix
            } else {
                // The volume stays for a blast; nothing else sounds.
                let volume = orders.mix.volume
                orders.mix = SpeedAcousticMix()
                orders.mix.volume = volume
            }
        }
        queue.async { [self] in
            guard mix != nil else {
                if isWanted { rest() }
                return
            }
            isWanted = true
            start()
        }
    }

    /// Stops everything at once: the sounds are off or the app away.
    /// Decision 2070: the engine pauses now, not a second later through
    /// ``rest()``, and also when a strike alone (``strike(_:volume:)``)
    /// started it, which leaves ``isWanted`` false; only a train coming to
    /// a stop (``play(_:)`` with `nil`) fades out.
    func silence() {
        orders.withLock { $0 = Orders() }
        queue.async { [self] in
            isWanted = false
            engine?.pause()
        }
    }

    /// Strikes once, over whatever sounds, also with nothing else playing.
    func strike(_ strike: Strike, volume: Float) {
        orders.withLock { orders in
            orders.mix.volume = Double(volume)
            switch strike {
            case .blast(let blast): orders.blast = blast
            case .portal(let strength): orders.portal = strength
            case .gap: orders.gap = true
            }
        }
        queue.async { [self] in
            start()
            if !isWanted { rest() }
        }
    }

    /// Stops the engine in a second, unless it is asked for again.
    private func rest() {
        isWanted = false
        restAfter = .now() + Self.restSeconds
        queue.asyncAfter(deadline: restAfter) { [self] in
            guard !isWanted, DispatchTime.now() >= restAfter else { return }
            engine?.pause()
        }
    }

    private func start() {
        let engine = engine ?? makeEngine()
        guard !engine.isRunning else { return }
        engine.prepare()
        _ = try? engine.start()
    }

    private func makeEngine() -> AVAudioEngine {
        let made = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1)
        let voice = Voice(), orders = orders
        let node = AVAudioSourceNode { _, _, frameCount, list -> OSStatus in
            // Being written just now: the next few milliseconds will do.
            let taken = orders.withLockIfAvailable { orders in
                let taken = orders
                orders.blast = nil
                orders.portal = nil
                orders.gap = false
                return taken
            }
            if let taken {
                voice.synth.mix = taken.mix
                if let blast = taken.blast { voice.synth.strikeBlast(blast) }
                if let portal = taken.portal { voice.synth.strikePortal(portal) }
                if taken.gap { voice.synth.strikeGap() }
            }
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard let first = buffers.first, let frames = first.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let count = min(Int(frameCount), Int(first.mDataByteSize) / MemoryLayout<Float>.size)
            voice.synth.render(into: UnsafeMutableBufferPointer(start: frames, count: count))
            return noErr
        }
        made.attach(node)
        made.connect(node, to: made.mainMixerNode, format: format)
        engine = made
        observe(made)
        return made
    }

    /// Headphones in or out stop the engine, and a restart of the audio
    /// server ends it: it is started, or made, again.
    private func observe(_ engine: AVAudioEngine) {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = [
            NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                self?.restart(anew: false)
            },
            NotificationCenter.default.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil
            ) { [weak self] _ in
                self?.restart(anew: true)
            },
        ]
    }

    private func restart(anew: Bool) {
        queue.async { [self] in
            if anew { engine = nil }
            if isWanted { start() }
        }
    }

    /// Decision 2070: the block observers are held by the notification
    /// centre until removed, whatever becomes of this object. Nothing else
    /// holds it here (every block on ``queue`` holds it), so ``observers``
    /// is read off the queue safely.
    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        engine?.stop()
    }
}

/// Decision 379: the cues' players (``SoundCue``), made and played on a
/// serial queue of their own. `play()` waits for the audio output, some 10
/// to 30 ms on an iPhone 17 Pro (TestFlight 85.1, the High Speed Rail at
/// 6000×: the arrival's 29 ms and the coins' 22 ms after a tick), which
/// held the frame on the main thread. ``GameAudio`` still decides on the
/// main thread what plays and when; the players are touched only here.
private final class CuePlayers: @unchecked Sendable {
    private struct SynthesizedKey: Hashable, Sendable {
        let cue: SoundCue
        let timbre: PlayerMelodySynth.Timbre
    }

    private let queue = DispatchQueue(label: "RailwayGame.cues", qos: .userInitiated)
    /// Static cue players (file-backed cues and fallbacks); only on ``queue``.
    private var staticPlayers: [SoundCue: [AVAudioPlayer]] = [:]
    /// Decision 1195 + 1243: bounded true-LRU cache of synthesized player
    /// departure melodies and 1-bar cab chimes keyed by timbre; only on ``queue``.
    private var synthesizedCache = LRUCache<SynthesizedKey, [AVAudioPlayer]>(capacity: 24)
    /// Currently selected device-side timbre; only on ``queue``.
    private var activeTimbre: PlayerMelodySynth.Timbre
    /// Lazy per-timbre synths built from bundled WAV samples; only on ``queue``.
    private var synths: [PlayerMelodySynth.Timbre: PlayerMelodySynth] = [:]
    private var failedTimbres: Set<PlayerMelodySynth.Timbre> = []

    /// Currently active preview players and live cab-chime players; only on ``queue``.
    private var previewedPlayers: [AVAudioPlayer] = []
    private var activeCabChimePlayers: [AVAudioPlayer] = []

    init(initialTimbre: PlayerMelodySynth.Timbre) {
        self.activeTimbre = initialTimbre
    }

    func setTimbre(_ timbre: PlayerMelodySynth.Timbre) {
        queue.async { [self] in
            activeTimbre = timbre
        }
    }

    private func synth(for timbre: PlayerMelodySynth.Timbre) -> PlayerMelodySynth? {
        if let cached = synths[timbre] {
            return cached
        }
        guard !failedTimbres.contains(timbre) else { return nil }
        var files: [Int: [UInt8]] = [:]
        for root in PlayerMelodySynth.roots {
            guard let url = Bundle.main.url(forResource: timbre.sampleName(root), withExtension: "wav"),
                  let data = try? Data(contentsOf: url)
            else {
                failedTimbres.insert(timbre)
                return nil
            }
            files[root] = Array(data)
        }
        var clickWAV: [UInt8]?
        if let clickName = timbre.relayClickName {
            guard let url = Bundle.main.url(forResource: clickName, withExtension: "wav"),
                  let data = try? Data(contentsOf: url)
            else {
                failedTimbres.insert(timbre)
                return nil
            }
            clickWAV = Array(data)
        }
        guard let built = PlayerMelodySynth(wavFiles: files, timbre: timbre, relayClickWAV: clickWAV) else {
            failedTimbres.insert(timbre)
            return nil
        }
        synths[timbre] = built
        return built
    }

    /// Decision 1690: lets go of the players not sounding (the
    /// synthesized melodies and chimes, the bundled cues) and of the
    /// melody instruments' samples; a player still sounding is kept, so
    /// nothing is cut off. Each is made again when next played.
    func releaseMemory() {
        queue.async { [self] in
            let sounding: ([AVAudioPlayer]) -> Bool = { $0.contains(where: \.isPlaying) }
            synthesizedCache.removeAll(where: { !sounding($0) })
            staticPlayers = staticPlayers.filter { sounding($0.value) }
            synths.removeAll()
        }
    }

    /// Decision 2615: lets go of every player, sounding or not: after a
    /// restart of the audio server none of them sounds again. The
    /// instruments' samples are the game's own and stay.
    func discardPlayers() {
        queue.async { [self] in
            previewedPlayers = []
            activeCabChimePlayers = []
            staticPlayers.removeAll()
            synthesizedCache.removeAll(where: { _ in true })
        }
    }

    /// Stops the preview still sounding, if any.
    func stopPreviews() {
        queue.async { [self] in
            previewedPlayers.forEach { $0.stop() }
            previewedPlayers = []
        }
    }

    /// Stops any live in-cab announcement chime immediately.
    func stopCabChime() {
        queue.async { [self] in
            activeCabChimePlayers.forEach { $0.stop() }
            activeCabChimePlayers = []
        }
    }

    /// `again` (decision 883, later, a preview) stops the cue's players first, so
    /// a second press starts it over instead of playing over itself.
    ///
    /// Decision 1968: `passing` starts the rush of a passing train just
    /// before its crest, at the rate the two trains met at.
    func play(_ cue: SoundCue, volume: Float, again: Bool = false, passing: TrainPassingBlast? = nil) {
        queue.async { [self] in
            FrameCostMeter.shared.measure(.soundPlayback) {
                let loaded = players(for: cue)
                // Decision 883 / 1195: synthesized melodies and chimes restart
                // cleanly instead of layering over themselves.
                switch cue {
                case .playerDeparture, .cabChime:
                    loaded.forEach { $0.stop() }
                default:
                    break
                }
                if again {
                    previewedPlayers.forEach { $0.stop() }
                    loaded.forEach { $0.stop() }
                    previewedPlayers = loaded
                } else if case .cabChime = cue {
                    activeCabChimePlayers.forEach { $0.stop() }
                    activeCabChimePlayers = loaded
                }
                guard let player = loaded.first(where: { !$0.isPlaying }) ?? loaded.first else { return }
                guard let passing else {
                    // As recorded, also after a passing train's faster one.
                    if player.enableRate { player.rate = 1 }
                    player.volume = volume
                    player.currentTime = 0
                    player.play()
                    return
                }
                player.rate = Float(passing.cueRate)
                player.volume = 0
                player.currentTime = TrainPassingBlast.cueStartSeconds
                player.play()
                player.setVolume(volume, fadeDuration: TrainPassingBlast.cueFadeInSeconds)
            }
        }
    }

    private func players(for cue: SoundCue) -> [AVAudioPlayer] {
        switch cue {
        case .playerDeparture, .cabChime:
            let key = SynthesizedKey(cue: cue, timbre: activeTimbre)
            if let hit = synthesizedCache.value(for: key) {
                return hit
            }
            return loadSynthesized(cue, key: key)
        default:
            return staticPlayers[cue] ?? loadStatic(cue)
        }
    }

    /// Decision 883 + 1195 + 1243: synthesizes a 4-bar player departure melody or 1-bar
    /// cab announcement chime into a bounded LRU cache keyed by timbre, falling back to
    /// bundled audio rather than silence if sample synthesis is unavailable.
    private func loadSynthesized(_ cue: SoundCue, key: SynthesizedKey) -> [AVAudioPlayer] {
        let activeSynth = synth(for: key.timbre) ?? synth(for: .piano)
        let wavData: Data? = switch cue {
        case .playerDeparture(let notes):
            activeSynth?.render(notes, length: .departure).wavData
        case .cabChime(let notes):
            activeSynth?.render(notes, length: .chime).wavData
        default:
            nil
        }
        if let wavData {
            let made = (0..<1).compactMap { _ in try? AVAudioPlayer(data: wavData, fileTypeHint: AVFileType.wav.rawValue) }
            made.forEach { $0.volume = GameAudio.baseVolume(of: cue); $0.prepareToPlay() }
            if !made.isEmpty {
                synthesizedCache.insert(made, for: key)
                return made
            }
        }
        return staticPlayers[cue] ?? loadStatic(cue)
    }

    /// Decision 219: the file is the cue's (``SoundCue/resource``): the
    /// station's chime, or its motif at high speed. Each play sets its
    /// volume.
    private func loadStatic(_ cue: SoundCue) -> [AVAudioPlayer] {
        let file = cue.resource
        let made = (0..<3).compactMap { _ in
            GameAudio.player(named: file.name, extension: file.extension, volume: GameAudio.baseVolume(of: cue), rate: cue == .passingTrain)
        }
        staticPlayers[cue] = made
        return made
    }
}
