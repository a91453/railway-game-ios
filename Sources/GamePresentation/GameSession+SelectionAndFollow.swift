import Foundation
import GameCore

extension GameSession {
    // MARK: - Watching speed (decision 195)

    /// How fast the game really runs and the followed train goes, as the
    /// status pill shows them: a new speed reads afresh, and not following
    /// a train shows no train's speed.
    public var viewingSpeed: ViewingSpeed {
        let shown = shownViewingSpeed
        let same = shown.speed == world.clock.speed
        return ViewingSpeed(
            speed: world.clock.speed, actualTenths: same ? shown.actualTenths : nil, isBehind: same && shown.isBehind,
            trainKilometresPerHour: followedTrainID == nil ? nil : shown.trainKilometresPerHour
        )
    }

    /// Whether the hint may come up by itself. UI tests turn it off (the
    /// app's `-ui-testing`, back on with `-show-speed-lag-hint`): a slow
    /// Simulator would open the popover mid-test and take a tap.
    public static var showsSpeedLagHint = true

    /// Notes that `elapsed` real time went by in a step of the game, after
    /// its ticks were put in place: how fast it really ran (none while
    /// paused), and what the pill shows of it.
    func noteRealTime(_ elapsed: Duration) {
        if world.clock.isPaused {
            speedMeter.reset()
            speedLagWatch.pause()
        } else {
            realTimeRun += max(elapsed, .zero)
            speedMeter.record(real: realTimeRun, ticks: ticksRun, speed: world.clock.speed)
            speedLagWatch.record(real: realTimeRun, speed: world.clock.speed, permille: speedMeter.permilleOfSpeed, heat: Self.tickPace.heat)
        }
        syncSpeedLagHint()
        let shown = ViewingSpeed(
            speed: world.clock.speed, permille: speedMeter.permilleOfSpeed,
            trainKilometresPerHour: followedTrainID == nil ? nil : trainSpeedometer.kilometresPerHour
        )
        // FOLLOW-FPS-SWIFTUI: only the 2D map's pill shows it; under the
        // 3D map it waits for the first step after the 3D map closes.
        if !isMap3DOpen, shown != shownViewingSpeed { shownViewingSpeed = shown }
    }

    /// Shows what ``speedLagWatch`` says, unless hints are switched off.
    /// MAP3D-BOUNCE: not while the 3D map is open. The hint is a popover
    /// beside the 2D map's speed, under the 3D map's full-screen cover; it
    /// came by itself there 20 seconds behind, and putting it up took the
    /// cover away, the 3D map closing onto the 2D one. The session has it
    /// again as the 3D map closes (``setMap3DOpen(_:)``); on the phone it
    /// came on the 2D map some 20 seconds later.
    ///
    /// Decision 656 (the L15 review's L13-2): nor while any other sheet or
    /// full-screen cover is over the 2D map (``coverOpened()``), under
    /// which the popover came the same way and took it away.
    func syncSpeedLagHint() {
        let hint = Self.showsSpeedLagHint && !isMap3DOpen && mapCovers.isEmpty ? speedLagWatch.hint : nil
        if hint != speedLagHint {
            speedLagHint = hint
            speedLagHintSeen = false
        }
    }

    /// The speed hint's card came on screen.
    public func noteSpeedLagHintSeen() {
        if speedLagHint != nil { speedLagHintSeen = true }
    }

    /// The speed hint went: dismissed by the player, none again this game
    /// (decision 464); closed before it was ever on screen (review L-2: a
    /// popover the system could not show), it may come again.
    public func dismissSpeedLagHint() {
        if speedLagHintSeen {
            speedLagWatch.dismiss()
        } else {
            speedLagWatch.withdraw()
        }
        speedLagHint = nil
        speedLagHintSeen = false
    }

    /// The player took the hint's speed (decision 464).
    public func acceptSpeedLagHint() {
        guard let speed = speedLagHint?.suggestedSpeed else { return dismissSpeedLagHint() }
        speedLagWatch.pause()
        speedLagHint = nil
        setSpeed(speed)
    }

    // MARK: - Selection

