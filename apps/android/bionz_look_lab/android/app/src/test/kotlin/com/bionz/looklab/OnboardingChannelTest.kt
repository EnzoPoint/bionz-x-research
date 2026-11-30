package com.bionz.looklab

import android.app.Activity
import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The setup's saved answers: what the app read from the camera is kept as the app wrote it. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class OnboardingChannelTest {

    private class Answer : MethodChannel.Result {
        var value: Any? = null
        override fun success(result: Any?) {
            value = result
        }
        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) =
            throw AssertionError("$errorCode: $errorMessage")
        override fun notImplemented() = throw AssertionError("not implemented")
    }

    private val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    private val prefs = activity.getSharedPreferences("onboarding-test", Context.MODE_PRIVATE)
    private val channel = OnboardingChannel(activity) { prefs }

    private fun call(method: String, args: Map<String, Any?> = emptyMap()): Any? =
        Answer().also { channel.handle(MethodCall(method, args), it) }.value

    @Suppress("UNCHECKED_CAST")
    private fun state() = call("getSetupState") as Map<String, Any?>

    @Test
    fun theDetectedCameraIsKeptAndCleared() {
        assertNull(state()["detectedCamera"])
        val json = """{"wifi":{"source":"wifi","model":"ILCE-6400","build":"8.2.5.7","cameraId":"a6e41f02"}}"""
        call("setDetectedCamera", mapOf("camera" to json))
        assertEquals(json, state()["detectedCamera"])
        call("setDetectedCamera", mapOf("camera" to null))
        assertNull(state()["detectedCamera"])
    }
}
