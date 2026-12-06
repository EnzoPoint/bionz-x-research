package com.bionz.looklab.rawvideo

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32

class ClipAudioException(message: String) : Exception(message)

/** One row of the RawLive sound sync table (AUDIO.RLA, 32 bytes at 64 + 32 i). */
data class AudioSync(
    /** Worker clock (same clock as the RLF frames' timeUs) when Sony's write position was read. */
    val timeUs: Long,
    /** Bytes Sony had written into its ring since the clip's reference point. */
    val sonyAbs: Long,
    /** Offset in the clip's audio stream where the byte Sony wrote at [sonyAbs] lands. */
    val pcmOff: Long,
    val flags: Int,
    /** Raw write position registers read at that moment: channel 0 (followed) and channel 1 (0x3C00 behind on the A6400). */
    val ch0Wp: Long = 0,
    val ch1Wp: Long = 0,
) {
    val isGap: Boolean get() = flags and FLAG_GAP != 0

    companion object {
        const val FLAG_START = 0x1
        const val FLAG_GAP = 0x2
        const val FLAG_END = 0x4
    }
}

/**
 * The sidecar AUDIO.RLA written by the RawLive sound module (video-raw/audio/rl-son/rl_son.h on the camera side):
 * what the ring looked like, the byte rate measured on the camera, and the sync table. Refused: wrong magic,
 * another version, a CRC that does not match, a table that does not fit.
 */
data class RlaSidecar(
    val flags: Int,
    val channel: Int,
    val ringBase: Long,
    val ringSize: Long,
    /** Bytes per second measured by the camera (192000 = 48 kHz, 2 channels, 16 bits). */
    val rateBps: Int,
    val sampleRate: Int,
    val channels: Int,
    val bits: Int,
    val pcmBytes: Long,
    val lostBytes: Long,
    /** 0 = one AUDIO.PCM, 1 = A0000000.PCM, A0000001.PCM... in order. */
    val mode: Int,
    val chunks: Int,
    val sync: List<AudioSync>,
) {
    val stoppedEarly: Boolean get() = flags and STOP_FLAGS != 0

    /**
     * The table has its END entry: the clip closed and [pcmBytes] is the final size. Without it (V63+ rewrite
     * AUDIO.RLA every 2 s during the clip, a crash keeps the last copy) [pcmBytes] is the size at that copy and the
     * stream may hold up to 2 s more.
     */
    val closed: Boolean get() = sync.any { it.flags and AudioSync.FLAG_END != 0 }

    /** Made by the app for a sound stream without its AUDIO.RLA ([assumed]): the sync is a guess. */
    val approximate: Boolean get() = flags and FLAG_ASSUMED != 0

    /** Bytes of one sample frame (all channels). */
    val frameBytes: Int get() = channels * bits / 8

    companion object {
        const val MAGIC = 0x31414C52 // "RLA1"
        const val VERSION = 1
        const val HEADER = 64
        const val ENTRY = 32
        const val MAX_ENTRIES = 1 shl 16
        const val FLAG_OVERRUN = 0x8
        /** Not a camera flag (the module uses bits 0..9, 14, 15): set on the sidecar [assumed] makes. */
        const val FLAG_ASSUMED = 0x10000

        /**
         * A sidecar for an AUDIO.PCM whose AUDIO.RLA was never written (the mod writes it when the clip closes,
         * so a crash leaves the stream alone): the module's expected format (48 kHz, 16-bit stereo, 192000 B/s)
         * and stream byte 0 at worker time [startUs], the clip start (sound starts a few ms after it: 6.5 ms
         * on C0008, whose AUDIO.RLA exists).
         */
        fun assumed(startUs: Long, pcmBytes: Long): RlaSidecar {
            val rate = 192_000
            val endUs = startUs + pcmBytes * 1_000_000 / rate
            return RlaSidecar(
                flags = FLAG_ASSUMED, channel = 0, ringBase = 0, ringSize = 0, rateBps = rate, sampleRate = 48_000,
                channels = 2, bits = 16, pcmBytes = pcmBytes, lostBytes = 0, mode = 0, chunks = 0,
                sync = listOf(
                    AudioSync(startUs, 0, 0, AudioSync.FLAG_START),
                    AudioSync(endUs, pcmBytes, pcmBytes, AudioSync.FLAG_END),
                ),
            )
        }
        /** Fault, not moving, bad ring, lost lock, card error, odd rate, position outside the ring. */
        const val STOP_FLAGS = 0x1 or 0x2 or 0x4 or 0x10 or 0x20 or 0x40 or 0x80

        fun parse(data: ByteArray): RlaSidecar {
            if (data.size < HEADER) throw ClipAudioException("AUDIO.RLA shorter than its header")
            val b = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
            fun u32(at: Int): Long = b.getInt(at).toLong() and 0xFFFFFFFFL
            if (b.getInt(0) != MAGIC) throw ClipAudioException("not an RLA file")
            if (b.getInt(4) != VERSION) throw ClipAudioException("unknown RLA version ${u32(4)}: this clip comes from a newer mod")
            if (b.getInt(8) != HEADER) throw ClipAudioException("unexpected RLA header size")
            val n = u32(52)
            if (n > MAX_ENTRIES || HEADER + n * ENTRY > data.size) throw ClipAudioException("RLA table does not fit")
            val crc = CRC32().apply {
                update(data, 0, 60)
                update(data, HEADER, (n * ENTRY).toInt())
            }.value
            if (crc != u32(60)) throw ClipAudioException("RLA CRC does not match")
            val sync = (0 until n.toInt()).map { i ->
                val e = HEADER + ENTRY * i
                AudioSync(b.getLong(e), b.getLong(e + 8), u32(e + 16), b.getInt(e + 20), u32(e + 24), u32(e + 28))
            }
            val rate = u32(28).toInt()
            // The ring format is not read on the camera: 384000 B/s would mean 32-bit samples (V34, SONDE-SON).
            val bits = if (rate in 300_000..450_000) 32 else u32(40).toInt()
            val word = u32(56)
            return RlaSidecar(
                flags = u32(12).toInt(), channel = u32(16).toInt(), ringBase = u32(20), ringSize = u32(24),
                rateBps = rate, sampleRate = u32(32).toInt(), channels = u32(36).toInt(), bits = bits,
                pcmBytes = u32(44), lostBytes = u32(48), mode = (word and 0xFF).toInt(),
                chunks = (word shr 16 and 0xFFFF).toInt(), sync = sync,
            )
        }
    }
}

