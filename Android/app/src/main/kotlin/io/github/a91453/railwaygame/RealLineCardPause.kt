package io.github.a91453.railwaygame

/**
 * Decision 1938: the game stands still while the player looks at what real lines
 * cost, as iOS's `buildingPause` for its purchase card (decision 1932). On Android
 * the prices and the buy buttons are the build panel itself, so that is the card.
 *
 * It remembers the speed it stopped, and only that: a game already paused stays
 * paused, and once the player chooses a speed with the card open, closing it
 * changes nothing. Pure Kotlin; [GameSession] holds the one there is.
 */
internal class RealLineCardPause {
    private var isOpen = false
    private var resumesTo: Speed? = null

    /** The card opened or closed with the game at [current]: the speed it runs at from now. */
    fun cardChanged(open: Boolean, current: Speed): Speed {
        if (open == isOpen) return current
        isOpen = open
        if (open) {
            if (current == Speed.PAUSED) return current
            resumesTo = current
            return Speed.PAUSED
        }
        return (resumesTo ?: current).also { resumesTo = null }
    }

    /** The player set the speed (a pause too): theirs stands when the card closes. */
    fun playerChoseSpeed() {
        resumesTo = null
    }
}
