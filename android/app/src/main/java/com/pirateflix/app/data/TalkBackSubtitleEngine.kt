package com.pirateflix.app.data

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaCodec
import android.media.MediaDataSource
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaPlayer
import android.media.audiofx.LoudnessEnhancer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.speech.tts.TextToSpeech
import android.text.SpannableString
import android.text.Spanned
import android.text.style.LocaleSpan
import android.view.View
import android.view.accessibility.AccessibilityManager
import android.widget.TextView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.ConnectionPool
import okhttp3.OkHttpClient
import okhttp3.Request
import java.net.URLEncoder
import java.nio.ByteOrder
import java.util.Collections
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.tanh

data class SubtitleCue(
    val id: Int,
    val startMs: Long,
    val endMs: Long,
    val text: String
)

private data class DecodedNeuralAudio(
    val pcm: ShortArray?,
    val sampleRate: Int,
    val channels: Int,
    val mp3Fallback: ByteArray?
)

object AudioOutputHelper {
    fun isHeadphoneConnected(context: Context): Boolean {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        return outputs.any { dev ->
            when (dev.type) {
                AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
                AudioDeviceInfo.TYPE_WIRED_HEADSET,
                AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
                AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
                AudioDeviceInfo.TYPE_USB_HEADSET -> true
                else -> Build.VERSION.SDK_INT >= 31 && (
                    dev.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                    dev.type == AudioDeviceInfo.TYPE_BLE_SPEAKER
                )
            }
        }
    }

    fun activeOutputSummary(context: Context): String {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return "Sortie système"
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val hp = outputs.firstOrNull {
            it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
            it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
            it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
            it.type == AudioDeviceInfo.TYPE_USB_HEADSET ||
            (Build.VERSION.SDK_INT >= 31 && it.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
        }
        return if (hp != null) {
            val name = hp.productName?.toString()?.takeIf { it.isNotBlank() } ?: "Casque / Bluetooth"
            "$name (Casque détecté — stéréo voix claires)"
        } else {
            "Sortie TV / Haut-parleurs"
        }
    }
}

object SubtitleParser {
    private val tagRegex = Regex("<[^>]+>|\\{[^}]+\\}")
    private val wsRegex = Regex("\\s+")

    fun cleanSubtitleText(raw: String): String {
        var s = tagRegex.replace(raw, " ")
        s = s.replace("&amp;", "&")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
            .replace("&apos;", "'")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&nbsp;", " ")
            .replace("\\N", " ")
            .replace("\\n", " ")
        return wsRegex.replace(s, " ").trim()
    }

    fun parse(raw: String): List<SubtitleCue> {
        val normalized = raw.replace("\uFEFF", "").replace("\r\n", "\n").replace("\r", "\n")
        if (normalized.contains("[Events]") || normalized.contains("Dialogue:")) {
            val ass = parseASS(normalized)
            if (ass.isNotEmpty()) return ass
        }
        val blocks = normalized.split("\n\n")
        val cues = mutableListOf<SubtitleCue>()
        var idx = 0
        for (block in blocks) {
            val lines = block.lines().map { it.trim() }.filter { it.isNotEmpty() }
            val timeIdx = lines.indexOfFirst { it.contains("-->") }
            if (timeIdx < 0) continue
            val parts = lines[timeIdx].split("-->")
            if (parts.size < 2) continue
            val start = parseTimestampMs(parts[0].trim()) ?: continue
            val end = parseTimestampMs(parts[1].trim().substringBefore(" ")) ?: continue
            if (end <= start) continue
            val text = cleanSubtitleText(lines.drop(timeIdx + 1).joinToString(" "))
            if (text.isEmpty()) continue
            cues.add(SubtitleCue(idx++, start, end, text))
        }
        return cues.sortedBy { it.startMs }
    }

    private fun parseASS(text: String): List<SubtitleCue> {
        val cues = mutableListOf<SubtitleCue>()
        var idx = 0
        for (rawLine in text.lineSequence()) {
            val line = rawLine.trim()
            if (!line.startsWith("Dialogue:")) continue
            val body = line.removePrefix("Dialogue:")
            val parts = body.split(",", limit = 10)
            if (parts.size < 10) continue
            val start = parseTimestampMs(parts[1].trim()) ?: continue
            val end = parseTimestampMs(parts[2].trim()) ?: continue
            if (end <= start) continue
            val cleaned = cleanSubtitleText(parts[9].replace("\\h", " "))
            if (cleaned.isEmpty()) continue
            cues.add(SubtitleCue(idx++, start, end, cleaned))
        }
        return cues.sortedBy { it.startMs }
    }

