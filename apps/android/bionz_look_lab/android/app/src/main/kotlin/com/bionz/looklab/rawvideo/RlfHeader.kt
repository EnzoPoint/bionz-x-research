package com.bionz.looklab.rawvideo

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32

class RlfException(message: String) : Exception(message)

/** One frame of an RLF file's table (32 bytes at 128 + 32 i). */
data class RlfFrame(
    val seq: Long,
    val lostBefore: Int,
    val timeUs: Long,
    val offset: Long,
    val bytes: Long,
    val slot: Int,
    /** RL_SF_* bits of the mod (end flag, idle, last line written...); informative only. */
    val flags: Int,
)

/**
 * The 4096-byte header page of a RawLive file (format RLF1 v1, the layout of
 * the mod's rl_core.c and outil/rlf.py), read without the native engine so the
 * Gallery can show a clip's size, cadence and frame count right after listing.
 *
 * Tolerated: the v4 "RLX1" extension at byte 3072 (read when present), the
 * per-frame flags and A390 table, and a header zone padded past the page with
 * any content (the card cluster rule). RL66 layouts 1 and 2 are read (RL_F_LAST is never required). Refused: a wrong magic, another version,
 * a bad CRC-32 over the first 4092 bytes, or a table that does not fit.
 */
data class RlfHeader(
    val dataOffset: Long,
    val clipId: Int,
    val fileIndex: Int,
    val flags: Int,
    val widthPx: Int,
    val lineBytes: Int,
    val lines: Int,
    val frameBytes: Long,
    /** 32767 = cRAW2, 1 = 16-bit words. */
    val compression: Int,
    val black: Int,
    val white: Int,
    val bits: Int,
    val fpsNum: Int,
    val fpsDen: Int,
    /** One frame kept every [step] sensor frames. */
    val step: Int,
    val frames: List<RlfFrame>,
    /** From the RLX1 extension: useful lines (lines, or lines - 1 when the last one is not proven written). */
    val linesOk: Int?,
    /** From the RLX1 extension: views per second x 1000 measured on the sensor. */
    val cadenceMilliHz: Int?,
    /** Worker clock (same as the frames' timeUs) when the capture was armed. */
    val t0Us: Long = 0,
    /** V56 "RL56" words: first line of the stored band in the full frame, and the full frame's lines. */
    val bandFirstLine: Int? = null,
    val frameLines: Int? = null,
    /** V63 "RL63" block: clip start on the worker clock, pauses so far and their total in ms. */
    val clipStartUs: Long? = null,
    val pauses: Int? = null,
    val pausedMs: Long? = null,
    /** V64 "RL64" block: capture step when this file was written (1, 2, 0 = written while paused), step changes so far. */
    val captureStep: Int? = null,
    val stepChanges: Int? = null,
    /** V64 "RL64" w7 bit 6 (V66 on): the frames' timeUs is the time the id4 counter reached their sequence. */
    val timeFromId4: Boolean = false,
    /**
     * V66 "RL66" block, one value per table entry: true = timeUs interpolated on the id4 clock (heartbeat notes),
     * false = time the worker collected the view (older rule, the notes did not reach back). Null before V66.
     */
    val id4Clock: List<Boolean>? = null,
    /** RL66: the mod's error bound of each entry's timeUs in microseconds, null when unknown. */
    val timeErrorUs: List<Long?>? = null,
    /** RL66 w2: bit 0 card full (the clip ends here), bit 1 no capture in the viewfinder, bit 2 a pause came from a silent watch thread. */
    val rl66Flags: Int? = null,
    /** RL66 layout (1 or 2); null without the block. Layout 2 (V67): id4 times already target seq - 0.5, bound = a whole id4 period. */
    val rl66Version: Int? = null,
    /** RL66 layout 2, one value per table entry: the sentinel was laid before this view (bit 1), so its TAIL/HEAD flags prove something. Null before layout 2. */
    val sentinelLaid: List<Boolean>? = null,
) {
    val isCraw2: Boolean get() = compression == COMPRESSION_CRAW2
    val lastFile: Boolean get() = flags and FLAG_LAST != 0
    val stoppedOnError: Boolean get() = flags and FLAG_STOP_ERR != 0
    val emulator: Boolean get() = flags and FLAG_EMU != 0
    /** RL66 w2 bit 0: the card is nearly full, the clip ends within a few files. */
    val cardLow: Boolean get() = rl66Flags?.let { it and RL66_CARD_FULL != 0 } == true

    /**
     * Layout 2: entry [i] has no sentinel proof (not laid) and Sony's stub did not report both END and IDLE
     * ([RlfFrame.flags] and 0x3 != 0x3), so nothing says the view was written whole. False for layout 1 or
     * a laid sentinel (the old checks apply).
     */
    fun unprovenView(i: Int): Boolean =
        sentinelLaid?.getOrNull(i)?.let { laid -> !laid && frames[i].flags and STUB_DONE != STUB_DONE } == true

    /** The frame is whole in a file of [fileLength] bytes (the table says it was written in full). */
    fun isComplete(frame: RlfFrame, fileLength: Long): Boolean =
        frame.bytes >= frameBytes && frame.offset >= dataOffset && frame.offset + frameBytes <= fileLength

    companion object {
        const val PAGE = 4096
        const val MAGIC = 0x31464C52 // "RLF1"
        const val EXT_MAGIC = 0x31584C52 // "RLX1"
        const val VERSION = 1
        const val MAX_FRAMES = 64
        const val COMPRESSION_CRAW2 = 32767
        const val FLAG_STOP_ERR = 0x4
        const val FLAG_LAST = 0x8
        const val FLAG_EMU = 0x4000
        private const val EXT_AT = 3072
        const val RL56_MAGIC = 0x36354C52 // "RL56", bytes 2352..2367
        const val RL64_MAGIC = 0x34364C52 // "RL64", bytes 2368..2399
        const val RL63_MAGIC = 0x33364C52 // "RL63", bytes 2448..2567
        const val RL66_MAGIC = 0x36364C52 // "RL66", bytes 2568..2643
        const val RL66_CARD_FULL = 0x1
        /** RL_SF_ENDFLAG or RL_SF_IDLE: both are set on a view the stub saw finish. */
        const val STUB_DONE = 0x3
        const val RL66_SRC_ID4 = 0x1
        const val RL66_SENTINEL = 0x2
        private const val RL66_AT = 2568
        private const val RL64_TIME_ID4 = 0x40
        private const val RL56_AT = 2352
        private const val RL64_AT = 2368
        private const val RL63_AT = 2448

        fun parse(page: ByteArray): RlfHeader {
            if (page.size < PAGE) throw RlfException("header shorter than one page")
            val b = ByteBuffer.wrap(page, 0, PAGE).order(ByteOrder.LITTLE_ENDIAN)
            fun u32(at: Int): Long = b.getInt(at).toLong() and 0xFFFFFFFFL
            fun i32(at: Int): Int = u32(at).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
            if (b.getInt(0) != MAGIC) throw RlfException("not an RLF file")
            if (b.getInt(4) != VERSION) throw RlfException("unknown RLF version ${u32(4)}: this clip comes from a newer mod")
            val crc = CRC32().apply { update(page, 0, PAGE - 4) }.value
            if (crc != u32(PAGE - 4)) throw RlfException("header CRC does not match")
            val n = u32(20)
            val dataOffset = u32(8)
            if (n > MAX_FRAMES || dataOffset < PAGE) throw RlfException("header table does not fit")
            val frames = (0 until n.toInt()).map { i ->
                val e = 128 + 32 * i
                RlfFrame(
                    seq = u32(e), lostBefore = i32(e + 4), timeUs = b.getLong(e + 8), offset = u32(e + 16),
                    bytes = u32(e + 20), slot = i32(e + 24), flags = i32(e + 28),
                )
            }
            val ext = b.getInt(EXT_AT) == EXT_MAGIC
            val rl56 = b.getInt(RL56_AT) == RL56_MAGIC
            val rl63 = b.getInt(RL63_AT) == RL63_MAGIC && b.getInt(RL63_AT + 4) == 1
            val rl64 = b.getInt(RL64_AT) == RL64_MAGIC && b.getInt(RL64_AT + 4) == 1
            val rl66Ver = if (b.getInt(RL66_AT) == RL66_MAGIC) b.getInt(RL66_AT + 4).takeIf { it == 1 || it == 2 } else null
            val rl66 = rl66Ver != null
            // layout 1: the word is exactly 0 or 1; layout 2: bit 0 = id4 time, bit 1 = sentinel laid, others 0
            fun entry(i: Int): Int = b.getInt(RL66_AT + 20 + 4 * i).let { if (rl66Ver == 2) it and 0x3 else it }
            // RL66 has 6 entry slots (RL_MAX_FPF): entries past them, if a later mod writes more, stay unknown.
            val rl66n = minOf(frames.size, 6)
            return RlfHeader(
                dataOffset = dataOffset, clipId = i32(12), fileIndex = i32(16), flags = i32(24),
                widthPx = i32(28), lineBytes = i32(32), lines = i32(36), frameBytes = u32(40),
                compression = i32(44), black = i32(52), white = i32(56), bits = i32(60),
                fpsNum = i32(80), fpsDen = i32(84), step = i32(108), frames = frames,
                linesOk = if (ext) i32(EXT_AT + 40) else null,
                cadenceMilliHz = if (ext) i32(EXT_AT + 4) else null,
                t0Us = b.getLong(112),
                bandFirstLine = if (rl56) i32(RL56_AT + 4) else null,
                frameLines = if (rl56) i32(RL56_AT + 12) else null,
                clipStartUs = if (rl63) u32(RL63_AT + 20) or (u32(RL63_AT + 24) shl 32) else null,
                pauses = if (rl63) i32(RL63_AT + 8) else null,
                pausedMs = if (rl63) u32(RL63_AT + 12) else null,
                captureStep = if (rl64) i32(RL64_AT + 8) else null,
                stepChanges = if (rl64) i32(RL64_AT + 12) else null,
                timeFromId4 = rl64 && b.getInt(RL64_AT + 28) and RL64_TIME_ID4 != 0,
                id4Clock = if (rl66) List(frames.size) { i -> i < rl66n && entry(i) and RL66_SRC_ID4 != 0 } else null,
                timeErrorUs = if (rl66) List(frames.size) { i ->
                    if (i < rl66n) u32(RL66_AT + 44 + 4 * i).takeIf { it != 0xFFFFFFFFL } else null
                } else null,
                rl66Flags = if (rl66) i32(RL66_AT + 8) else null,
                rl66Version = rl66Ver,
                sentinelLaid = if (rl66Ver == 2) List(frames.size) { i -> i < rl66n && entry(i) and RL66_SENTINEL != 0 } else null,
            )
        }

        fun read(file: File): RlfHeader {
            val page = ByteArray(PAGE)
            RandomAccessFile(file, "r").use { f ->
                if (f.length() < PAGE) throw RlfException("${file.name}: shorter than its header")
                f.readFully(page)
            }
            return parse(page)
        }
    }
}

