package com.bionz.looklab.video

import com.bionz.looklab.rawvideo.ClipAudio
import com.bionz.looklab.rawvideo.RawVideoNative
import com.bionz.looklab.rawvideo.ViewClock
import com.bionz.looklab.rawvideo.RawVideoExport
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Opt-in end-to-end run on real RawLive clips (kept out of git): the Gallery's ProRes path as
 * VideoRawChannel drives it (RawVideoEngineAdapter.open, ProResExport.run over the timeline with the
 * clip's sound), the frames handed to this machine's ffmpeg (prores_ks, as the app's FFmpeg build) and the
 * sound muxed next to them, plus the adapter's DNG sequence on request.
 *
 *   gradle :app:testDebugUnitTest --tests '*RawLiveReconstructionTest' \
 *     -DrawLiveClips=<clip dir>[,<clip dir>...] -DrawLiveOut=<dir> [-DrawLiveDng=<clip folder name>]
 *
 * Writes <out>/<parent>_<clip>.mov and <parent>_<clip>.txt (what the timeline and the sound did).
 */
class RawLiveReconstructionTest {

    /** RGB48 frames to an ffmpeg ProRes 422 HQ encode; the sound kept apart and muxed at the end. */
    private class FfmpegSink(private val out: File, private val s: ProResSettings) : VideoFrameSink {
        private val video = File(out.parentFile, out.nameWithoutExtension + ".video.mov")
        private val pcm = File(out.parentFile, out.nameWithoutExtension + ".pcm")
        private val proc = ProcessBuilder(
            "ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb48le", "-s", "${s.width}x${s.height}",
            "-r", "${s.fpsNum}/${s.fpsDen}", "-i", "-", "-c:v", "prores_ks", "-profile:v", "3",
            "-pix_fmt", "yuv422p10le", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
            video.absolutePath,
        ).redirectErrorStream(true).redirectOutput(ProcessBuilder.Redirect.INHERIT).start()
        private val pipe: OutputStream = proc.outputStream.buffered(1 shl 20)
        private val sound = if (s.audioRate > 0) pcm.outputStream().buffered(1 shl 16) else null
        private val row = ByteArray(s.width * 6)
        override var framesWritten = 0L
        override val bytesWritten get() = out.length()

        override fun addRgb48(frame: ByteBuffer, strideValues: Int) {
            val b = frame.duplicate().order(ByteOrder.nativeOrder())
            for (y in 0 until s.height) {
                b.position(y * strideValues * 2)
                b.get(row)
                pipe.write(row)
            }
            framesWritten++
        }

        override fun addPcm16(samples: ShortArray, frames: Int) {
            val bb = ByteBuffer.allocate(samples.size * 2).order(ByteOrder.LITTLE_ENDIAN)
            bb.asShortBuffer().put(samples)
            sound!!.write(bb.array())
        }

        override fun finish() {
            pipe.close()
            check(proc.waitFor() == 0) { "ffmpeg failed" }
            sound?.close()
            val cmd = mutableListOf("ffmpeg", "-v", "error", "-y", "-i", video.absolutePath)
            if (sound != null) cmd += listOf("-f", "s16le", "-ar", "${s.audioRate}", "-ac", "${s.audioChannels}", "-i", pcm.absolutePath)
            cmd += listOf("-c:v", "copy")
            if (sound != null) cmd += listOf("-c:a", "pcm_s16le")
            cmd += out.absolutePath
            check(ProcessBuilder(cmd).inheritIO().start().waitFor() == 0) { "ffmpeg mux failed" }
            video.delete()
            pcm.delete()
        }

        override fun abort() {
            runCatching { pipe.close() }
            proc.destroy()
            video.delete(); pcm.delete(); out.delete()
        }

        override fun close() {}
    }

    @Test
    fun reconstructsRealClips() {
        val clips = System.getProperty("rawLiveClips").orEmpty().split(',').filter { it.isNotBlank() }.map(::File)
        val outDir = System.getProperty("rawLiveOut").orEmpty()
        assumeTrue("set -DrawLiveClips and -DrawLiveOut", clips.isNotEmpty() && outDir.isNotEmpty())
        assumeTrue("libbionz_raw not built for this machine", RawVideoNative.isAvailable)
        val out = File(outDir).apply { mkdirs() }
        val dngFor = System.getProperty("rawLiveDng").orEmpty()
        val adapter = RawVideoEngineAdapter()
        for (dir in clips) {
            val name = "${dir.parentFile.name}_${dir.name}"
            val listing = RawClip(ClipRoot.RAWLIVE, dir.name, dir.listFiles()!!.map { ClipFile(it.name, it.length()) })
            adapter.open(dir, listing).use { local ->
                val tl = local.timeline!!
                val (w, h) = RawVideoExport.outputSize(local.width, local.height)
                val settings = ProResSettings(
                    width = w, height = h, fpsNum = local.fpsNum, fpsDen = local.fpsDen, profile = ProResProfile.HQ_422,
                    audioRate = local.audio?.sampleRate ?: 0, audioChannels = local.audio?.channels ?: 0,
                )
                val mov = File(out, "$name.mov")
                val t0 = System.nanoTime()
                val outcome = ProResExport.run(
                    FfmpegSink(mov, settings), settings, local.frames,
                    { i, dst -> adapter.fillRgb48(local, i, DevelopParams(), settings.width, settings.height, dst) },
                    audio = local.audio?.let { a -> ProResExport.AudioSource { a.samplesFor(it) } },
                )
                assertTrue("$name: $outcome", outcome is ProResExport.Outcome.Done)
                val info = local.engine!!.info
                File(out, "$name.txt").writeText(buildString {
                    appendLine("clip: ${dir.path}")
                    appendLine("stored frame: ${local.width} x ${local.height}, ProRes 422 HQ ${w} x ${h} at ${local.fpsNum}/${local.fpsDen}")
                    appendLine("views in the RLF tables: ${info.frames.size}, whole: ${info.completeFrames}, lost (lost_before sum): ${info.lostFrames}")
                    appendLine("sequence ${info.frames.first().sequence}..${info.frames.last().sequence}, capture span ${"%.3f".format((info.frames.last().timeUs - info.frames.first().timeUs) / 1e6)} s")
                    appendLine("output frames: ${tl.sources.size} (${"%.3f".format(tl.sources.size * local.fpsDen / local.fpsNum.toDouble())} s), held: ${tl.filled}, views left out: ${tl.dropped}")
                    val clock = ViewClock.read(dir)
                    appendLine("view times: " + (clock?.let { c ->
                        "V66 RL66, id4 clock ${c.id4.values.count { it }}, worker time ${c.id4.values.count { !it }}"
                    } ?: "before V66 (worker collection time, CaptureTimes.estimate)"))
                    appendLine("sound: " + (local.audio?.let { "${it.sampleRate} Hz x ${it.channels}" } ?: "none"))
                    val side = ClipAudio.load(dir, 0)?.sidecar
                    if (side != null) appendLine("sound table: ${side.sync.size} entries, " + when {
                        side.approximate -> "no usable AUDIO.RLA (stream read from the clip start)"
                        side.closed -> "closed (END entry)"
                        else -> "no END entry (clip not closed): whole stream played"
                    })
                    appendLine("encode: ${"%.1f".format((System.nanoTime() - t0) / 1e9)} s")
                })
                if (dngFor == dir.name) {
                    val dng = File(out, "${name}_dng")
                    adapter.export(local, "dng", DevelopParams(), dng, { false }) { _, _ -> }
                    assertEquals(tl.sources.size, dng.listFiles { f -> f.name.endsWith(".dng") }!!.size)
                }
            }
        }
    }
}