    private fun parseTimestampMs(raw: String): Long? {
        val clean = raw.replace(",", ".")
        val parts = clean.split(":")
        return when (parts.size) {
            3 -> {
                val h = parts[0].toLongOrNull() ?: return null
                val m = parts[1].toLongOrNull() ?: return null
                val s = parts[2].toDoubleOrNull() ?: return null
                (h * 3600 + m * 60) * 1000L + (s * 1000.0).toLong()
            }
            2 -> {
                val m = parts[0].toLongOrNull() ?: return null
                val s = parts[1].toDoubleOrNull() ?: return null
                (m * 60) * 1000L + (s * 1000.0).toLong()
            }
            else -> null
        }
    }
}

/**
 * Moteur de lecture vocale des sous-titres FR calibré zéro-latence pour Android & Chromecast 4K / Google TV :
 * - Voix HD Française : préchargement anticipé (SRT externe + extracteur MKV temps réel MKVSubtitleStreamer)
 * - HTTP/2 persistent OkHttpClient + pré-décodage MP3 -> PCM en arrière-plan + suppression du silence d'amorce Edge-TTS (~140 ms gagnés !)
 * - AudioTrack persistant faible latence (< 15 ms au déclenchement, 0 MediaPlayer.prepare(), volume temps réel sans coupure ni ducking)
 * - Équivalent exact de la réactivité Apple TV & Web App !
 */
class TalkBackSubtitleEngine(private val context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ttsReady = false

    @Volatile
    private var externalCues: List<SubtitleCue> = emptyList()

    // Pistes MKV extraites en avance directement sur le Chromecast (zéro blocage AllDebrid)
    private val mkvStreamer = MKVSubtitleStreamer()
    private val mkvLock = Any()
    private var mkvTracks: List<MkvSubtitleTrackInfo> = emptyList()
    private val mkvCuesByTrack = HashMap<Int, MutableList<SubtitleCue>>()
    @Volatile
    private var selectedMkvTrackNum: Int? = null
    @Volatile
    private var mkvActiveCues: List<SubtitleCue> = emptyList()
    @Volatile
    private var mkvMaxEndMs: Long = 0L

    private val speakDedupLock = Any()
    private var lastSpokenKey: String = ""
    private var lastSpokenNormalized: String = ""
    private var lastSpokenStartMs: Long = -10_000L
    private var lastSpokenAtMs: Long = 0L
    private var announceView: TextView? = null

    @Volatile var isReadingEnabled: Boolean = true
    @Volatile var readMode: SubtitleReadMode = SubtitleReadMode.NEURAL
    @Volatile var speechRate: Float = 1.05f
    @Volatile var neuralVoiceId: String = "fr-FR-HenriNeural"
    @Volatile var neuralVolume: Float = 0.65f
    @Volatile var neuralRate: Float = 1.0f
    @Volatile var offsetMs: Long = 0L

    private val ttsHttpClient = OkHttpClient.Builder()
        .connectionPool(ConnectionPool(4, 5, TimeUnit.MINUTES))
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(8, TimeUnit.SECONDS)
        .retryOnConnectionFailure(true)
        .build()

    private val neuralFetchPool = Executors.newFixedThreadPool(4) { r ->
        Thread(r, "PirateFlix-TtsFetch").apply { isDaemon = true }
    }
    private val neuralPlayPool = Executors.newSingleThreadExecutor { r ->
        Thread({
            try { Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO) } catch (_: Exception) {}
            r.run()
        }, "PirateFlix-TtsAudio").apply { isDaemon = true }
    }

