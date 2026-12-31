package io.github.a91453.railwaygame

import java.util.concurrent.ConcurrentHashMap

// Decision 2005: the room downloads leave each other, 3D packs' and base maps'
// alike. Plain Kotlin.

/** Too little room to begin: [requiredBytes] must be free, always more than [availableBytes]. */
internal data class PackSpaceShortage(val requiredBytes: Long, val availableBytes: Long)

/**
 * What the downloads under way have still to write, so that a new one is begun
 * only where there is room for them all. Give one ledger to every coordinator
 * that writes to the same disk ([RegionalM3daPackCoordinator],
 * [RegionalBasemapPackCoordinator]) and each counts the others' downloads; a
 * coordinator given none counts its own only. May be used from any thread.
 */
internal class PackSpaceReservationLedger {
    /** No lock to read or leave it: whoever ends a download never waits for another's look at the disk. */
    private val shares: MutableSet<Share> = ConcurrentHashMap.newKeySet()

    /** Held while the free space is read and a share of it is set aside, so that no two are given the same room. */
    private val checking = Any()

    /** One download's part of the disk. It counts from [setAside] to [release]. */
    inner class Share {
        /** What the download has still to write, as far as is known. */
        @Volatile
        var bytesToCome = 0L

        /**
         * Sets [neededBytes] aside. Not done, and why, when the disk has not room
         * for them, for what the other shares have still to write and for
         * [headroomBytes], which the saves and the system are left. `null` when
         * it is done, and when [space] does not say: a full disk then ends the
         * download by itself.
         */
        fun setAside(neededBytes: Long, headroomBytes: Long, space: StorageSpaceProbe): PackSpaceShortage? = synchronized(checking) {
            // Before the free space, so that what they write meanwhile is counted twice, not left out.
            val others = shares.sumOf { if (it === this) 0L else it.bytesToCome }
            val required = neededBytes + others + headroomBytes
            val available = runCatching { space.availableBytes() }.getOrDefault(-1L)
            if (available in 0L until required) return PackSpaceShortage(required, available)
            bytesToCome = neededBytes
            shares += this
            return null
        }

        /** Its download is over, however it ended. */
        fun release() {
            shares -= this
        }
    }
}