    /// A tap on the map at `point` with the select or train tool (Stage
    /// F1), reaching `reach` world units: selects the station whose mark
    /// is within half the reach; or else the train drawn nearest within
    /// reach (`GameWorld.train(near:within:)`, see ``tapTrain(_:)``); or
    /// else the nearest station within reach
    /// (`GameWorld.station(near:within:)`), and the point itself. A station
    /// right under the finger wins over a train beside it, so a station's
    /// mark always selects it. Only distance decides what a tap picks; the
    /// point is kept exactly (Stage F3d). Taps outside the world's bounds
    /// are ignored. Never changes the world.
    public func tapMap(at point: PlanPoint, reach: Int64) {
        guard world.bounds.contains(point) else { return }
        var station = world.station(near: point, within: reach / 2)?.id
        if station == nil, let train = world.train(near: point, within: reach) {
            tapTrain(train)
            return
        }
        station = station ?? world.station(near: point, within: reach)?.id
        if station == nil, tool == .select, let building = world.placedBuildings.first(where: {
            point.x >= $0.minX && point.x < $0.maxX && point.y >= $0.minY && point.y < $0.maxY
        }) {
            selectBuilding(building.id, at: point)
            return
        }
        // Decision 184: with nothing else there, the track under the tap.
        let track = station == nil && tool == .select ? world.trackEdgePoint(near: point, within: reach)?.edge : nil
        // Decision 585 續 (FERRY-STATION-TAP): a real ferry station, with
        // no station of the company's there, opens its ferry. Review L30:
        // nor the company's track under the finger, which the 150 m round
        // the pier would otherwise take.
        if station == nil, track == nil, openRealFerryStation(at: point) { return }
        // A stop the draft refused keeps the message saying why.
        var refused = false
        if isPickingLineStops, let station {
            refused = !appendToLineDraft(station)
        }
        guard point != selectedPoint || station != selectedStationID || tappedTrainID != nil || track != selectedTrackEdge else { return }
        selectedPoint = point
        selectedStationID = station
        tappedTrainID = nil
        selectedBuildingID = nil
        selectedTrackEdge = track
        if !refused { message = nil }
    }

    /// Chooses the building the inspector shows as the one to sell: opens
    /// the building tool's sell mode on it (decision 173).
    public func sellSelectedBuilding() {
        guard let id = selectedBuildingID, world.placedBuilding(id: id) != nil else { return }
        selectTool(.building)
        buildingMode = .sell
        saleCandidate = id
    }

    /// Selects the company's building `id` for the inspector (decision
    /// 173), letting go of the station and train. Never changes the world.
    private func selectBuilding(_ id: PlacedBuildingID, at point: PlanPoint) {
        guard id != selectedBuildingID else { return }
        selectedBuildingID = id
        selectedPoint = point
        selectedStationID = nil
        tappedTrainID = nil
        selectedTrackEdge = nil
        message = nil
    }

    /// A tap that picked train `id`: it becomes the train the train tool
    /// acts on, and the select tool's inspector shows it. The select tool
    /// lets go of the station or point it had; the train tool keeps it, as
    /// the place it sends the train to. A stuck train's bubble and the news
    /// log's "Go" pick a train the same way.
    func tapTrain(_ id: TrainID) {
        guard tappedTrainID != id || selectedTrainID != id || (tool == .select && selectedPoint != nil) else { return }
        selectedTrainID = id
        tappedTrainID = id
        if tool == .select {
            selectedPoint = nil
            selectedStationID = nil
            selectedBuildingID = nil
            selectedTrackEdge = nil
        }
        message = nil
    }

    /// Selects station `id` and the point it stands at. Never changes the
    /// world; an ID the world does not have is ignored.
    public func selectStation(_ id: StationID) {
        guard let station = world.station(id: id), id != selectedStationID || station.point != selectedPoint || tappedTrainID != nil else { return }
        selectedPoint = station.point
        selectedStationID = id
        tappedTrainID = nil
        selectedBuildingID = nil
        selectedTrackEdge = nil
        message = nil
    }

    /// Lets go of the selected station, point and tapped train: the
    /// inspector closes. Like the reference's `closePanelTrain`, closing
    /// the train also ends following it.
    public func clearSelection() {
        selectedPoint = nil
        selectedStationID = nil
        tappedTrainID = nil
        selectedBuildingID = nil
        selectedTrackEdge = nil
        followedTrainID = nil
        updateFollowSounds()
        message = nil
    }

