package com.bionz.looklab.rawvideo

import java.io.File

sealed class DngExportResult {
    data class Done(val folder: File, val frames: Int, val filled: Int, val dropped: Int) : DngExportResult()
    data class Failed(val reason: String) : DngExportResult()
    object Cancelled : DngExportResult()
}

/**
 * Writes a clip as a CinemaDNG sequence: one folder, NAME_000000.dng ... with
 * the exact numbers the camera stored (12-bit, see write_dng in raw_video.cpp),
 * the frame rate and time code in each file, and a short NAME_info.txt.
 */
object DngSequenceExporter {

    fun export(
        clip: RawClip,
        clipName: String,
        settings: RawDevelopSettings,
        timeline: Timeline,
        rate: FrameRate,
        folder: File,
        progress: (Int, Int) -> Boolean = { _, _ -> true }
    ): DngExportResult {
        if (timeline.sources.isEmpty()) return DngExportResult.Failed("no whole frame in the clip")
        if (!folder.isDirectory && !folder.mkdirs()) return DngExportResult.Failed("cannot create ${folder.name}")
        val total = timeline.sources.size
        timeline.sources.forEachIndexed { n, frame ->
            if (!progress(n, total)) return DngExportResult.Cancelled
            try {
                clip.writeDng(frame, File(folder, RawVideoExport.dngFrameName(clipName, n)), rate, n, settings)
            } catch (e: RawClipException) {
                return DngExportResult.Failed("frame $n: ${e.message}")
            }
        }
        File(folder, "${clipName}_info.txt").writeText(infoText(clip.info, clipName, timeline, rate))
        progress(total, total)
        return DngExportResult.Done(folder, total, timeline.filled, timeline.dropped)
    }

    fun infoText(info: ClipInfo, clipName: String, timeline: Timeline, rate: FrameRate): String = buildString {
        appendLine("clip: $clipName (${info.kind.name}, ${info.packing.name})")
        appendLine("size: ${info.width} x ${info.height}, RGGB, black ${info.black}, white ${info.white}")
        appendLine("frame rate: ${rate.num}/${rate.den}" + if (info.fpsNum == 0) " (not in the clip, chosen)" else "")
        appendLine("frames written: ${timeline.sources.size}")
        appendLine("lost frames filled with the previous one: ${timeline.filled}")
        appendLine("lost frames left out: ${timeline.dropped}")
        if (info.packing == FramePacking.CRAW2) {
            appendLine("cRAW2 codes kept as they are; the linearization table is Sony's photo curve (tag 0x7010)" +
                if (info.curveFromClip) ", read from the clip" else ", the video curve is not known yet")
        }
        if (info.build.isNotEmpty()) appendLine("camera build: ${info.build}")
        if (info.emulator) appendLine("written by the emulator, not a camera")
    }
}