/**
 * A RawLive clip's sound: the stored stream (AUDIO.PCM or the A*.PCM chunks) and its sync table, rendered as
 * 16-bit PCM aligned to video frames. Read-only: nothing is written next to the clip.
 *
 * Sony time to stream offset: Sony's byte count against the worker clock is a straight line (the audio crystal);
 * it is fitted over the sync table, then each segment between GAP entries gives the stream offset. Bytes the
 * camera could not keep (gaps, before the first stored byte, after the last) come out as silence.
 */
class ClipAudio private constructor(
    val sidecar: RlaSidecar,
    private val files: List<File>,
) {
    val sampleRate: Int get() = sidecar.sampleRate
    val channels: Int get() = sidecar.channels

    private val fileStarts: LongArray = LongArray(files.size + 1).also { s ->
        files.forEachIndexed { i, f -> s[i + 1] = s[i] + f.length() }
    }
    /** Stream bytes to play: the table's count once the clip closed, else what the files hold (see [RlaSidecar.closed]). */
    val storedBytes: Long get() = if (sidecar.closed) minOf(fileStarts.last(), sidecar.pcmBytes) else fileStarts.last()

    /**
     * Byte rate for a table too short to fit: the camera's measure, or the stream format's own rate when the
     * module stopped before measuring it (rate 0, C0021 of V67). A zero slope would read the same bytes at every
     * time, so each video frame would repeat the clip's first 42 ms.
     */
    private val nominalBps: Double = (sidecar.rateBps.takeIf { it > 0 } ?: (sidecar.sampleRate * sidecar.frameBytes)).toDouble()

    /** Sony bytes per microsecond and the line's offset, least squares over the sync table. */
    private val line: Pair<Double, Double> = run {
        val s = sidecar.sync.filter { !it.isGap }   // a GAP entry's time is not its position's time
        if (s.size < 2) {
            Pair(nominalBps / 1e6, s.firstOrNull()?.let { it.sonyAbs - it.timeUs * nominalBps / 1e6 } ?: 0.0)
        } else {
            val n = s.size.toDouble()
            val t0 = s[0].timeUs
            val mx = s.sumOf { (it.timeUs - t0).toDouble() } / n
            val my = s.sumOf { it.sonyAbs.toDouble() } / n
            var sxx = 0.0
            var sxy = 0.0
            for (e in s) {
                val x = (e.timeUs - t0) - mx
                sxx += x * x
                sxy += x * (e.sonyAbs - my)
            }
            val slope = if (sxx > 0) sxy / sxx else nominalBps / 1e6
            Pair(slope, my - slope * (mx + t0))
        }
    }

    /** Sony byte count at worker time [timeUs]. */
    fun sonyAbsAt(timeUs: Double): Double = line.second + line.first * timeUs

    /** A mapping segment: from Sony byte [start] on, stream offset = Sony byte + [shift]; [lostFrom]..[start) lost. */
    private class Segment(val start: Long, val shift: Long, val lostFrom: Long)

    private val segments: List<Segment> = run {
        val out = ArrayList<Segment>()
        val first = sidecar.sync.firstOrNull()
        out.add(Segment(Long.MIN_VALUE, first?.let { it.pcmOff - it.sonyAbs } ?: 0L, Long.MIN_VALUE))
        for (e in sidecar.sync) {
            if (!e.isGap) continue
            val shift = e.pcmOff - e.sonyAbs
            val lost = (out.last().shift - shift).coerceAtLeast(0)
            out.add(Segment(e.sonyAbs, shift, e.sonyAbs - lost))
        }
        out
    }

    /** Stream offset of Sony byte [sonyAbs], or null when the camera lost it (a gap). */
    fun pcmOffsetOf(sonyAbs: Long): Long? {
        val k = segments.indexOfLast { it.start <= sonyAbs }
        val next = segments.getOrNull(k + 1)
        if (next != null && sonyAbs >= next.lostFrom) return null
        return sonyAbs + segments[k].shift
    }

    /** First segment boundary (start of a lost range or of a new mapping) after Sony byte [a], or null. */
    private fun nextBoundary(a: Long): Long? =
        segments.flatMap { listOf(it.lostFrom, it.start) }.filter { it > a && it != Long.MIN_VALUE }.minOrNull()

    /**
     * [sampleCount] interleaved 16-bit sample frames starting at worker time [startUs] (plus [delayUs], the fixed
     * microphone delay, 0 until a clap test measures it). 32-bit rings are cut to their top 16 bits.
     */
    fun render(startUs: Double, sampleCount: Int, delayUs: Long = 0): ShortArray {
        val out = ShortArray(sampleCount * channels)
        if (sampleCount <= 0) return out
        val fb = sidecar.frameBytes
        // Byte position of the first sample, on a sample frame boundary of Sony's stream.
        var abs = Math.round(sonyAbsAt(startUs + delayUs) / fb) * fb
        val bytesPer = 2 * channels
        val buf = ByteArray(fb * 4096)
        var done = 0
        while (done < sampleCount) {
            val n = minOf(4096, sampleCount - done)
            readStream(abs, buf, n * fb)
            val bb = ByteBuffer.wrap(buf).order(ByteOrder.LITTLE_ENDIAN)
            for (i in 0 until n) for (c in 0 until channels) {
                out[(done + i) * channels + c] = if (fb == bytesPer) bb.getShort(i * fb + 2 * c)
                else (bb.getInt(i * fb + 4 * c) shr 16).toShort()
            }
            done += n
            abs += n.toLong() * fb
        }
        return out
    }

    /** Sony bytes [abs, abs + len) into [dst], zeros where the stream has nothing (gap, before, after). */
    private fun readStream(abs: Long, dst: ByteArray, len: Int) {
        java.util.Arrays.fill(dst, 0, len, 0)
        var i = 0
        while (i < len) {
            val a = abs + i
            val off = pcmOffsetOf(a)
            // Inside one segment the mapping is linear: find how far it stays so.
            val nb = nextBoundary(a)
            val run = if (nb == null) len - i else minOf((len - i).toLong(), nb - a).toInt()
            if (off == null) {
                // lost by the camera: silence
            } else if (off >= 0 && off < storedBytes) {
                val n = minOf(run.toLong(), storedBytes - off).toInt()
                readAt(off, dst, i, n)
            } else if (off < 0) {
                // before the stream: leave silence up to where it starts
                val skip = minOf(run.toLong(), -off).toInt()
                if (skip < run) readAt(0, dst, i + skip, minOf((run - skip).toLong(), storedBytes).toInt())
            }
            i += run
        }
    }

    private fun readAt(off: Long, dst: ByteArray, at: Int, len: Int) {
        var o = off
        var d = at
        var left = len
        while (left > 0) {
            val k = fileStarts.indexOfLast { it <= o }.coerceAtMost(files.size - 1)
            if (k < 0) return
            val inFile = o - fileStarts[k]
            val n = minOf(left.toLong(), files[k].length() - inFile).toInt()
            if (n <= 0) return
            RandomAccessFile(files[k], "r").use { f ->
                f.seek(inFile)
                f.readFully(dst, d, n)
            }
            o += n; d += n; left -= n
        }
    }

    companion object {
        const val SIDECAR = "AUDIO.RLA"
        const val STREAM = "AUDIO.PCM"
        private val CHUNK = Regex("A\\d{7}\\.PCM", RegexOption.IGNORE_CASE)

        /**
         * The clip's sound, or null when the folder has none (older mods, sound off) or it cannot be used. An
         * AUDIO.PCM without its AUDIO.RLA (the clip crashed) is read with [RlaSidecar.assumed] from
         * [fallbackStartUs] when given, else left out.
         */
        private fun withoutSidecar(clipDir: File, fallbackStartUs: Long?): ClipAudio? {
            val pcm = clipDir.listFiles()?.firstOrNull { it.name.equals(STREAM, ignoreCase = true) }
            if (fallbackStartUs == null || pcm == null || pcm.length() < 4) return null
            return ClipAudio(RlaSidecar.assumed(fallbackStartUs, pcm.length() and 3L.inv()), listOf(pcm))
        }

        fun load(clipDir: File, fallbackStartUs: Long? = null): ClipAudio? {
            val side = clipDir.listFiles()?.firstOrNull { it.name.equals(SIDECAR, ignoreCase = true) }
            if (side == null) return withoutSidecar(clipDir, fallbackStartUs)
            val rla = try {
                RlaSidecar.parse(side.readBytes())
            } catch (_: ClipAudioException) {
                // torn by a crash in the middle of its periodic rewrite: read the stream as if it were missing
                return withoutSidecar(clipDir, fallbackStartUs)
            }
            if (rla.pcmBytes == 0L || rla.channels !in 1..8 || rla.sampleRate <= 0 || rla.bits !in setOf(16, 32)) return null
            val files = if (rla.mode == 0) {
                listOfNotNull(clipDir.listFiles()?.firstOrNull { it.name.equals(STREAM, ignoreCase = true) })
            } else {
                clipDir.listFiles()?.filter { CHUNK.matches(it.name) }?.sortedBy { it.name.uppercase() }.orEmpty()
            }
            if (files.isEmpty()) return null
            return ClipAudio(rla, files)
        }
    }
}

