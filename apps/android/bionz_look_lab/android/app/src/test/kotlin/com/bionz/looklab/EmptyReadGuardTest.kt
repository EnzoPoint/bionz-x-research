package com.bionz.looklab

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** One empty card read never empties the gallery alone; a second one in a row does. */
class EmptyReadGuardTest {
    private val cam = "a6400test"

    @Test
    fun aFirstEmptyReadOfACardWithFilesMarksNothingGone() {
        val guard = EmptyReadGuard()
        assertFalse("card out, or not mounted yet", guard.mayMarkGone(cam, listed = 0, onCard = 120))
        assertTrue("still empty on the next read: a formatted card", guard.mayMarkGone(cam, listed = 0, onCard = 120))
    }

    @Test
    fun aReadThatListsFilesIsTrustedAndClearsAPendingEmptyRead() {
        val guard = EmptyReadGuard()
        assertTrue(guard.mayMarkGone(cam, listed = 5, onCard = 120))
        assertFalse(guard.mayMarkGone(cam, listed = 0, onCard = 120))
        // The card came back: the next empty read is a first one again.
        assertTrue(guard.mayMarkGone(cam, listed = 120, onCard = 120))
        assertFalse(guard.mayMarkGone(cam, listed = 0, onCard = 120))
    }

    @Test
    fun anEmptyReadWithNothingOnTheCardIsTrusted() {
        assertTrue(EmptyReadGuard().mayMarkGone(cam, listed = 0, onCard = 0))
    }

    @Test
    fun anotherCamerasEmptyReadDoesNotConfirm() {
        val guard = EmptyReadGuard()
        assertFalse(guard.mayMarkGone("other", listed = 0, onCard = 3))
        assertFalse(guard.mayMarkGone(cam, listed = 0, onCard = 120))
    }
}
