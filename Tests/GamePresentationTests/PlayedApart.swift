import Foundation
@testable import GameCore

/// Decision 2457: a world played a minute at a time on a thread of its own,
/// while the tests of its class do the rest: whole days are minutes of one
/// core in a debug build. What `look` read off each minute is kept, so tests
/// that ask about several parts of the same days play them once. The minutes
/// are the ones a loop of `advance(ticks: 1)` plays, in the same order.
final class PlayedApart<Look: Sendable>: @unchecked Sendable {
    /// One minute: the clock before it and after it (seconds), and what was
    /// read off the world after it.
    struct Minute: Sendable {
        let before: Int64, now: Int64
        let look: Look
    }

    private let state = NSCondition()
    private var minutes: [Minute] = [], played: GameWorld, ended = false, failure: (any Error)?, unwanted = false

    /// Plays `world` until its clock is at `end` or past it.
    init(_ world: GameWorld, until end: Int64, look: @escaping @Sendable (_ world: GameWorld, _ before: Int64) throws -> Look) {
        played = world
        let thread = Thread { [self] in
            var world = world
            do {
                while world.clock.now.seconds < end, !state.withLock({ unwanted }) {
                    let before = world.clock.now.seconds
                    try world.advance(ticks: 1)
                    let minute = Minute(before: before, now: world.clock.now.seconds, look: try look(world, before))
                    state.withLock {
                        minutes.append(minute)
                        state.broadcast()
                    }
                }
                finish(world, nil)
            } catch {
                finish(world, error)
            }
        }
        // A debug build's stack: a thread's own half a megabyte is too little.
        thread.stackSize = 16 << 20
        thread.start()
    }

    private func finish(_ world: GameWorld, _ error: (any Error)?) {
        state.withLock {
            played = world
            failure = error
            ended = true
            state.broadcast()
        }
    }

    /// The minutes that began before `time`, waited for.
    func minutes(before time: Int64) throws -> [Minute] {
        try state.withLock {
            while !ended, (minutes.last?.now ?? .min) < time { state.wait() }
            if let failure { throw failure }
            return minutes.filter { $0.before < time }
        }
    }

    /// Every minute and the world after the last, waited for.
    func all() throws -> (minutes: [Minute], world: GameWorld) {
        try state.withLock {
            while !ended { state.wait() }
            if let failure { throw failure }
            return (minutes, played)
        }
    }

    /// Stops at the next minute, unless it has ended: for a class's
    /// `tearDown()`, when only tests that did not ask for it were run.
    func callOff() {
        state.withLock {
            unwanted = true
            while !ended { state.wait() }
        }
    }
}