/**
 * The export's sound: [ClipAudio] cut to the video timeline. Output frame n starts at [videoStartUs] +
 * n x frame duration (the timeline repeats a frame for each lost one, so it keeps real time), and audio sample
 * k at [videoStartUs] + k / sampleRate.
 */
class TimelineAudio(
    private val audio: ClipAudio,
    private val videoStartUs: Double,
    private val rate: FrameRate,
    private val delayUs: Long = 0,
) {
    val sampleRate: Int get() = audio.sampleRate
    val channels: Int get() = audio.channels

    /** Samples that belong before output frame [frame] (exact: frame x sampleRate x den / num, rounded down). */
    fun samplesBefore(frame: Int): Long = frame.toLong() * sampleRate * rate.den / rate.num

    /** Interleaved samples for output frame [frame] alone. */
    fun samplesFor(frame: Int): ShortArray {
        val from = samplesBefore(frame)
        val count = (samplesBefore(frame + 1) - from).toInt()
        return audio.render(videoStartUs + from * 1e6 / sampleRate, count, delayUs)
    }

    companion object {
        /**
         * The sound of [clipDir] for [timeline], or null when the clip has none. The video start is the timeline's
         * start on the worker clock: the RLF tables' absolute times give the origin of ClipInfo's times.
         */
        fun of(clipDir: File, info: ClipInfo, timeline: Timeline, rate: FrameRate, delayUs: Long = 0): TimelineAudio? {
            if (info.kind != ClipKind.RAWLIVE || timeline.sources.isEmpty()) return null
            val clock = clipClock(clipDir) ?: return null
            val audio = ClipAudio.load(clipDir, clock.clipStartUs) ?: return null
            return TimelineAudio(audio, clock.firstFrameUs + timeline.startUs.toDouble(), rate, delayUs)
        }

        /**
         * Worker time of the timeline's first frame: ClipInfo's times start at the clip's first frame (lowest
         * sequence of the readable RLF files, as the native reader counts them), plus [Timeline.startUs].
         */
        fun firstFrameUs(clipDir: File, timeline: Timeline): Double? =
            clipClock(clipDir)?.let { it.firstFrameUs + timeline.startUs.toDouble() }

        /** Absolute worker times read from the RLF headers. */
        private class ClipClock(val firstFrameUs: Double, val clipStartUs: Long)

        private fun clipClock(clipDir: File): ClipClock? {
            val rlf = clipDir.listFiles()?.filter { it.name.uppercase().endsWith(".RLF") }?.sortedBy { it.name }.orEmpty()
            var first: RlfFrame? = null
            var start: Long? = null
            for (f in rlf) {
                val h = try { RlfHeader.read(f) } catch (_: Exception) { continue }
                // RL63 clip start (sound starts right after it), else the arming time t0 of the RLF header
                if (start == null) start = h.clipStartUs ?: h.t0Us.takeIf { it > 0 }
                for (fr in h.frames) if (first == null || fr.seq < first.seq) first = fr
            }
            val f = first ?: return null
            return ClipClock(f.timeUs.toDouble(), start ?: f.timeUs)
        }
    }
}