    /// Selects train `id` (the train tool's picker, the fleet list). Never
    /// changes the world or what the camera follows, even when another
    /// train is picked (the reference keeps `trackedTrainId` apart from
    /// `selectedTrainId`); an ID the world does not have is ignored.
    public func selectTrain(_ id: TrainID) {
        guard world.train(id: id) != nil else { return }
        selectedTrainID = id
        tappedTrainID = id
        message = nil
    }

    // MARK: - Following a train

    /// The followed train (``followedTrainID``) while it exists and stands
    /// on the track; `nil` otherwise, so the follow bar and the camera never
    /// show a train that cannot be followed.
    public var followedTrain: Train? {
        guard let id = followedTrainID, let train = world.train(id: id), train.position != nil else { return nil }
        return train
    }

    /// Whether the camera follows a train now (``followedTrain``).
    public var isFollowingTrain: Bool {
        followedTrain != nil
    }

    /// Whether the camera follows train `id` now.
    public func isFollowing(_ id: TrainID) -> Bool {
        followedTrain?.id == id
    }

    /// Starts following train `id` (the reference's `toggleTrainFollow`
    /// turning on). Only a train on the track can be followed; for any
    /// other, or an unknown ID, nothing changes. Never changes the world or
    /// the selection.
    public func followTrain(_ id: TrainID) {
        guard let train = world.train(id: id), train.position != nil else { return }
        followedBusID = nil
        followedCabinID = nil
        followedFerryBoatID = nil
        followedAircraftID = nil
        followedTrainID = id
        updateFollowSounds()
    }

    /// Stops following (the follow bar's unfollow button).
    public func stopFollowingTrain() {
        followedTrainID = nil
        followedBusID = nil
        followedCabinID = nil
        followedFerryBoatID = nil
        followedAircraftID = nil
        airFlightWindow = nil
        railEventDetector.reset()
        updateFollowSounds()
    }

    /// Tells the app the factor on the music (``MusicDuck``) and the
    /// followed train's running sound (``RunningSound``, decision 343) when
    /// they changed: after a step, and when following starts or stops.
    func updateFollowSounds() {
        if let runningSound {
            let sound = RunningSound.of(
                following: followedTrain, in: world, driven: manualDriveSound, onBridge: manualDriveOnBridge, inCab: isCabView
            )
            if sound != lastRunningSound {
                lastRunningSound = sound
                runningSound(sound)
            }
        }
        updatePlatformAmbienceSound()
        updateBiomeAmbienceSound()
        updateCabAnnouncement()
        updateMusicDuck()
    }

    /// Decision 1190 (`TRAIN-SIM-CAB-ANNOUNCER`): evaluates next-stop and
    /// approaching announcements for the followed passenger train, or silences
    /// active speech immediately on unfollow, pause, fast-forward (`> 10×`),
    /// mute, or non-eligible view.
    func updateCabAnnouncement() {
        guard let cabAnnouncement else { return }
        let train = followedTrain
        if CabAnnouncerMode.shouldSilence(
            isFollowingTrain: train != nil,
            followView: cabFollowView,
            speed: world.clock.speed,
            isPaused: world.clock.isPaused,
            enabled: cabAnnouncerEnabled,
            soundsOn: true
        ) {
            if train == nil {
                cabAnnouncerPlanner.reset()
            }
            if !cabAnnouncerSilenced {
                cabAnnouncerSilenced = true
                cabAnnouncement(nil)
            }
            clearTourTrainGreeting()
            return
        }
        cabAnnouncerSilenced = false
        if CabAnnouncerMode.isCompact(speed: world.clock.speed) || tourTrainGreeting?.trip.train != train?.id {
            clearTourTrainGreeting()
        }
        if let next = cabAnnouncerPlanner.nextAnnouncement(
            following: train,
            in: world,
            view: cabFollowView,
            language: language,
            enabled: cabAnnouncerEnabled,
            drivenProgress: manualDriveProgress
        ) {
            cabAnnouncement(next)
            if let train { updateTourTrainGreeting(after: next, of: train) }
        }
    }

    /// Decision 1180 + 1652: current station crowd murmur from either the followed
    /// train's stop state or the 3D camera's nearby platform (within 120 m).
    func currentPlatformAmbience() -> PlatformAmbienceSound? {
        let follow = PlatformAmbienceSound.of(following: followedTrain, in: world, isCab: isCabView)
        return switch (follow, nearbyStationAmbience) {
        case (let a?, let b?): a.volume >= b.volume ? a : b
        case (let a?, nil): a
        case (nil, let b?): b
        case (nil, nil): nil
        }
    }

