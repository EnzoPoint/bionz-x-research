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
        progress: (Int, Int) -> Boolean = { _, _ -> true },
        /** Capture time of each clip frame on the timeline's axis (Timeline.viewTimesFor), for NAME_frames.csv. */
        viewTimesUs: LongArray? = null,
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
        File(folder, "${clipName}_frames.csv").writeText(framesCsv(clip.info, clipName, timeline, rate, viewTimesUs))
        progress(total, total)
        return DngExportResult.Done(folder, total, timeline.filled, timeline.dropped)
    }

    /**
     * One line per DNG: its file, the camera view it holds (clip frame index, sensor sequence), whether it
     * repeats the previous DNG's view (1 = not a new image, keep it out of motion analysis or retime around it),
     * and the view's capture time from the first frame in microseconds (empty when the clip gives none).
     * The file names stay one plain numbered sequence, as editors read them.
     */
    fun framesCsv(info: ClipInfo, clipName: String, timeline: Timeline, rate: FrameRate, viewTimesUs: LongArray?): String =
        buildString {
            appendLine("output_frame,file,output_time_us,source_frame,sequence,repeat,capture_time_us")
            timeline.sources.forEachIndexed { n, src ->
                val repeat = if (n > 0 && timeline.sources[n - 1] == src) 1 else 0
                val seq = info.frames.getOrNull(src)?.sequence ?: -1
                val t = viewTimesUs?.getOrNull(src)?.let { (it - timeline.startUs).toString() } ?: ""
                appendLine("$n,${RawVideoExport.dngFrameName(clipName, n)},${rate.ptsUs(n)},$src,$seq,$repeat,$t")
            }
        }

    fun infoText(info: ClipInfo, clipName: String, timeline: Timeline, rate: FrameRate): String = buildString {
        appendLine("clip: $clipName (${info.kind.name}, ${info.packing.name})")
        appendLine("size: ${info.width} x ${info.height}, RGGB, black ${info.black}, white ${info.white}")
        appendLine("frame rate: ${rate.num}/${rate.den}" + if (info.fpsNum == 0) " (not in the clip, chosen)" else "")
        appendLine("frames written: ${timeline.sources.size}")
        appendLine("lost frames filled with the previous one: ${timeline.filled}")
        appendLine("lost frames left out: ${timeline.dropped}")
        val stats = FillStats.of(timeline, rate)
        appendLine("real views: ${stats.realFrames} of ${stats.outputFrames} frames (${stats.realPercent} %), " +
            "longest still picture ${"%.2f".format(java.util.Locale.ROOT, stats.longestHoldSeconds)} s")
        appendLine("repeated frames are marked repeat=1 in ${clipName}_frames.csv")
        if (info.packing == FramePacking.CRAW2) {
            appendLine("cRAW2 codes kept as they are; the linearization table is Sony's photo curve (tag 0x7010)" +
                if (info.curveFromClip) ", read from the clip" else ", the video curve is not known yet")
        }
        if (info.build.isNotEmpty()) appendLine("camera build: ${info.build}")
        if (info.emulator) appendLine("written by the emulator, not a camera")
    }
}
