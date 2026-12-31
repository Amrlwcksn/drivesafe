package com.example.drivesafe

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.nio.ByteOrder
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.PI
import kotlin.math.tanh

/**
 * Memutar satu atau beberapa klip audio secara berkesinambungan (gapless)
 * melalui satu AudioTrack dengan pemangkasan jeda hening (silence trimming)
 * dan micro-crossfade agar gabungan ucapan terdengar natural.
 */
class GaplessClipPlayer(private val context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val lock = Any()

    private var currentCancelFlag: AtomicBoolean? = null
    private var currentAudioTrack: AudioTrack? = null
    private var currentCallback: ((Boolean) -> Unit)? = null
    @Volatile
    private var volume: Float = 1.5f

    fun setVolume(value: Float) {
        val clamped = value.coerceIn(0f, 2f)
        volume = clamped
        synchronized(lock) {
            try {
                currentAudioTrack?.setVolume(clamped.coerceIn(0f, 1f))
            } catch (_: Exception) {
            }
        }
    }

    fun play(paths: List<String>, volume: Float? = null, onComplete: (Boolean) -> Unit) {
        if (volume != null) {
            setVolume(volume)
        }
        if (paths.isEmpty()) {
            onComplete(true)
            return
        }
        stop()

        val cancelFlag = AtomicBoolean(false)
        synchronized(lock) {
            currentCancelFlag = cancelFlag
            currentCallback = onComplete
        }

        executor.execute {
            var completed = false
            val audioManager = context.getSystemService(AudioManager::class.java)
            var focusRequest: AudioFocusRequest? = null
            val attrs = AudioAttributes.Builder()
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                .build()

            try {
                if (audioManager != null) {
                    focusRequest = requestDuckingFocus(audioManager, attrs)
                }
                completed = streamClips(paths, attrs, cancelFlag)
            } catch (_: Exception) {
                completed = false
            } finally {
                if (audioManager != null) {
                    abandonFocus(audioManager, focusRequest)
                }
                releaseTrack()
                val callbackToInvoke: ((Boolean) -> Unit)?
                synchronized(lock) {
                    if (currentCancelFlag === cancelFlag) {
                        callbackToInvoke = currentCallback
                        currentCallback = null
                        currentCancelFlag = null
                    } else {
                        callbackToInvoke = null
                    }
                }
                if (callbackToInvoke != null) {
                    val result = completed && !cancelFlag.get()
                    mainHandler.post { callbackToInvoke(result) }
                }
            }
        }
    }

    fun stop() {
        val callbackToInvoke: ((Boolean) -> Unit)?
        val trackToStop: AudioTrack?
        synchronized(lock) {
            currentCancelFlag?.set(true)
            currentCancelFlag = null
            callbackToInvoke = currentCallback
            currentCallback = null
            trackToStop = currentAudioTrack
            currentAudioTrack = null
        }
        if (trackToStop != null) {
            try {
                trackToStop.pause()
                trackToStop.flush()
            } catch (_: Exception) {
            }
            try {
                trackToStop.release()
            } catch (_: Exception) {
            }
        }
        if (callbackToInvoke != null) {
            mainHandler.post { callbackToInvoke(false) }
        }
    }

    fun dispose() {
        stop()
        executor.shutdownNow()
    }

    private fun releaseTrack() {
        val track: AudioTrack?
        synchronized(lock) {
            track = currentAudioTrack
            currentAudioTrack = null
        }
        if (track != null) {
            try {
                track.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun streamClips(
        paths: List<String>,
        attrs: AudioAttributes,
        cancelFlag: AtomicBoolean
    ): Boolean {
        var targetSampleRate = 0
        var track: AudioTrack? = null
        var pendingTail = ShortArray(0)
        var crossfadeSamples = 0

        for (index in paths.indices) {
            if (cancelFlag.get()) return false
            val isLast = index == paths.lastIndex
            val decoded = decodeToMonoPcm(paths[index], cancelFlag) ?: return false
            if (cancelFlag.get()) return false
            if (decoded.samples.isEmpty()) continue

            if (targetSampleRate == 0) {
                targetSampleRate = decoded.sampleRate
                crossfadeSamples = ((targetSampleRate * CROSSFADE_MS) / 1000).coerceAtLeast(1)
                track = createAudioTrack(targetSampleRate, attrs) ?: return false
                synchronized(lock) {
                    if (cancelFlag.get()) {
                        track.release()
                        return false
                    }
                    currentAudioTrack = track
                }
                track.play()
            }

            val normalized = if (decoded.sampleRate != targetSampleRate) {
                resampleMono(decoded.samples, decoded.sampleRate, targetSampleRate)
            } else {
                decoded.samples
            }

            val trimmed = trimSilenceAndRamp(
                samples = normalized,
                sampleRate = targetSampleRate,
                isFirst = index == 0,
                isLast = isLast
            )
            if (trimmed.isEmpty()) continue

            if (pendingTail.isNotEmpty()) {
                val overlap = min(pendingTail.size, min(trimmed.size, crossfadeSamples))
                if (overlap > 0) {
                    val blended = ShortArray(overlap)
                    for (i in 0 until overlap) {
                        // Raised-cosine crossfade untuk transisi bebas klik & natural.
                        val t = (i + 1).toDouble() / (overlap + 1).toDouble()
                        val fadeOut = 0.5 * (1.0 + cos(PI * t))
                        val fadeIn = 1.0 - fadeOut
                        val mixed = pendingTail[i] * fadeOut + trimmed[i] * fadeIn
                        blended[i] = mixed.toInt().coerceIn(-32768, 32767).toShort()
                    }
                    if (!writeShorts(track!!, blended, 0, blended.size, cancelFlag)) {
                        return false
                    }
                    if (pendingTail.size > overlap) {
                        if (!writeShorts(
                                track,
                                pendingTail,
                                overlap,
                                pendingTail.size - overlap,
                                cancelFlag
                            )
                        ) {
                            return false
                        }
                    }
                } else {
                    if (!writeShorts(track!!, pendingTail, 0, pendingTail.size, cancelFlag)) {
                        return false
                    }
                }

                val bodyStart = overlap
                val bodyLen = trimmed.size - bodyStart
                if (!isLast && bodyLen > crossfadeSamples) {
                    val writeLen = bodyLen - crossfadeSamples
                    if (!writeShorts(track, trimmed, bodyStart, writeLen, cancelFlag)) {
                        return false
                    }
                    pendingTail = trimmed.copyOfRange(trimmed.size - crossfadeSamples, trimmed.size)
                } else if (!isLast) {
                    pendingTail = trimmed.copyOfRange(bodyStart, trimmed.size)
                } else {
                    if (bodyLen > 0) {
                        if (!writeShorts(track, trimmed, bodyStart, bodyLen, cancelFlag)) {
                            return false
                        }
                    }
                    pendingTail = ShortArray(0)
                }
            } else {
                if (!isLast && trimmed.size > crossfadeSamples) {
                    val writeLen = trimmed.size - crossfadeSamples
                    if (!writeShorts(track!!, trimmed, 0, writeLen, cancelFlag)) {
                        return false
                    }
                    pendingTail = trimmed.copyOfRange(writeLen, trimmed.size)
                } else if (!isLast) {
                    pendingTail = trimmed
                } else {
                    if (!writeShorts(track!!, trimmed, 0, trimmed.size, cancelFlag)) {
                        return false
                    }
                }
            }
        }

        val activeTrack = track ?: return true
        if (pendingTail.isNotEmpty() && !cancelFlag.get()) {
            if (!writeShorts(activeTrack, pendingTail, 0, pendingTail.size, cancelFlag)) {
                return false
            }
        }

        if (!cancelFlag.get()) {
            // Tambah sedikit hening di akhir agar buffer Bluetooth A2DP/SCO
            // tidak memotong suku kata terakhir saat track berhenti.
            val tailPadding = ShortArray(((targetSampleRate * BLUETOOTH_TAIL_MS) / 1000).coerceAtLeast(1))
            writeShorts(activeTrack, tailPadding, 0, tailPadding.size, cancelFlag)
        }

        if (!cancelFlag.get()) {
            try {
                activeTrack.stop()
            } catch (_: Exception) {
            }
        }
        return !cancelFlag.get()
    }

    private fun createAudioTrack(sampleRate: Int, attrs: AudioAttributes): AudioTrack? {
        val minBufBytes = AudioTrack.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        if (minBufBytes <= 0) return null
        val bufferSize = (minBufBytes * 2).coerceAtLeast(sampleRate / 5 * 2)
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(sampleRate)
            .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
            .build()
        return AudioTrack.Builder()
            .setAudioAttributes(attrs)
            .setAudioFormat(format)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(bufferSize)
            .build()
            .apply {
                setVolume(volume.coerceIn(0f, 1f))
            }
            .apply {
                setVolume(volume)
            }
    }

    private fun writeShorts(
        track: AudioTrack,
        data: ShortArray,
        offset: Int,
        length: Int,
        cancelFlag: AtomicBoolean
    ): Boolean {
        val currentVol = volume
        val boostGain = if (currentVol > 1.0f) {
            // Skala 100%..200% menjadi penguatan 1.0x..3.0x dengan soft-limiter.
            1.0 + (currentVol - 1.0) * 2.0
        } else {
            1.0
        }
        val boosted = if (boostGain > 1.001) {
            ShortArray(length) { idx ->
                val norm = data[offset + idx].toDouble() / 32768.0
                val amplified = norm * boostGain
                val absVal = abs(amplified)
                val limited = if (absVal > LIMITER_KNEE) {
                    val sign = if (amplified >= 0.0) 1.0 else -1.0
                    val headroom = 1.0 - LIMITER_KNEE
                    sign * (LIMITER_KNEE + headroom * tanh((absVal - LIMITER_KNEE) / headroom))
                } else {
                    amplified
                }
                (limited * 32767.0).toInt().coerceIn(-32768, 32767).toShort()
            }
        } else {
            null
        }
        val src = boosted ?: data
        val srcOffset = if (boosted != null) 0 else offset

        var written = 0
        while (written < length) {
            if (cancelFlag.get()) return false
            val chunk = min(2048, length - written)
            val result = track.write(src, srcOffset + written, chunk)
            if (result < 0) return false
            written += result
        }
        return !cancelFlag.get()
    }

    private fun trimSilenceAndRamp(
        samples: ShortArray,
        sampleRate: Int,
        isFirst: Boolean,
        isLast: Boolean
    ): ShortArray {
        if (samples.isEmpty()) return samples

        var firstAudible = -1
        for (i in samples.indices) {
            if (abs(samples[i].toInt()) > SILENCE_THRESHOLD) {
                firstAudible = i
                break
            }
        }
        if (firstAudible == -1) return ShortArray(0)

        var lastAudible = firstAudible
        for (i in samples.indices.reversed()) {
            if (abs(samples[i].toInt()) > SILENCE_THRESHOLD) {
                lastAudible = i
                break
            }
        }

        val leadInSamples = ((sampleRate * if (isFirst) FIRST_LEAD_IN_MS else INNER_LEAD_IN_MS) / 1000)
        val tailOutSamples = ((sampleRate * if (isLast) LAST_TAIL_MS else INNER_TAIL_MS) / 1000)

        val start = (firstAudible - leadInSamples).coerceAtLeast(0)
        val end = (lastAudible + tailOutSamples + 1).coerceAtMost(samples.size)
        if (end <= start) return ShortArray(0)

        val out = samples.copyOfRange(start, end)
        val rampIn = min(out.size / 4, ((sampleRate * EDGE_RAMP_MS) / 1000).coerceAtLeast(1))
        for (i in 0 until rampIn) {
            val gain = (i + 1).toDouble() / (rampIn + 1).toDouble()
            out[i] = (out[i] * gain).toInt().toShort()
        }
        val rampOut = min(out.size / 4, ((sampleRate * EDGE_RAMP_MS) / 1000).coerceAtLeast(1))
        for (i in 0 until rampOut) {
            val idx = out.size - 1 - i
            val gain = (i + 1).toDouble() / (rampOut + 1).toDouble()
            out[idx] = (out[idx] * gain).toInt().toShort()
        }
        return out
    }

    private fun resampleMono(
        input: ShortArray,
        srcRate: Int,
        dstRate: Int
    ): ShortArray {
        if (srcRate == dstRate || input.isEmpty()) return input
        val outLength = ((input.size.toLong() * dstRate) / srcRate).toInt().coerceAtLeast(1)
        val out = ShortArray(outLength)
        val ratio = srcRate.toDouble() / dstRate.toDouble()
        for (i in 0 until outLength) {
            val srcPos = i * ratio
            val idx = srcPos.toInt()
            val frac = srcPos - idx
            val s0 = input[idx].toDouble()
            val s1 = if (idx + 1 < input.size) input[idx + 1].toDouble() else s0
            out[i] = (s0 + (s1 - s0) * frac).toInt().coerceIn(-32768, 32767).toShort()
        }
        return out
    }

    private data class DecodedAudio(
        val samples: ShortArray,
        val sampleRate: Int
    )

    private fun decodeToMonoPcm(path: String, cancelFlag: AtomicBoolean): DecodedAudio? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            var trackIndex = -1
            var trackFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIndex = i
                    trackFormat = fmt
                    break
                }
            }
            if (trackIndex < 0 || trackFormat == null) return null

            extractor.selectTrack(trackIndex)
            val mime = trackFormat.getString(MediaFormat.KEY_MIME) ?: return null
            var sampleRate = trackFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channelCount = trackFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(trackFormat, null, null, 0)
            codec.start()

            val bufferInfo = MediaCodec.BufferInfo()
            val chunks = ArrayList<ShortArray>()
            var totalSamples = 0
            var inputDone = false
            var outputDone = false

            while (!outputDone && !cancelFlag.get()) {
                if (!inputDone) {
                    val inIdx = codec.dequeueInputBuffer(CODEC_TIMEOUT_US)
                    if (inIdx >= 0) {
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val sampleSize = extractor.readSampleData(inBuf, 0)
                            if (sampleSize < 0) {
                                codec.queueInputBuffer(
                                    inIdx,
                                    0,
                                    0,
                                    0L,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM
                                )
                                inputDone = true
                            } else {
                                val pts = extractor.sampleTime
                                codec.queueInputBuffer(inIdx, 0, sampleSize, pts, 0)
                                extractor.advance()
                            }
                        }
                    }
                }

                val outIdx = codec.dequeueOutputBuffer(bufferInfo, CODEC_TIMEOUT_US)
                when {
                    outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val newFmt = codec.outputFormat
                        if (newFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            sampleRate = newFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (newFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            channelCount = newFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        }
                    }
                    outIdx >= 0 -> {
                        if (bufferInfo.size > 0) {
                            val outBuf = codec.getOutputBuffer(outIdx)
                            if (outBuf != null) {
                                outBuf.position(bufferInfo.offset)
                                outBuf.limit(bufferInfo.offset + bufferInfo.size)
                                val shortBuf = outBuf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                                val raw = ShortArray(shortBuf.remaining())
                                shortBuf.get(raw)
                                val mono = if (channelCount > 1) {
                                    val frames = raw.size / channelCount
                                    ShortArray(frames) { frame ->
                                        var sum = 0
                                        val base = frame * channelCount
                                        for (ch in 0 until channelCount) {
                                            sum += raw[base + ch].toInt()
                                        }
                                        (sum / channelCount).toShort()
                                    }
                                } else {
                                    raw
                                }
                                chunks.add(mono)
                                totalSamples += mono.size
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                    }
                }
            }

            if (cancelFlag.get()) return null
            val merged = ShortArray(totalSamples)
            var pos = 0
            for (chunk in chunks) {
                chunk.copyInto(merged, pos)
                pos += chunk.size
            }
            return DecodedAudio(merged, sampleRate)
        } finally {
            try {
                codec?.stop()
            } catch (_: Exception) {
            }
            try {
                codec?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun requestDuckingFocus(
        audioManager: AudioManager,
        attrs: AudioAttributes
    ): AudioFocusRequest? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                    .setAudioAttributes(attrs)
                    .setAcceptsDelayedFocusGain(false)
                    .build()
                audioManager.requestAudioFocus(req)
                req
            } else {
                @Suppress("DEPRECATION")
                audioManager.requestAudioFocus(
                    null,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
                )
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun abandonFocus(
        audioManager: AudioManager,
        focusRequest: AudioFocusRequest?
    ) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && focusRequest != null) {
                audioManager.abandonAudioFocusRequest(focusRequest)
            } else {
                @Suppress("DEPRECATION")
                audioManager.abandonAudioFocus(null)
            }
        } catch (_: Exception) {
        }
    }

    companion object {
        private const val CODEC_TIMEOUT_US = 10_000L
        private const val SILENCE_THRESHOLD = 160
        private const val FIRST_LEAD_IN_MS = 5
        private const val INNER_LEAD_IN_MS = 3
        private const val INNER_TAIL_MS = 12
        private const val LAST_TAIL_MS = 30
        private const val CROSSFADE_MS = 8
        private const val EDGE_RAMP_MS = 4
        private const val BLUETOOTH_TAIL_MS = 50
        private const val LIMITER_KNEE = 0.85
    }
}
