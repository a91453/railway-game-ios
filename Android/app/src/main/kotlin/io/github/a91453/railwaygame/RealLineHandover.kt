package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.GameWorldEngine.GameWorld

/**
 * Decision 2214: takes a purchase worked out in Kotlin back to GameCore, which alone holds the
 * game. The world leaves as the save GameCore writes and returns as a save GameCore reads, so its
 * own checks stand between a purchase and the player's game, and the purchase is kept by the save
 * format there is. The world in play is only ever replaced by one GameCore has read whole.
 */
internal object RealLineHandover {
    enum class Refusal {
        /** Paused lines keep how they ran beside the save, bound to its very bytes: a changed save loses it. */
        PAUSED_LINES,

        /** The save holds something this build would not write back as it was. */
        SAVE_NOT_KEPT,

        /** GameCore did not take the world with the line bought. */
        NOT_TAKEN,
    }

    /** [error] when a rule of the game refused, [refusal] when the way there and back did. */
    class Refused(val refusal: Refusal? = null, val error: GameError? = null) : RuntimeException()

    class Opened(val world: GameWorld, private val envelope: JsonValue.Object) {
        /** The same save with [bought] for its world. */
        fun save(bought: GameWorld): ByteArray =
            MultiRegionJson.encode(JsonValue.Object(envelope.members + ("world" to GameWorldCodableEngine.encodeToJson(bought))))
                .encodeToByteArray()
    }

    /** `null` for a save of another version, or one that does not come back as it went in. */
    fun open(save: ByteArray): Opened? = try {
        val root = MultiRegionJson.parse(save.decodeToString()) as? JsonValue.Object
        val envelope = root?.let(SavedGameEngine::inspectEnvelope)
        if (root == null || envelope == null || envelope.plan.saveVersion != SavedGameEngine.CURRENT_VERSION) null
        else {
            val world = GameWorldCodableEngine.decode(envelope.worldJson)
            Opened(world, root).takeIf { GameWorldCodableEngine.encodeToJson(world) == envelope.worldJson }
        }
    } catch (_: Exception) {
        // Whatever it stumbled on (a decoding error is a checked one), this save is not one to write back.
        null
    }

    /** A copy of the native [world] to look at; the game itself is not touched. */
    fun read(world: Long, bridge: SaveBridge): Opened? = bridge.saveWorld(world)?.let(::open)

    /**
     * Runs [buy] on a copy of [world] and returns the native world holding what it returned, which
     * the caller owns, with [buy]'s own answer. Throws [Refused] and leaves [world] as it was.
     */
    fun <T> exchange(world: Long, bridge: SaveBridge, buy: (GameWorld) -> Pair<GameWorld, T>): Pair<Long, T> {
        val opened = read(world, bridge) ?: throw Refused(Refusal.SAVE_NOT_KEPT)
        if (bridge.suspendedExport(world) != null) throw Refused(Refusal.PAUSED_LINES)
        val (bought, answer) = try {
            buy(opened.world)
        } catch (refused: Refused) {
            throw refused
        } catch (_: Exception) {
            // Only the copy was being built on: the player's game goes on without the line.
            throw Refused(Refusal.NOT_TAKEN)
        }
        val taken = try {
            bridge.load(opened.save(bought))
        } catch (_: IllegalArgumentException) {
            0L
        }
        if (taken == 0L) throw Refused(Refusal.NOT_TAKEN)
        if (!bridge.hasMap(taken)) {
            bridge.free(taken)
            throw Refused(Refusal.NOT_TAKEN)
        }
        return taken to answer
    }
}