    /// Decision 1180: notifies the app of station crowd murmur from either
    /// the followed train's stop state or the 3D camera's nearby platform,
    /// and re-evaluates `.metro` urban ambience ducking when proximity changes.
    func updatePlatformAmbienceSound() {
        let chosen = currentPlatformAmbience()
        guard chosen != lastPlatformAmbienceSound else { return }
        lastPlatformAmbienceSound = chosen
        platformAmbienceSound?(chosen)
        updateBiomeAmbienceSound()
    }

    /// Decision 1243 (PR-A1) + Decision 1652: notifies the app of 3D biome ambience
    /// beds (including `.metro` urban/harbor beds with 120 m platform ducking) and
    /// water-bridge layers for the current focus zone, period, and weather.
    func updateBiomeAmbienceSound() {
        guard let biomeAmbienceSound else { return }
        let train = followedTrain
        var focusX = musicMoodFocusX
        var focusY = musicMoodFocusY
        if (focusX == nil || focusY == nil), let pos = train?.position, let coord = world.location(of: pos)?.position {
            focusX = Double(coord.x)
            focusY = Double(coord.y)
        }
        let zone = MusicMoodPool.resolveZone(
            world: world,
            worldX: focusX,
            worldY: focusY,
            place: musicMoodPlace
        )
        let bridge = BiomeAmbienceSound.isOverWaterBridge(
            following: train,
            in: world,
            focusX: focusX,
            focusY: focusY,
            drivenOnBridge: manualDriveOnBridge
        )
        let sound = BiomeAmbienceSound.of(
            world: world,
            zone: zone,
            is3D: isMap3DOpen,
            inCab: isCabView,
            overWaterBridge: bridge,
            isHarbor: BiomeAmbienceSound.isHarborPlace(musicMoodPlace),
            platformAmbience: currentPlatformAmbience()
        )
        guard sound != lastBiomeAmbienceSound else { return }
        lastBiomeAmbienceSound = sound
        biomeAmbienceSound(sound)
    }

    /// Tells the app the factor on the music when it changed: the follow
    /// duck (``MusicDuck``), and 12 dB down while a quiet night is
    /// skipped (decision 372).
    func updateMusicDuck() {
        if let musicMoodTarget {
            let period = MusicMoodPeriod(minuteOfDay: world.clock.now.minuteOfDay)
            if lastMusicMoodTarget?.period != period {
                let target = MusicMoodPool.resolve(
                    world: world,
                    worldX: musicMoodFocusX,
                    worldY: musicMoodFocusY,
                    place: musicMoodPlace
                )
                if target != lastMusicMoodTarget {
                    lastMusicMoodTarget = target
                    musicMoodTarget(target, ProcessInfo.processInfo.systemUptime)
                }
            }
        }
        guard let duckMusic else { return }
        let night = nightSkipRun == nil ? 1 : MusicDuck.nightSkipGain
        let gain = MusicDuck.gain(following: followedTrain, in: world) * night
        guard gain != musicDuck else { return }
        musicDuck = gain
        duckMusic(gain)
    }

    /// Decision 1088 (REF-MUSIC-MOOD-POOLS): updates the camera focus used to
    /// derive the ambient music mood pool (called by the 2D and 3D map views).
    public func updateMusicMoodFocus(
        worldX: Double,
        worldY: Double,
        place: CurrentPlaceName?,
        at timestamp: Double
    ) {
        musicMoodFocusX = worldX
        musicMoodFocusY = worldY
        musicMoodPlace = place
        refreshMusicMood(at: timestamp)
        updateBiomeAmbienceSound()
    }

    /// Re-evaluates the target ``MusicMoodPool`` for the current world, clock
    /// and last-known camera focus, notifying ``musicMoodTarget`` if it changed.
    public func refreshMusicMood(at timestamp: Double) {
        guard let musicMoodTarget else { return }
        let target = MusicMoodPool.resolve(
            world: world,
            worldX: musicMoodFocusX,
            worldY: musicMoodFocusY,
            place: musicMoodPlace
        )
        guard target != lastMusicMoodTarget else { return }
        lastMusicMoodTarget = target
        musicMoodTarget(target, timestamp)
    }

