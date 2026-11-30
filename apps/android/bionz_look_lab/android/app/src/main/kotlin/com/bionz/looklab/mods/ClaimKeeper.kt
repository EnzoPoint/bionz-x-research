package com.bionz.looklab.mods

/**
 * When the camera's USB interface goes back to Android: when the app closes
 * for good, at once if nothing runs, else when the last USB work ends (an
 * install keeps the claim it needs). A recreated or new activity keeps it.
 */
class ClaimKeeper {
    private var running = 0
    private var closed = false

    @Synchronized
    fun workStarted() {
        running++
    }

    /** True when the interface should now be released. */
    @Synchronized
    fun workEnded(): Boolean {
        running = maxOf(0, running - 1)
        return closed && running == 0
    }

    /** The activity finished for good; true when the interface can be released now. */
    @Synchronized
    fun activityClosed(): Boolean {
        closed = true
        return running == 0
    }

    /** The activity is being recreated (rotation, folding): keep everything. */
    @Synchronized
    fun activityRecreated() {
        closed = false
    }

    /** A new activity is on screen. */
    @Synchronized
    fun activityAttached() {
        closed = false
    }
}
