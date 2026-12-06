package com.bionz.looklab.rawvideo

import com.bionz.looklab.video.ProResExport
import com.bionz.looklab.video.ProResProfile
import com.bionz.looklab.video.ProResSettings
import com.bionz.looklab.video.ProResWriter
import com.bionz.looklab.video.VideoFrameSink
import java.io.File

/**
 * RAW clip to ProRes: the engine develops each frame of the timeline to 16-bit
 * R'G'B' (the curve of [RawDevelopSettings], Rec.709 or log), and
 * [ProResExport.run] hands it to the ProRes writer. Software encode, so it
 * works on every phone; 422 HQ by default (10-bit), 4444 on request.
 */
object RawProResExport {

    fun settingsFor(info: ClipInfo, rate: FrameRate, profile: ProResProfile = ProResProfile.HQ_422): ProResSettings {
        val (w, h) = RawVideoExport.outputSize(info.width, info.height)
        return ProResSettings(width = w, height = h, fpsNum = rate.num, fpsDen = rate.den, profile = profile)
    }

    /** Opens the writer on [out] and runs the export; [sink] replaces the writer in tests. */
    fun export(
        clip: RawClip,
        settings: RawDevelopSettings,
        timeline: Timeline,
        rate: FrameRate,
        out: File,
        profile: ProResProfile = ProResProfile.HQ_422,
        isCancelled: () -> Boolean = { false },
        onProgress: (Int, Int) -> Unit = { _, _ -> },
        sink: VideoFrameSink? = null
    ): ProResExport.Outcome {
        if (timeline.sources.isEmpty()) return ProResExport.Outcome.Failed("no whole frame in the clip")
        val prores = settingsFor(clip.info, rate, profile)
        val writer = sink ?: ProResWriter.open(out, prores)
        return ProResExport.run(writer, prores, timeline.sources.size, { n, dst ->
            clip.developRgb16Into(timeline.sources[n], settings, prores.width, prores.height, dst)
        }, isCancelled, onProgress)
    }
}