    /// The train panel's follow button (the reference's `toggleTrainFollow`):
    /// stops following when the selected train is the one followed,
    /// otherwise follows the selected train if it is on the track. Without
    /// a selected train nothing changes.
    public func toggleFollowTrain() {
        guard let id = selectedTrainID else { return }
        toggleFollowTrain(id)
    }

    /// The select tool's follow button on the train it inspects
    /// (``tappedTrainID``): stops following when `id` is the followed
    /// train, otherwise follows it if it is on the track. Never changes the
    /// world or the selection.
    public func toggleFollowTrain(_ id: TrainID) {
        if isFollowing(id) {
            stopFollowingTrain()
        } else {
            followTrain(id)
        }
    }

    /// Lets go of a followed train that no longer exists or has left the
    /// track (the reference ends `trackedTrainId` when its train is gone).
    func endFollowIfGone() {
        if followedTrainID != nil, followedTrain == nil {
            followedTrainID = nil
        }
        keepFollowingBus()
        keepFollowingCabin()
        keepFollowingFerry()
        keepFollowingAircraft()
        keepAirFlightWindow()
        // Every edit ends here: one that stops the followed train's service
        // or ends following brings the music back now, not at the next step.
        updateFollowSounds()
        // Decision 346: and one that changes the weather (its settings, an
        // undo) changes its sound now.
        updateWeatherSound()
    }

    /// Estimates the 800-metre walking catchment population of station `id`
    /// when the session runs on a real-world map with population data.
    public func stationCatchmentPopulation(of id: StationID) -> Int? {
        guard let station = world.station(id: id),
              let realWorld = RealWorldFrame(world: world),
              let population else { return nil }
        let coord = realWorld.coordinate(worldX: Double(station.location.x), worldY: Double(station.location.y))
        return population.people(within: StationDemand.catchmentRadius, ofLatitude: coord.latitude, longitude: coord.longitude)
    }

    // MARK: - Tools

    /// Switches tools. Changes nothing in the world but the clock:
    /// choosing a tool that builds (``ConstructionTool/pausesGame``) pauses
    /// a running game, and leaving those tools resumes it if the session
    /// paused it and the player has not touched the speed since
    /// (ARCHITECTURE decision 99). Choosing a tile of the map to buy pauses
    /// it the same way (decision 160, later), and a tool that builds keeps
    /// that pause.
    public func selectTool(_ newTool: ConstructionTool) {
        guard newTool != tool else { return }
        tool = newTool
        // Decision 2303: the cable car is the Transit tool's, chosen after
        // this (``setFeederMode(_:)``); the network opens on its track.
        if newTool == .network || newTool == .bus, networkMode == .cableway { setNetworkMode(.build) }
        clearBusDraft()
        clearRoadDraft()
        buildingSite = nil
        saleCandidate = nil
        endChoosingMapTile()
        zoneDrag = nil
        map3DDraws = false
        message = nil
        if newTool.pausesGame {
            // Not in the tutorial, where Undo is off (decision 188).
            if pauseForBuilding(), tutorial == nil {
                message = StatusMessage(
                    kind: .success,
                    text: language.text(
                        "Paused while you build, so every edit can be undone. Leave the tool or press play to go on.",
                        "建造時自動暫停，每一步都能復原。換回其他工具或按播放就會繼續。"
                    )
                )
            }
        } else {
            endPauseForBuilding()
        }
        playSound?(.transition)
    }

    /// Pauses a running game for building (decision 99), so each edit can
    /// be undone until time moves on: `true` when it paused it now. A tool
    /// chosen over the purchase card takes on the card's pause.
    func pauseForBuilding() -> Bool {
        if buildingPause == .realLineCard { buildingPause = .tool }
        guard !world.clock.isPaused else { return false }
        logging(.pause) { $0.pause() }
        buildingPause = .tool
        return true
    }

    /// Resumes the game ``pauseForBuilding()`` paused, unless the player
    /// has touched the speed since. A purchase card still open keeps the
    /// pause until it closes (decision 1932).
    func endPauseForBuilding() {
        guard buildingPause == .tool, !isLayingDemoRealLines else { return }
        if shownRealLineOffer != nil || preparingRealLine != nil {
            buildingPause = .realLineCard
        } else {
            resumeFromBuildingPause()
        }
    }

