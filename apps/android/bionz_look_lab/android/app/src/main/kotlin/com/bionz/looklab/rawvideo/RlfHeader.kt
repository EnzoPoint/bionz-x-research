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
 * any content (the card cluster rule). Refused: a wrong magic, another version,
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
) {
    val isCraw2: Boolean get() = compression == COMPRESSION_CRAW2
    val lastFile: Boolean get() = flags and FLAG_LAST != 0
    val stoppedOnError: Boolean get() = flags and FLAG_STOP_ERR != 0
    val emulator: Boolean get() = flags and FLAG_EMU != 0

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
            return RlfHeader(
                dataOffset = dataOffset, clipId = i32(12), fileIndex = i32(16), flags = i32(24),
                widthPx = i32(28), lineBytes = i32(32), lines = i32(36), frameBytes = u32(40),
                compression = i32(44), black = i32(52), white = i32(56), bits = i32(60),
                fpsNum = i32(80), fpsDen = i32(84), step = i32(108), frames = frames,
                linesOk = if (ext) i32(EXT_AT + 40) else null,
                cadenceMilliHz = if (ext) i32(EXT_AT + 4) else null,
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
            return RlfClipSummary(
                width = width, height = h.lines, bits = h.bits, fpsNum = h.fpsNum, fpsDen = maxOf(1, h.fpsDen),
                frames = frames, wholeFrames = whole, lostFrames = lost, badFiles = bad,
            )
        }
    }
}