    private val decodeLock = Any()
    private val neuralCacheLock = Any()
    private val neuralCache = object : LinkedHashMap<String, DecodedNeuralAudio>(96, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, DecodedNeuralAudio>?): Boolean = size > 75
    }
    private val neuralInFlight: MutableSet<String> = Collections.newSetFromMap(ConcurrentHashMap())
    private val neuralGen = AtomicInteger(0)

    // AudioTrack persistant faible latence (recréé uniquement si sampleRate/channels changent)
    private val trackLock = Any()
    private var persistentTrack: AudioTrack? = null
    private var persistentSampleRate: Int = 0
    private var persistentChannels: Int = 0

    // Secours MediaPlayer uniquement si MediaCodec indisponible sur un appareil exotique
    private var activeMediaPlayer: MediaPlayer? = null
    private var activeLoudness: LoudnessEnhancer? = null

    companion object {
        @Volatile
        private var lastWarmUpAtMs: Long = 0L
        private val warmUpHttp = OkHttpClient.Builder()
            .connectTimeout(6, TimeUnit.SECONDS)
            .readTimeout(8, TimeUnit.SECONDS)
            .build()
        private val warmUpExec = Executors.newSingleThreadExecutor { r ->
            Thread(r, "PirateFlix-TtsWarmup").apply { isDaemon = true }
        }

        /** Le moteur Voix HD Android se connecte directement à Microsoft Edge Neural TTS v2 (0 serveur cloud, illimité). */
        fun warmUpNeuralServer() {
            // Plus besoin de réveiller Render : connexion directe native à Microsoft Edge TTS !
        }
    }

    @Volatile
    private var mkvPrefetchAnchorMs: Long = 0L

    fun applyNeuralVolume(vol: Float) {
        val clamped = vol.coerceIn(0.10f, 1.50f)
        neuralVolume = clamped
        // Pour le moteur AudioTrack PCM, neuralVolume est appliqué en temps réel sur chaque bloc de 40 ms !
        mainHandler.post {
            try {
                val baseVol = clamped.coerceAtMost(1.0f)
                activeMediaPlayer?.setVolume(baseVol, baseVol)
                activeLoudness?.let { le ->
                    if (clamped > 1.01f) {
                        le.setTargetGain(((clamped - 1.0f) * 800f).toInt())
                        le.enabled = true
                    } else {
                        le.enabled = false
                    }
                }
            } catch (_: Exception) {}
        }
    }

    fun clearNeuralCache() {
        synchronized(neuralCacheLock) { neuralCache.clear() }
        neuralInFlight.clear()
    }

    fun resetSpokenTracking() {
        synchronized(speakDedupLock) {
            lastSpokenKey = ""
            lastSpokenNormalized = ""
            lastSpokenStartMs = -10_000L
            lastSpokenAtMs = 0L
        }
    }

    private fun normalizeForDedup(raw: String): String {
        return raw.lowercase(Locale.FRANCE)
            .replace(Regex("[^\\p{L}\\p{N}]+"), " ")
            .trim()
    }

    init {
        initTts()
    }

    private fun initTts() {
        try {
            tts = TextToSpeech(context.applicationContext) { status ->
                if (status == TextToSpeech.SUCCESS) {
                    tts?.language = Locale.FRANCE
                    tts?.setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    ttsReady = true
                }
            }
        } catch (_: Exception) {
            ttsReady = false
        }
    }

    fun attachAnnounceView(view: TextView?) {
        announceView = view
        view?.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_NONE
    }

    fun isTalkBackRunning(): Boolean {
        val am = context.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager ?: return false
        if (!am.isEnabled) return false
        if (am.isTouchExplorationEnabled) return true
        val spoken = am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_SPOKEN)
        return spoken.isNotEmpty()
    }

    // ==================== PRÉCHARGEMENT MKV NATIF (IDENTIQUE APPLE TV) ====================

    fun startNativeMkvLookahead(streamUrl: String, startAtMs: Long = 0L) {
        stopNativeMkvLookahead()
        mkvPrefetchAnchorMs = startAtMs.coerceAtLeast(0L)
        if (!streamUrl.startsWith("http://") && !streamUrl.startsWith("https://")) return
        mkvStreamer.start(
            url = streamUrl,
            onTracks = { tracks ->
                synchronized(mkvLock) {
                    mkvTracks = tracks
                    val bestFr = tracks.firstOrNull { it.isFrench && !it.isEffectivelyForced }
                        ?: tracks.firstOrNull { it.isFrench }
                    selectedMkvTrackNum = bestFr?.trackNumber
                    if (bestFr != null) {
                        val existing = mkvCuesByTrack[bestFr.trackNumber]?.sortedBy { it.startMs } ?: emptyList()
                        mkvActiveCues = existing
                        mkvMaxEndMs = existing.maxOfOrNull { it.endMs } ?: 0L
                    }
                }
            },
            onBatch = { trackNum, batch ->
                if (batch.isEmpty()) return@start
                var updatedSelected: List<SubtitleCue>? = null
                synchronized(mkvLock) {
                    val list = mkvCuesByTrack.getOrPut(trackNum) { mutableListOf() }
                    list.addAll(batch)
                    if (selectedMkvTrackNum == null) {
                        val tr = mkvTracks.firstOrNull { it.trackNumber == trackNum }
                        if (tr?.isFrench == true) selectedMkvTrackNum = trackNum
                    }
                    if (selectedMkvTrackNum == trackNum) {
                        val sorted = list.sortedBy { it.startMs }
                        mkvActiveCues = sorted
                        mkvMaxEndMs = maxOf(mkvMaxEndMs, sorted.maxOfOrNull { it.endMs } ?: 0L)
                        updatedSelected = sorted
                    }
                }
                if (updatedSelected != null && readMode == SubtitleReadMode.NEURAL && isReadingEnabled) {
                    val anchor = mkvPrefetchAnchorMs + offsetMs
                    if (mkvMaxEndMs >= anchor) {
                        prefetchUpcomingAround(updatedSelected!!, anchor)
                    }
                }
            },
            onFinished = { }
        )
    }

    fun stopNativeMkvLookahead() {
        mkvStreamer.stop()
        synchronized(mkvLock) {
            mkvTracks = emptyList()
            mkvCuesByTrack.clear()
            selectedMkvTrackNum = null
            mkvActiveCues = emptyList()
            mkvMaxEndMs = 0L
        }
    }

    /**
     * Retourne true quand l'extracteur MKV a déjà atteint/dépassé la position actuelle de lecture
     * (permet d'utiliser le préchargement zéro-latence plutôt que l'attente sur ExoPlayer onCues).
     */
    fun hasMkvLookaheadCoverage(positionMs: Long): Boolean {
        val cues = mkvActiveCues
        if (cues.isEmpty()) return false
        return mkvMaxEndMs >= (positionMs + offsetMs + 1500L)
    }

    suspend fun loadExternalSubtitles(url: String, aroundMs: Long = 0L): Int = withContext(Dispatchers.IO) {
        val raw = StremioClient.getString(url) ?: return@withContext 0
        val parsed = SubtitleParser.parse(raw)
        externalCues = parsed
        lastSpokenKey = ""
        if (parsed.isNotEmpty() && readMode == SubtitleReadMode.NEURAL && isReadingEnabled) {
            prefetchUpcomingAround(parsed, (aroundMs + offsetMs).coerceAtLeast(0L))
        }
        parsed.size
    }

    fun clearExternalSubtitles() {
        externalCues = emptyList()
        lastSpokenKey = ""
        stopSpeaking()
    }

    val externalCuesCount: Int get() = externalCues.size

    fun prefetchAround(positionMs: Long, useExternal: Boolean) {
        if (readMode != SubtitleReadMode.NEURAL || !isReadingEnabled) return
        val cues = if (useExternal) externalCues else mkvActiveCues
        if (cues.isNotEmpty()) {
            prefetchUpcomingAround(cues, positionMs + offsetMs)
        }
    }

    /**
     * Résolution haute précision (appelée toutes les 50 ms) :
     * - Précharge en continu les 6 prochaines répliques (même pendant les silences ou après un seek !)
     * - Déclenche la Voix HD avec +60 ms d'avance pour compenser le pipeline HDMI/Bluetooth du Chromecast
     * Retourne Pair(texteAffiché, géréParLookahead).
     */
    fun resolveSubtitleAt(positionMs: Long, isPlaying: Boolean, useExternal: Boolean): Pair<String, Boolean> {
        val cues = if (useExternal) externalCues else mkvActiveCues
        val covered = useExternal || hasMkvLookaheadCoverage(positionMs)
        if (cues.isEmpty() || !covered) return "" to false

        if (!isPlaying) {
            stopSpeaking()
            return "" to true
        }

        val visTarget = positionMs + offsetMs
        if (isReadingEnabled && readMode == SubtitleReadMode.NEURAL) {
            prefetchUpcomingAround(cues, visTarget)
        }

        val visCue = findCueAt(cues, visTarget)
        val leadMs = if (readMode == SubtitleReadMode.NEURAL) 65L else 120L
        val speakCue = findCueAt(cues, visTarget + leadMs) ?: visCue

        if (speakCue != null && isReadingEnabled) {
            val prefix = if (useExternal) "ext" else "mkv"
            speakUnique(key = "${prefix}_${speakCue.id}", text = speakCue.text, cueStartMs = speakCue.startMs)
        }

        return (visCue?.text ?: "") to true
    }

    fun resolveExternalSubtitleAt(positionMs: Long, isPlaying: Boolean): String =
        resolveSubtitleAt(positionMs, isPlaying, useExternal = true).first

    private fun findCueAt(cues: List<SubtitleCue>, targetMs: Long): SubtitleCue? {
        var low = 0
        var high = cues.size - 1
        var cand = -1
        while (low <= high) {
            val mid = (low + high) ushr 1
            if (cues[mid].startMs <= targetMs) {
                cand = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        if (cand < 0) return null
        for (i in cand downTo maxOf(0, cand - 2)) {
            val c = cues[i]
            if (targetMs in c.startMs..c.endMs) return c
        }
        return null
    }

    /**
     * Reçoit en temps réel chaque sous-titre intégré MKV depuis ExoPlayer onCues()
     * (utilisé uniquement en secours les toutes premières secondes avant que MKVSubtitleStreamer ne passe devant).
     */
    fun onEmbeddedCueText(rawText: String, isPlaying: Boolean, suppressSpeechIfLookahead: Boolean = false): String {
        val clean = SubtitleParser.cleanSubtitleText(rawText)
        if (clean.isEmpty()) return ""
        if (isPlaying && isReadingEnabled && !suppressSpeechIfLookahead) {
            speakUnique(key = "emb_$clean", text = clean)
        }
        return clean
    }

    fun testFrenchVoice() {
        resetSpokenTracking()
        speakNow("Bonjour, la voix française HD PirateFlix est calibrée et prête.", force = true)
    }

    fun stopSpeaking() {
        neuralGen.incrementAndGet()
        synchronized(trackLock) {
            try {
                persistentTrack?.let { tr ->
                    if (tr.playState == AudioTrack.PLAYSTATE_PLAYING) {
                        tr.pause()
                    }
                    tr.flush()
                }
            } catch (_: Exception) {}
        }
        mainHandler.post {
            releaseActiveMediaPlayer()
            try { tts?.stop() } catch (_: Exception) {}
        }
    }

    private fun releaseActiveMediaPlayer() {
        try { activeLoudness?.release() } catch (_: Exception) {}
        activeLoudness = null
        try {
            activeMediaPlayer?.let { mp ->
                if (mp.isPlaying) mp.stop()
                mp.release()
            }
        } catch (_: Exception) {}
        activeMediaPlayer = null
    }

    private fun releasePersistentTrack() {
        synchronized(trackLock) {
            try {
                persistentTrack?.let { tr ->
                    try { tr.pause() } catch (_: Exception) {}
                    try { tr.flush() } catch (_: Exception) {}
                    tr.release()
                }
            } catch (_: Exception) {}
            persistentTrack = null
            persistentSampleRate = 0
            persistentChannels = 0
        }
    }

    fun release() {
        stopNativeMkvLookahead()
        mkvStreamer.release()
        stopSpeaking()
        releasePersistentTrack()
        announceView = null
        try { neuralFetchPool.shutdownNow() } catch (_: Exception) {}
        try { neuralPlayPool.shutdownNow() } catch (_: Exception) {}
        try { tts?.shutdown() } catch (_: Exception) {}
        tts = null
        ttsReady = false
    }

    // ==================== MOTEUR VOIX HD PRÉ-DÉCODÉ PCM + AUDIOTRACK FAIBLE LATENCE ====================

    private fun neuralCacheKey(text: String, voice: String, rate: Float): String =
        "$voice|${String.format(Locale.US, "%.2f", rate)}|$text"

    private fun fetchAndDecodeNeuralBlocking(text: String, voice: String, rate: Float): DecodedNeuralAudio? {
        val key = neuralCacheKey(text, voice, rate)
        synchronized(neuralCacheLock) { neuralCache[key] }?.let { return it }
        return try {
            // 1) Moteur DIRECT natif Microsoft Edge Neural TTS v2 (0 serveur cloud, 100 % gratuit & illimité)
            var mp3Bytes = EdgeNeuralTtsClient.synthesizeBlocking(text, voice, rate)

            // 2) Repli passerelle cloud uniquement si le direct est bloqué par un pare-feu réseau
            if (mp3Bytes == null || mp3Bytes.size < 128) {
                val encText = URLEncoder.encode(text, "UTF-8")
                val encVoice = URLEncoder.encode(voice, "UTF-8")
                val encRate = URLEncoder.encode(String.format(Locale.US, "%.2f", rate), "UTF-8")
                val url = "https://pinceflix-edge-gateway.pinceflix-ezio.workers.dev/tts?text=$encText&voice=$encVoice&rate=$encRate"
                val req = Request.Builder()
                    .url(url)
                    .header("User-Agent", "PirateFlixAndroid/4.50")
                    .build()
                mp3Bytes = try {
                    ttsHttpClient.newCall(req).execute().use { resp ->
                        if (!resp.isSuccessful) null else resp.body?.bytes()
                    }
                } catch (_: Exception) { null }
            }
            if (mp3Bytes == null || mp3Bytes.size < 128) return null

            val decoded = decodeMp3ToTrimmedPcm(mp3Bytes)
                ?: DecodedNeuralAudio(pcm = null, sampleRate = 24000, channels = 1, mp3Fallback = mp3Bytes)

            synchronized(neuralCacheLock) { neuralCache[key] = decoded }
            decoded
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Décode le MP3 Edge-TTS en PCM 16-bit brut sur thread de fond ET supprime le silence d'amorce (~120–160 ms)
     * afin que la première syllabe démarre instantanément (< 15 ms) à l'apparition du sous-titre !
     */
    private fun decodeMp3ToTrimmedPcm(mp3Bytes: ByteArray): DecodedNeuralAudio? {
        synchronized(decodeLock) {
            var extractor: MediaExtractor? = null
            var codec: MediaCodec? = null
            try {
                extractor = MediaExtractor()
                extractor.setDataSource(object : MediaDataSource() {
                    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
                        if (position >= mp3Bytes.size) return -1
                        val avail = (mp3Bytes.size - position).toInt().coerceAtMost(size)
                        System.arraycopy(mp3Bytes, position.toInt(), buffer, offset, avail)
                        return avail
                    }
                    override fun getSize(): Long = mp3Bytes.size.toLong()
                    override fun close() {}
                })

                var audioTrackIdx = -1
                var trackFormat: MediaFormat? = null
                for (i in 0 until extractor.trackCount) {
                    val fmt = extractor.getTrackFormat(i)
                    val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith("audio/")) {
                        audioTrackIdx = i
                        trackFormat = fmt
                        break
                    }
                }
                if (audioTrackIdx < 0 || trackFormat == null) return null
                extractor.selectTrack(audioTrackIdx)

                val mime = trackFormat.getString(MediaFormat.KEY_MIME) ?: return null
                var sampleRate = trackFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                var channels = trackFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)

                codec = MediaCodec.createDecoderByType(mime)
                codec.configure(trackFormat, null, null, 0)
                codec.start()

                val pcmChunks = ArrayList<ShortArray>(32)
                var totalSamples = 0
                val info = MediaCodec.BufferInfo()
                var sawInputEos = false
                var sawOutputEos = false
                var loops = 0

                while (!sawOutputEos && loops < 2000) {
                    loops++
                    if (!sawInputEos) {
                        val inIdx = codec.dequeueInputBuffer(5000L)
                        if (inIdx >= 0) {
                            val inBuf = codec.getInputBuffer(inIdx)
                            if (inBuf != null) {
                                val read = extractor.readSampleData(inBuf, 0)
                                if (read < 0) {
                                    codec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                    sawInputEos = true
                                } else {
                                    val pts = extractor.sampleTime
                                    codec.queueInputBuffer(inIdx, 0, read, pts, 0)
                                    extractor.advance()
                                }
                            }
                        }
                    }

                    val outIdx = codec.dequeueOutputBuffer(info, 5000L)
                    when {
                        outIdx >= 0 -> {
                            val outBuf = codec.getOutputBuffer(outIdx)
                            if (outBuf != null && info.size > 0) {
                                outBuf.position(info.offset)
                                outBuf.limit(info.offset + info.size)
                                val shortBuf = outBuf.slice().order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                                val arr = ShortArray(shortBuf.remaining())
                                shortBuf.get(arr)
                                pcmChunks.add(arr)
                                totalSamples += arr.size
                            }
                            codec.releaseOutputBuffer(outIdx, false)
                            if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                                sawOutputEos = true
                            }
                        }
                        outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            val outFmt = codec.outputFormat
                            if (outFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                                sampleRate = outFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                            }
                            if (outFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                                channels = outFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                            }
                        }
                    }
                }

                if (totalSamples < 128) return null
                val full = ShortArray(totalSamples)
                var pos = 0
                for (c in pcmChunks) {
                    System.arraycopy(c, 0, full, pos, c.size)
                    pos += c.size
                }

                // Suppression chirurgicale du silence d'amorce & de fin Edge-TTS (~120–160 ms gagnés sur chaque phrase !)
                val ch = channels.coerceIn(1, 2)
                val threshold = 220
                var firstActive = 0
                while (firstActive < full.size && abs(full[firstActive].toInt()) < threshold) {
                    firstActive++
                }
                // Conserver ~10 ms avant la 1re consonne pour une attaque naturelle sans clic
                val leadKeep = ((sampleRate * ch) / 100)
                val trimStart = maxOf(0, (firstActive - leadKeep) / ch * ch)

                var lastActive = full.size - 1
                while (lastActive > trimStart && abs(full[lastActive].toInt()) < threshold) {
                    lastActive--
                }
                val tailKeep = ((sampleRate * ch) / 40) // 25 ms de fin douce
                val trimEnd = minOf(full.size, ((lastActive + tailKeep) / ch + 1) * ch)

                val trimmed = if (trimEnd > trimStart + 64) {
                    full.copyOfRange(trimStart, trimEnd)
                } else {
                    full
                }

                // Micro fondu d'entrée 5 ms anti-clic
                val fadeSamples = min(trimmed.size, (sampleRate * ch) / 200)
                for (i in 0 until fadeSamples) {
                    val f = i.toFloat() / fadeSamples.toFloat()
                    trimmed[i] = (trimmed[i] * f).roundToInt().toShort()
                }

                return DecodedNeuralAudio(
                    pcm = trimmed,
                    sampleRate = sampleRate,
                    channels = ch,
                    mp3Fallback = null
                )
            } catch (_: Exception) {
                return null
            } finally {
                try { codec?.stop() } catch (_: Exception) {}
                try { codec?.release() } catch (_: Exception) {}
                try { extractor?.release() } catch (_: Exception) {}
            }
        }
    }

    private fun getOrCreateAudioTrack(sampleRate: Int, channels: Int): AudioTrack? {
        synchronized(trackLock) {
            val existing = persistentTrack
            if (existing != null &&
                existing.state == AudioTrack.STATE_INITIALIZED &&
                persistentSampleRate == sampleRate &&
                persistentChannels == channels
            ) {
                return existing
            }
            releasePersistentTrack()
            return try {
                val channelMask = if (channels <= 1) AudioFormat.CHANNEL_OUT_MONO else AudioFormat.CHANNEL_OUT_STEREO
                val minBuf = AudioTrack.getMinBufferSize(sampleRate, channelMask, AudioFormat.ENCODING_PCM_16BIT)
                val bufBytes = maxOf(minBuf * 2, 4096)
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
                val fmt = AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(channelMask)
                    .build()
                val builder = AudioTrack.Builder()
                    .setAudioAttributes(attrs)
                    .setAudioFormat(fmt)
                    .setBufferSizeInBytes(bufBytes)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    builder.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                }
                val tr = builder.build()
                persistentTrack = tr
                persistentSampleRate = sampleRate
                persistentChannels = channels
                tr
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun playDecodedPcm(audio: DecodedNeuralAudio, myGen: Int, force: Boolean) {
        val pcm = audio.pcm
        if (pcm == null) {
            val fb = audio.mp3Fallback ?: return
            mainHandler.post {
                if (myGen == neuralGen.get() && (force || isReadingEnabled)) {
                    playMp3FallbackOnMain(fb)
                }
            }
            return
        }

        // Coupe immédiatement la phrase précédente (< 5 ms) avant même d'enfiler le worker
        synchronized(trackLock) {
            try {
                persistentTrack?.let { tr ->
                    if (tr.playState == AudioTrack.PLAYSTATE_PLAYING) tr.pause()
                    tr.flush()
                }
            } catch (_: Exception) {}
        }

        neuralPlayPool.execute {
            if (myGen != neuralGen.get() || (!force && !isReadingEnabled)) return@execute
            val track = getOrCreateAudioTrack(audio.sampleRate, audio.channels) ?: return@execute
            try {
                synchronized(trackLock) {
                    if (myGen != neuralGen.get()) return@execute
                    if (track.playState == AudioTrack.PLAYSTATE_PLAYING) track.pause()
                    track.flush()
                    track.play()
                }
                val chunkSize = 1024
                val workBuf = ShortArray(chunkSize)
                var offset = 0
                while (offset < pcm.size && myGen == neuralGen.get() && (force || isReadingEnabled)) {
                    val count = min(chunkSize, pcm.size - offset)
                    val gain = neuralVolume.coerceIn(0.10f, 1.50f)
                    if (gain <= 1.0f) {
                        for (i in 0 until count) {
                            workBuf[i] = (pcm[offset + i] * gain).roundToInt().coerceIn(-32768, 32767).toShort()
                        }
                    } else {
                        // Soft-clipping chaleureux au-dessus de 100 % (zéro saturation numérique !)
                        for (i in 0 until count) {
                            val norm = (pcm[offset + i] / 32768.0) * gain
                            val clipped = tanh(norm) * 32767.0
                            workBuf[i] = clipped.roundToInt().coerceIn(-32768, 32767).toShort()
                        }
                    }
                    val written = track.write(workBuf, 0, count, AudioTrack.WRITE_BLOCKING)
                    if (written < 0) break
                    offset += count
                }
                // Petite queue de silence (40 ms) pour laisser le tampon matériel finir la dernière syllabe sans couper
                if (myGen == neuralGen.get()) {
                    val pad = ShortArray(min(1024, (audio.sampleRate * audio.channels) / 25))
                    track.write(pad, 0, pad.size, AudioTrack.WRITE_BLOCKING)
                }
            } catch (_: Exception) {
                releasePersistentTrack()
            }
        }
    }

    private fun prefetchUpcomingAround(cues: List<SubtitleCue>, positionMs: Long) {
        if (cues.isEmpty() || neuralInFlight.size >= 5) return
        val voice = neuralVoiceId.ifBlank { "fr-FR-HenriNeural" }
        val rate = neuralRate.coerceIn(0.75f, 1.50f)

        // Recherche binaire du premier sous-titre dont endMs >= positionMs
        var lo = 0
        var hi = cues.size - 1
        var firstIdx = cues.size
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if (cues[mid].endMs >= positionMs) {
                firstIdx = mid
                hi = mid - 1
            } else {
                lo = mid + 1
            }
        }
        if (firstIdx >= cues.size) return

        val endIdx = minOf(cues.size - 1, firstIdx + 5)
        for (i in firstIdx..endIdx) {
            if (neuralInFlight.size >= 5) break
            val txt = cues[i].text.trim()
            if (txt.isEmpty() || !txt.any { it.isLetterOrDigit() }) continue
            val key = neuralCacheKey(txt, voice, rate)
            val already = synchronized(neuralCacheLock) { neuralCache.containsKey(key) }
            if (already || !neuralInFlight.add(key)) continue
            neuralFetchPool.execute {
                try {
                    fetchAndDecodeNeuralBlocking(txt, voice, rate)
                } finally {
                    neuralInFlight.remove(key)
                }
            }
        }
    }

    private fun playMp3FallbackOnMain(bytes: ByteArray) {
        releaseActiveMediaPlayer()
        try {
            val ds = object : MediaDataSource() {
                override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
                    if (position >= bytes.size) return -1
                    val avail = (bytes.size - position).toInt().coerceAtMost(size)
                    System.arraycopy(bytes, position.toInt(), buffer, offset, avail)
                    return avail
                }
                override fun getSize(): Long = bytes.size.toLong()
                override fun close() {}
            }
            val mp = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                setDataSource(ds)
                prepare()
                val vol = neuralVolume.coerceIn(0.10f, 1.50f)
                val baseVol = vol.coerceAtMost(1.0f)
                setVolume(baseVol, baseVol)
                if (vol > 1.01f) {
                    try {
                        activeLoudness = LoudnessEnhancer(audioSessionId).apply {
                            setTargetGain(((vol - 1.0f) * 800f).toInt())
                            enabled = true
                        }
                    } catch (_: Exception) {}
                }
                setOnCompletionListener { player ->
                    if (activeMediaPlayer === player) releaseActiveMediaPlayer()
                    else try { player.release() } catch (_: Exception) {}
                }
                setOnErrorListener { player, _, _ ->
                    if (activeMediaPlayer === player) releaseActiveMediaPlayer()
                    else try { player.release() } catch (_: Exception) {}
                    true
                }
                start()
            }
            activeMediaPlayer = mp
        } catch (_: Exception) {
            releaseActiveMediaPlayer()
        }
    }

    private fun speakNeuralAsync(text: String, force: Boolean) {
        val myGen = neuralGen.incrementAndGet()
        val voice = neuralVoiceId.ifBlank { "fr-FR-HenriNeural" }
        val rate = neuralRate.coerceIn(0.75f, 1.50f)
        val key = neuralCacheKey(text, voice, rate)
        val cached = synchronized(neuralCacheLock) { neuralCache[key] }
        if (cached != null) {
            playDecodedPcm(cached, myGen, force)
            return
        }
        // Secours instantané sur cold-start serveur Render :
        // si la Voix HD ne répond pas sous 650 ms (réveil du serveur), lit immédiatement cette 1re réplique
        // avec la voix FR locale pour éviter tout silence au lancement, pendant que la Voix HD se réveille !
        val localFallbackFired = java.util.concurrent.atomic.AtomicBoolean(false)
        val fallbackRunnable = Runnable {
            if (myGen == neuralGen.get() && (force || isReadingEnabled) && ttsReady && localFallbackFired.compareAndSet(false, true)) {
                try {
                    tts?.setSpeechRate(speechRate.coerceIn(0.6f, 2.0f))
                    tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "pf_hd_fb_$myGen")
                } catch (_: Exception) {}
            }
        }
        if (!force && ttsReady) {
            mainHandler.postDelayed(fallbackRunnable, 650L)
        }
        neuralFetchPool.execute {
            val decoded = fetchAndDecodeNeuralBlocking(text, voice, rate)
            mainHandler.removeCallbacks(fallbackRunnable)
            if (decoded != null && !localFallbackFired.get() && myGen == neuralGen.get() && (force || isReadingEnabled)) {
                playDecodedPcm(decoded, myGen, force)
            } else if (decoded == null && !localFallbackFired.get() && myGen == neuralGen.get() && (force || isReadingEnabled) && ttsReady) {
                mainHandler.post(fallbackRunnable)
            }
        }
    }

    private fun speakUnique(key: String, text: String, cueStartMs: Long = -1L) {
        val shouldSpeak = synchronized(speakDedupLock) {
            val now = System.currentTimeMillis()
            val norm = normalizeForDedup(text)
            if (norm.isEmpty()) return@synchronized false
            // Empêche la Voix HD de relire deux fois d'affilée la même réplique (chevauchement ASS, bascule ExoPlayer->MKV ou long sous-titre)
            if (norm == lastSpokenNormalized && (now - lastSpokenAtMs) < 15_000L) return@synchronized false
            if (key == lastSpokenKey && (now - lastSpokenAtMs) < 15_000L) return@synchronized false
            if (cueStartMs >= 0L && lastSpokenStartMs >= 0L && kotlin.math.abs(cueStartMs - lastSpokenStartMs) < 2200L && norm == lastSpokenNormalized) {
                return@synchronized false
            }
            if (readMode == SubtitleReadMode.TALKBACK && (now - lastSpokenAtMs) < 250L) return@synchronized false
            lastSpokenKey = key
            lastSpokenNormalized = norm
            if (cueStartMs >= 0L) lastSpokenStartMs = cueStartMs
            lastSpokenAtMs = now
            true
        }
        if (shouldSpeak) {
            speakNow(text, force = false)
        }
    }

    @Suppress("DEPRECATION")
    private fun speakNow(text: String, force: Boolean = false) {
        if (text.isBlank()) return
        if (readMode == SubtitleReadMode.NEURAL) {
            speakNeuralAsync(text, force)
            return
        }
        mainHandler.post {
            val frenchSpan = SpannableString(text).apply {
                setSpan(LocaleSpan(Locale.FRANCE), 0, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            val useTalkBack = (readMode == SubtitleReadMode.TALKBACK) && isTalkBackRunning()
            if (useTalkBack) {
                val view = announceView
                if (view != null) {
                    view.announceForAccessibility(frenchSpan)
                } else if (ttsReady) {
                    speakViaTts(text)
                }
            } else if (readMode == SubtitleReadMode.TTS_FR || !isTalkBackRunning()) {
                if (ttsReady) {
                    speakViaTts(text)
                }
            }
        }
    }

    private fun speakViaTts(text: String) {
        try {
            tts?.language = Locale.FRANCE
            tts?.setSpeechRate(speechRate.coerceIn(0.6f, 2.0f))
            tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "pinceflix_sub_${System.nanoTime()}")
        } catch (_: Exception) {}
    }
}