    /// Pauses a running game for a real line's purchase card (decision
    /// 1932), so the world stays as the offer finds it and Buy takes over
    /// what the offer built (decision 1919). A game already paused, by the
    /// player or for a tool or an event, stays theirs. Called before the
    /// card's offer reads ``commandRevision``, which the pause moves on.
    func pauseForRealLineCard() {
        guard !world.clock.isPaused else { return }
        logging(.pause) { $0.pause() }
        buildingPause = .realLineCard
    }

    /// Resumes the game ``pauseForRealLineCard()`` paused once the card has
    /// closed, whichever way it did: no offer on it, none being prepared,
    /// and the line bought no longer shown in its place.
    func endPauseForClosedRealLineCard() {
        guard buildingPause == .realLineCard, !isLayingDemoRealLines,
              shownRealLineOffer == nil, preparingRealLine == nil, lastLineAcquired == nil else { return }
        resumeFromBuildingPause()
    }

    private func resumeFromBuildingPause() {
        buildingPause = nil
        if world.clock.isPaused { logging(.resume) { $0.resume() } }
    }

    // MARK: - Speed

    /// Changes the game speed through the world's clock, the only record of it.
    /// Waits while the demo lays the real lines (review E's E2): a tick
    /// would split the one Undo it lays as.
    public func setSpeed(_ speed: GameSpeed) {
        guard !isLayingDemoRealLines else { return }
        changeSpeed(Map3DFollowSpeed.capped(speed, to: speedCap))
    }

    /// The speeds the speed menu offers (decision 360): up to 10× while
    /// following a train on the 3D map, 1× while driving one by hand
    /// (decision 686), every speed otherwise.
    public var speedChoices: [GameSpeed] {
        Map3DFollowSpeed.choices(upTo: speedCap)
    }

    /// The fastest speed the game can be set to now, or `nil` for any:
    /// 1× while a train is driven by hand (decision 686, review L17-5),
    /// 10× while following on the 3D map (decision 360).
    public var speedCap: GameSpeed? {
        // The reading is what views follow; the run itself is not observed.
        if manualDriveReading != nil { return Map3DFollowSpeed.driving }
        return isSpeedCappedIn3D ? Map3DFollowSpeed.fastest : nil
    }

    /// Tells the session the 3D map opened or closed (decision 360): while
    /// it is open and the camera follows a train, the game runs at 10× at
    /// most, and closing it gives back the speed the session lowered.
    public func setMap3DOpen(_ open: Bool) {
        guard open != isMap3DOpen else { return }
        isMap3DOpen = open
        // FOLLOW-FPS-SWIFTUI: the 2D map, uncovered, told of what changed
        // under the 3D map, once.
        if !open, worldChangedUnderMap3D {
            worldChangedUnderMap3D = false
            refreshScreenFacts()
            refreshMapMarks()
            refreshFollowBar()
            notifyWorldChanged()
        }
        // Decision 400 (FOLLOWBUS): the flat map draws no buses, so a bus
        // followed in 3D is let go when 3D closes.
        if !open, followedBusID != nil { followedBusID = nil }
        // Decision 583: nor cable car cabins.
        if !open, followedCabinID != nil { followedCabinID = nil }
        // Decision 585 PR-4: nor ferry boats.
        if !open, followedFerryBoatID != nil { followedFerryBoatID = nil }
        // Decision 702: nor aircraft.
        if !open, followedAircraftID != nil { followedAircraftID = nil }
        if !open, airFlightWindow != nil { airFlightWindow = nil }
        updateMap3DSpeedCap()
        // MAP3D-BOUNCE: the speed hint waits while the 3D map is open.
        syncSpeedLagHint()
        if !open {
            railEventDetector.reset()
        }
        updateBiomeAmbienceSound()
    }

    /// Whether a sheet or a full-screen cover is over the 2D map.
    public var isMapCovered: Bool { !mapCovers.isEmpty }

    /// A sheet or a full-screen cover came over the 2D map: the speed hint
    /// waits until every one has gone (decision 656). Returns its token for
    /// ``coverClosed(_:)``.
    public func coverOpened() -> Int {
        let token = nextMapCover
        nextMapCover += 1
        mapCovers.insert(token)
        syncSpeedLagHint()
        return token
    }

