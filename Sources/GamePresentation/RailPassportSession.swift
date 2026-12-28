import Foundation
import GameCore

// Decision 2322: where a game fills the railway passport: a passenger train's
// call at a real station, with the station stamps at midnight, and a
// postcard taken in the photo mode.

extension GameLauncher {
    var railPassportStore: RailPassportStore { RailPassportStore(beside: stationStamps) }

    /// Whether what is done in `session` counts: as a station stamp does,
    /// and not in another company's network looked at.
    public func fillsRailPassport(_ session: GameSession) -> Bool {
        session.collectsStationStamps && !isLookingAtSharedNetwork
    }

    /// Reads the passport before it is first added to or shown over the
    /// map. The stations of the station stamps from before there was a
    /// passport are brought in without a word: that is no news.
    public func openRailPassport(for session: GameSession) {
        guard !isRailPassportOpen, fillsRailPassport(session) else { return }
        let earlier = session.railways.map { RailPassportStationMapper.progress(of: stationStamps.stamps, railways: $0) }
        let opened = railPassportStore.open(adding: earlier ?? RailPassportProgress())
        railPassport = railPassport.merging(opened.progress)
        // Asked again until the real railways are read, for those stations.
        isRailPassportOpen = session.railways != nil
        if opened.notice == .startedAgain { session.noteRailPassport(.startedAgain) }
    }

    /// Counts the calls passenger trains made yesterday at `stations`
    /// (``StationStamps/served(in:)``) for their cities' stamps.
    func noteRailPassportCalls(at stations: [Station], of session: GameSession, railways: RealRailways) {
        guard fillsRailPassport(session) else { return }
        let calls = RailPassportStationMapper.progress(callingAt: stations, in: session.world, railways: railways)
        guard let saved = keepInRailPassport(calls) else { return }
        session.noteRailPassport(saved.events, saysSo: true)
    }

    /// Keeps the postcards of a picture just taken; `nil` when they were
    /// all in the passport, or the game fills none.
    public func keepPostcards(_ capture: RailPassportPhotoEvaluator.Capture, of session: GameSession) -> RailPassportStore.SaveResult? {
        guard fillsRailPassport(session),
              let saved = keepInRailPassport(RailPassportProgress(postcards: Set(capture.postcards.map(\.id)))) else { return nil }
        session.noteRailPassport(saved.events, saysSo: false)
        return saved
    }

    /// Adds `progress` to the passport and its file; `nil` when it holds it
    /// all already, as on most days.
    private func keepInRailPassport(_ progress: RailPassportProgress) -> RailPassportStore.SaveResult? {
        guard !railPassport.holds(progress) else { return nil }
        let saved = railPassportStore.save(progress)
        // What could not be written now is tried again the next time.
        if saved.status != .failed { railPassport = railPassport.merging(saved.progress) }
        return saved
    }
}

extension GameSession {
    /// Says that a city's stamp, a region or the whole passport was
    /// completed: an item each in the news log and, when `saysSo`, the last
    /// of them, the rarest, on the status line. A station visited is its
    /// own stamp's news; a postcard is the photo mode's.
    func noteRailPassport(_ events: [RailPassportEvent], saysSo: Bool) {
        let lines = events.filter(\.isMilestone)
        for event in lines {
            news.add(day: world.clock.now.seconds / GameTime.secondsPerDay, .achievement) { RailPassportPresenter.text(of: event, in: $0) }
        }
        guard saysSo, let last = lines.last else { return }
        isMessageKeptOutOfNews = true
        message = StatusMessage(kind: .success, text: RailPassportPresenter.text(of: last, in: language))
        isMessageKeptOutOfNews = false
    }

    func noteRailPassport(_ notice: RailPassportStore.Notice) {
        news.add(day: world.clock.now.seconds / GameTime.secondsPerDay, .achievement) { RailPassportPresenter.text(of: notice, in: $0) }
    }
}
