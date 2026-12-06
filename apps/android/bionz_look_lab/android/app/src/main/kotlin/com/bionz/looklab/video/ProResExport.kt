package com.bionz.looklab.video

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Drives a [VideoFrameSink] over a whole clip: asks the developer for each frame,
 * reports progress, stops on cancel. Runs on the caller's (background) thread.
 *
 * The developer (decode, colour, look) only has to fill one RGB48 frame at a time;
 * the buffer is reused from frame to frame.
 */
object ProResExport {

    fun interface FrameSource {
        /** Fill [dst] (RGB48, native order, [ProResSettings.rgb48FrameBytes] bytes) with frame [index]. */
        fun fill(index: Int, dst: ByteBuffer)
    }

    /** The sound of one output frame, interleaved 16-bit samples ([ProResSettings.audioChannels] per frame). */
    fun interface AudioSource {
        fun samplesFor(frame: Int): ShortArray
    }

    sealed interface Outcome {
        data class Done(val frames: Long, val bytes: Long) : Outcome
        data object Cancelled : Outcome
        data class Failed(val message: String) : Outcome
    }

    /**
     * Write [frameCount] frames from [source] into [sink], then finish it.
     * [onProgress] gets (frames written, total) after each frame. [isCancelled] is
     * checked before each frame; on cancel or error the sink is aborted, so no
     * partial file is left behind. The sink is closed in every case.
     */
    fun run(
        sink: VideoFrameSink,
        settings: ProResSettings,
        frameCount: Int,
        source: FrameSource,
        isCancelled: () -> Boolean = { false },
        onProgress: (done: Int, total: Int) -> Unit = { _, _ -> },
        audio: AudioSource? = null,
    ): Outcome {
        require(audio == null || settings.audioRate > 0) { "sound given to a writer opened without a sound track" }
        require(frameCount > 0) { "a clip needs at least one frame" }
        sink.use {
            return try {
                val frame = ByteBuffer.allocateDirect(settings.rgb48FrameBytes).order(ByteOrder.nativeOrder())
                for (i in 0 until frameCount) {
                    if (isCancelled()) {
                        sink.abort()
                        return Outcome.Cancelled
                    }
                    frame.clear()
                    source.fill(i, frame)
                    sink.addRgb48(frame, settings.width * 3)
                    if (audio != null) {
                        val pcm = audio.samplesFor(i)
                        sink.addPcm16(pcm, pcm.size / settings.audioChannels)
                    }
                    onProgress(i + 1, frameCount)
                }
                if (isCancelled()) {
                    sink.abort()
                    return Outcome.Cancelled
                }
                sink.finish()
                Outcome.Done(sink.framesWritten, sink.bytesWritten)
            } catch (e: Exception) {
                sink.abort()
                Outcome.Failed(e.message ?: e.javaClass.simpleName)
            }
        }
    }
}