    /// The sheet or cover `token` named went.
    public func coverClosed(_ token: Int) {
        guard mapCovers.remove(token) != nil else { return }
        syncSpeedLagHint()
    }

    /// Decision 403 (續二): blows the followed train's horn (``TrainHorn``),
    /// the 3D follow bar's button. Nothing when no train is followed; the
    /// app plays it as the other sounds, so the sound switch, the effects'
    /// volume and the phone's silent switch keep it quiet.
    public func soundHorn() {
        guard let train = followedTrain else { return }
        playSound?(.horn(TrainHorn.of(train, in: world)))
    }

    /// Blows the followed train's horn by itself after a step
    /// (``TrainHorn/blowsByItself(from:to:)``): on the 3D map, while the
    /// game runs at 1×, for a train whose horn does
    /// (``TrainHorn/blowsByItself``).
    func noteHorn() {
        guard let playSound, isMap3DOpen, let train = followedTrain, !world.clock.isPaused,
              world.clock.speed.tenthsPerTick <= TrainHorn.byItselfUpTo.tenthsPerTick
        else {
            hornPlace = nil
            return
        }
        let place = world.hornPlace(of: train.id)
        defer { hornPlace = place }
        let horn = TrainHorn.of(train, in: world)
        guard horn.blowsByItself, let place, TrainHorn.blowsByItself(from: hornPlace, to: place) else { return }
        playSound(.horn(horn))
    }

    /// Decision 1243 (PR-A2): evaluates 3D followed-train rail events after a step.
    func noteRailEvents() {
        guard let playSound, manualDriveRun?.driving == nil else { return }
        let cues = railEventDetector.step(
            world: world,
            followedTrainID: followedTrainID,
            isMap3DOpen: isMap3DOpen,
            inCab: isCabView,
            manual: nil,
            at: ProcessInfo.processInfo.systemUptime
        )
        for cue in cues {
            playSound(cue)
        }
    }

    /// Plays the departure melody (``DepartureMelody``: the station's, or
    /// else the line's) when the
    /// doors of a watched train started closing within the step, at 60×
    /// and slower: one melody a step, the first train's.
    func noteDeparture(from before: GameWorld) {
        guard let playSound, !world.clock.isPaused,
              world.clock.speed.tenthsPerTick <= DepartureMelody.upTo.tenthsPerTick
        else { return }
        let watched = watchedTrainIDs
        guard !watched.isEmpty || !departuresPlayed.isEmpty else { return }
        for _ in SoundCue.doorLocks(from: before, to: world, watched: watched) {
            playSound(.doorLock)
        }
        let closings = DepartureMelody.closings(from: before, to: world, watched: watched)
        departuresPlayed.formIntersection(closings)
        guard let closing = closings.first(where: { !departuresPlayed.contains($0) }) else { return }
        departuresPlayed.insert(closing)
        playSound(DepartureMelody.cue(for: closing, before: before, after: world))
    }

    func updateMap3DSpeedCapForBus() { updateMap3DSpeedCap() }

    /// Tells the session the idle mode starts or stops following a real
    /// train (decision 606); stopping gives back the speed it lowered.
    public func setFollowingRealTrain(_ following: Bool) {
        guard following != isFollowingRealTrain else { return }
        isFollowingRealTrain = following
        updateMap3DSpeedCap()
    }

    func updateMap3DSpeedCap() {
        // Decision 606: a real train the idle mode follows too, also in
        // the moment its 3D map is opened again round the next one.
        let capped = isMap3DOpen && (followedTrainID != nil || followedBusID != nil || followedCabinID != nil || followedFerryBoatID != nil
                                     || followedAircraftID != nil)
            || isFollowingRealTrain
        guard capped != isSpeedCappedIn3D else { return }
        applyHeldSpeed()
        isSpeedCappedIn3D = capped
        if capped {
            let running = world.clock.runningSpeed
            // A night skip (decision 305) runs at a speed of its own and
            // ends here: the player's is the one it would go back to.
            let own = nightSkipRun?.speed ?? running
            let lowered = Map3DFollowSpeed.capped(own)
            guard lowered != running else { return }
            if lowered != own { speedBefore3D = own }
            setRunningSpeed(lowered)
        } else if let before = speedBefore3D {
            speedBefore3D = nil
            setRunningSpeed(before)
        }
    }

