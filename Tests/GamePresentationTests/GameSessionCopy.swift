import Foundation
@testable import GameCore
@testable import GamePresentation

extension GameSession {
    /// Decision 2435: another session on the same world, that goes on
    /// apart from this one: a line bought on it is laid and priced from
    /// the same things (``realLineLaying``) as on this one. For tests
    /// that go on from one purchase in several ways; what a screen shows
    /// (its selection, news, messages) begins anew.
    func copy() -> GameSession {
        let copy = GameSession(world: world, language: language)
        copy.railways = railways
        copy.population = population
        copy.places = places
        copy.water = water
        copy.coverage = coverage
        copy.heights = heights
        copy.sharesCorridors = sharesCorridors
        copy.depotsOnRealTracks = depotsOnRealTracks
        // Last: what opening a session or handing it the railways does to
        // a world has been done to this one when it was due.
        copy.world = world
        // Worked out from the railways and the map alone, each with the key
        // it holds for.
        copy.realRailwayTracesMemo = realRailwayTracesMemo
        copy.buyableRealLinesMemo = buyableRealLinesMemo
        return copy
    }

    /// Decision 2435: this session, to be kept for several tests to look
    /// at or copy. The run ahead to the night's end that its last command
    /// asked for (``NightSkip``) is called off: once a test lets the main
    /// actor go it would run a whole country's trains on a background
    /// thread, whose half a megabyte of stack a debug build overflows.
    func kept() -> GameSession {
        cancelNightSkipLookAhead()
        return self
    }

    /// To be called once a class has let its games go: every run ahead
    /// asked for on them still waits for the main actor with a copy of its
    /// world, more than a gigabyte in all after Kansai's stations. Each
    /// finds its game gone and ends.
    static func letWaitingRunsAheadEnd() {
        // After all of them: the least urgent, and half a second more, which
        // letting go of that many worlds can take.
        var ended = false
        Task(priority: .background) { ended = true }
        let latest = Date(timeIntervalSinceNow: 10)
        while !ended, Date() < latest { _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01)) }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
    }
}