/**
 * What a RawLive clip folder holds, from its headers only: frame size, cadence
 * and whole frames. Files whose header is unreadable are counted apart (their
 * frames cannot be trusted), as the native engine does.
 */
data class RlfClipSummary(
    val width: Int,
    val height: Int,
    val bits: Int,
    val fpsNum: Int,
    val fpsDen: Int,
    val frames: Int,
    val wholeFrames: Int,
    val lostFrames: Int,
    val badFiles: Int,
) {
    companion object {
        /** [files]: the clip's F*.RLF files. Null when no header could be read. */
        fun of(files: List<File>): RlfClipSummary? {
            var first: RlfHeader? = null
            var frames = 0
            var whole = 0
            var lost = 0
            var bad = 0
            for (f in files.sortedBy { it.name }) {
                val h = try {
                    RlfHeader.read(f)
                } catch (_: Exception) {
                    bad++
                    continue
                }
                if (first == null) first = h
                val len = f.length()
                frames += h.frames.size
                whole += h.frames.count { h.isComplete(it, len) }
                lost += h.frames.sumOf { it.lostBefore }
            }
            val h = first ?: return null
            // Same rule as apply_geometry in raw_video.cpp: cRAW2 decodes whole 32-photosite blocks.
            val width = if (h.isCraw2) {
                val w = minOf(h.widthPx, h.lineBytes)
                w - w % 32
            } else {
                minOf(h.widthPx, h.lineBytes / 2)
            }
            // The header fps words are a measured view rate (or a placeholder in the first files): the clip
            // plays at the export cadence (FrameRate.of).
            return RlfClipSummary(
                width = width, height = h.lines, bits = h.bits, fpsNum = FrameRate.FILM.num, fpsDen = FrameRate.FILM.den,
                frames = frames, wholeFrames = whole, lostFrames = lost, badFiles = bad,
            )
        }
    }
}