    /// Runs the game at `speed`, or, paused, resumes it at `speed` later,
    /// keeping the pause and what paused it.
    func setRunningSpeed(_ speed: GameSpeed) {
        applyHeldSpeed()
        guard speed != world.clock.runningSpeed else { return }
        dropNightSkip()
        let paused = world.clock.isPaused
        logging(.setSpeed(speed)) { $0.setSpeed(speed) }
        if paused { logging(.pause) { $0.pause() } }
    }

    /// ``setSpeed(_:)`` whatever is under way.
    func changeSpeed(_ speed: GameSpeed) {
        buildingPause = nil
        isPausedForEvent = false
        clearHighSpeedGuardrailOnManualSpeedChange(speed)
        dropNightSkip()
        // A speed chosen while a loop tick is worked out waits for it
        // (``heldSpeed``): a write would drop the tick, and a slow one,
        // tapped again and again, would never be taken.
        if loopTickRevision == worldRevision, speed != .paused, !world.clock.isPaused {
            heldSpeed = speed == world.clock.speed ? nil : speed
            return
        }
        applyHeldSpeed()
        // Decision 143: any write drops the tick being worked out, so the
        // speed the game already runs at is not written again.
        var clock = world.clock
        clock.setSpeed(speed)
        guard clock != world.clock else { return }
        logging(.setSpeed(speed)) { $0.setSpeed(speed) }
    }

    /// Pauses a running game for an event the player should see (decision
    /// 175); does nothing to one already paused.
    func pauseForEvent() {
        guard !world.clock.isPaused else { return }
        logging(.pause) { $0.pause() }
        isPausedForEvent = true
    }

    /// The world's clock as the speed control shows it: at the speed the
    /// player chose, though a tick being worked out still holds it.
    public var shownClock: GameClock {
        guard let heldSpeed else { return world.clock }
        var clock = world.clock
        clock.setSpeed(heldSpeed)
        return clock
    }

    /// Puts ``heldSpeed`` in place, after the tick that held it: logged
    /// after that tick, as it took effect. A pause since stays.
    func applyHeldSpeed() {
        guard let speed = heldSpeed else { return }
        heldSpeed = nil
        let paused = world.clock.isPaused
        var clock = world.clock
        clock.setSpeed(speed)
        if paused { clock.pause() }
        guard clock != world.clock else { return }
        logging(.setSpeed(speed)) { $0.setSpeed(speed) }
        if paused { logging(.pause) { $0.pause() } }
    }

    /// The world as a save keeps it (decision 99, 175 and 184, later): the
    /// world, but running at the player's speed when the session paused it
    /// by itself, for a building tool, a purchase card or an event. A game
    /// saved, or autosaved on leaving the app, while one of them
    /// held it then goes on when continued, as the player left it running.
    public var worldToSave: GameWorld {
        var saved = world
        // Decision 305: a night being skipped is saved at the speed before
        // the skip, paused if it was, as ending the skip leaves it; a game
        // loaded has no skip to bring the speed down again.
        if let run = nightSkipRun {
            saved.setSpeed(run.speed)
            if run.wasPaused { saved.pause() }
        }
        if let heldSpeed {
            let paused = saved.clock.isPaused
            saved.setSpeed(heldSpeed)
            if paused { saved.pause() }
        }
        // Decision 360: the speed the 3D map lowered is saved as it was.
        if let before = speedBefore3D {
            let paused = saved.clock.isPaused
            saved.setSpeed(before)
            if paused { saved.pause() }
        }
        if saved.clock.isPaused, isPausedForBuilding || isPausedForEvent { saved.resume() }
        return saved
    }

    /// "Keep Playing" on a lesson's result card (decision 266): runs the
    /// game again at its speed when the session paused it by itself for
    /// the goal met (decision 175); a pause of the player's own stays.
    public func keepPlaying() {
        guard world.clock.isPaused, isPausedForEvent else { return }
        togglePause()
    }

    /// Pauses a running game, or resumes a paused one at the speed it ran
    /// at (see `GameClock.runningSpeed`).
    public func togglePause() {
        guard !isLayingDemoRealLines else { return }
        buildingPause = nil
        isPausedForEvent = false
        dropNightSkip()
        applyHeldSpeed()
        if world.clock.isPaused {
            logging(.resume) { $0.resume() }
        } else {
            logging(.pause) { $0.pause() }
        }
    }
}
