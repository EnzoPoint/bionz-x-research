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
 * works on every phone; 422 HQ by default (10-bit), 4444 on request. With the clip's sound
 * (AUDIO.RLA + AUDIO.PCM), a 16-bit PCM track aligned to the frames goes in the same .mov.
 */
object RawProResExport {

    fun settingsFor(
        info: ClipInfo, rate: FrameRate, profile: ProResProfile = ProResProfile.HQ_422, audio: TimelineAudio? = null,
    ): ProResSettings {
        val (w, h) = RawVideoExport.outputSize(info.width, info.height)
        return ProResSettings(
            width = w, height = h, fpsNum = rate.num, fpsDen = rate.den, profile = profile,
            audioRate = audio?.sampleRate ?: 0, audioChannels = audio?.channels ?: 0,
        )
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
        sink: VideoFrameSink? = null,
        /** The clip's sound cut to [timeline] (TimelineAudio.of), null = silent export. */
        audio: TimelineAudio? = null,
    ): ProResExport.Outcome {
        if (timeline.sources.isEmpty()) return ProResExport.Outcome.Failed("no whole frame in the clip")
        val prores = settingsFor(clip.info, rate, profile, audio)
        val writer = sink ?: ProResWriter.open(out, prores)
        return ProResExport.run(writer, prores, timeline.sources.size, { n, dst ->
            clip.developRgb16Into(timeline.sources[n], settings, prores.width, prores.height, dst)
        }, isCancelled, onProgress, audio?.let { a -> ProResExport.AudioSource { a.samplesFor(it) } })
    }
}
