package com.bionz.looklab.rawvideo

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import androidx.annotation.RequiresApi
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * The sound of an HEVC export: 16-bit PCM in, AAC-LC out (MediaMuxer's MP4 takes AAC, not raw PCM).
 * Samples are timed by their count, so the track follows [TimelineAudio] exactly. Output samples that come
 * before the muxer has started are kept and handed over by [flushTo].
 */
@RequiresApi(33)
internal class AacTrack(private val sampleRate: Int, private val channels: Int, bitRate: Int = 256_000) : AutoCloseable {
    private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
    private val info = MediaCodec.BufferInfo()
    private val pending = ArrayList<Pair<ByteArray, MediaCodec.BufferInfo>>()
    private var samplesIn = 0L
    private var ended = false
    var format: MediaFormat? = null
        private set

    init {
        val f = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, channels)
        f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        f.setInteger(MediaFormat.KEY_BIT_RATE, bitRate)
        f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16 * 1024)
        codec.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
    }

    /** Queues interleaved samples (all of them, waiting for input buffers), then drains what is ready. */
    fun feed(pcm: ShortArray, sink: ((ByteBuffer, MediaCodec.BufferInfo) -> Unit)?) {
        var at = 0
        while (at < pcm.size) {
            val idx = codec.dequeueInputBuffer(TIMEOUT_US)
            if (idx < 0) { drain(sink, false); continue }
            val buf = codec.getInputBuffer(idx)!!
            buf.clear()
            buf.order(ByteOrder.LITTLE_ENDIAN)
            val n = minOf((pcm.size - at) / channels, buf.remaining() / (2 * channels)) * channels
            buf.asShortBuffer().put(pcm, at, n)
            codec.queueInputBuffer(idx, 0, n * 2, samplesIn * 1_000_000L / sampleRate, 0)
            samplesIn += n / channels
            at += n
        }
        drain(sink, false)
    }

    /** Waits for the output format (the AAC header), feeding nothing more. False if it never comes. */
    fun awaitFormat(): Boolean {
        var waits = 0
        while (format == null && waits++ < 300) drain(null, false, wait = true)
        return format != null
    }

    fun finish(sink: (ByteBuffer, MediaCodec.BufferInfo) -> Unit) {
        if (ended) return
        ended = true
        var idx: Int
        do { idx = codec.dequeueInputBuffer(TIMEOUT_US) } while (idx < 0)
        codec.queueInputBuffer(idx, 0, 0, samplesIn * 1_000_000L / sampleRate, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        drain(sink, true)
    }

    /** Samples encoded before the muxer started. */
    fun flushTo(sink: (ByteBuffer, MediaCodec.BufferInfo) -> Unit) {
        for ((data, i) in pending) sink(ByteBuffer.wrap(data), i)
        pending.clear()
    }

    private fun drain(sink: ((ByteBuffer, MediaCodec.BufferInfo) -> Unit)?, endOfStream: Boolean, wait: Boolean = false) {
        var empty = 0
        while (true) {
            val idx = codec.dequeueOutputBuffer(info, if (endOfStream || wait) TIMEOUT_US else 0)
            when {
                idx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> { format = codec.outputFormat; if (wait) return }
                idx < 0 -> if (!endOfStream || ++empty > MAX_EMPTY) return
                else -> {
                    val out = codec.getOutputBuffer(idx)!!
                    val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    if (!config && info.size > 0) {
                        out.position(info.offset).limit(info.offset + info.size)
                        val copy = MediaCodec.BufferInfo().apply { set(0, info.size, info.presentationTimeUs, info.flags) }
                        if (sink != null) sink(out, copy) else {
                            val b = ByteArray(info.size); out.get(b); pending.add(b to copy)
                        }
                    }
                    codec.releaseOutputBuffer(idx, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
            }
        }
    }

    override fun close() {
        try { codec.stop() } catch (_: Exception) {}
        codec.release()
    }

    private companion object {
        const val TIMEOUT_US = 10_000L
        const val MAX_EMPTY = 500
    }
}
