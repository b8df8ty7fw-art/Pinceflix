package com.pirateflix.app.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.net.URLDecoder
import java.net.URLEncoder
import java.util.UUID
import java.util.concurrent.TimeUnit

data class WatchPartyMedia(
    val id: String,
    val type: String,
    val name: String,
    val poster: String? = null,
    val episodeId: String? = null
) {
    fun toPreview(): MetaPreview {
        val baseId = id.substringBefore(":")
        return MetaPreview(
            id = baseId,
            type = if (type == "series") "series" else "movie",
            name = name.ifBlank { baseId },
            poster = poster?.takeIf { it.isNotBlank() } ?: "https://images.metahub.space/poster/medium/$baseId/img",
            background = "https://images.metahub.space/background/medium/$baseId/img"
        )
    }
}

data class WatchPartyMember(
    val id: String,
    val name: String,
    val isHost: Boolean,
    val lastSeenMs: Long
)

data class WatchPartyChatItem(
    val id: String = UUID.randomUUID().toString(),
    val author: String,
    val text: String,
    val isSystem: Boolean = false
)

data class WatchPartyRemoteControl(
    val nonce: Long,
    val action: String, // "play" | "pause" | "seek" | "state"
    val positionSec: Double,
    val playing: Boolean,
    val senderName: String,
    val forceSeek: Boolean
)

data class WatchPartyFloatingReaction(
    val nonce: Long,
    val emoji: String,
    val author: String
)

object WatchPartyManager {
    private const val RELAY_BASE = "https://ntfy.envs.net"
    private const val TOPIC_PREFIX = "pirateflix-wp-"
    private const val SHARE_ORIGIN = "https://b8df8ty7fw-art.github.io/PirateFlix/"

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val streamClient = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS)
        .retryOnConnectionFailure(true)
        .build()
    private val postClient = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(8, TimeUnit.SECONDS)
        .build()

    val clientId: String = "wp_and_${UUID.randomUUID().toString().take(8)}"

    var roomCode by mutableStateOf("")
        private set
    var isHost by mutableStateOf(false)
        private set
    var hostId by mutableStateOf("")
        private set
    var hostOnly by mutableStateOf(false)
        private set
    var currentMedia by mutableStateOf<WatchPartyMedia?>(null)
        private set
    var statusText by mutableStateOf("Prêt")
        private set
    var lastToast by mutableStateOf<Pair<Long, String>?>(null)
        private set
    var remoteControl by mutableStateOf<WatchPartyRemoteControl?>(null)
        private set
    var pendingOpenMedia by mutableStateOf<Pair<Long, WatchPartyMedia>?>(null)
        private set
    var floatingReaction by mutableStateOf<WatchPartyFloatingReaction?>(null)
        private set
    var suppressLocalUntilMs by mutableLongStateOf(0L)

    val members = mutableStateListOf<WatchPartyMember>()
    val chatMessages = mutableStateListOf<WatchPartyChatItem>()

    private var streamJob: Job? = null
    private var seq = 0
    private var myDisplayName: String = "Ami"
    private var lastAutoOpenedKey: String = ""

    val isActive: Boolean get() = roomCode.isNotBlank()

    fun generateCode(): String {
        val alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        return buildString(6) { repeat(6) { append(alphabet.random()) } }
    }

    fun parseShareInput(raw: String): Pair<String, WatchPartyMedia?>? {
        val s = raw.trim()
        if (s.isBlank()) return null
        val schemeMatch = Regex("""pirateflix://wp/([a-zA-Z0-9]{4,12})""").find(s)
        if (schemeMatch != null) {
            return schemeMatch.groupValues[1].uppercase() to null
        }
        if (s.contains("wp=")) {
            val query = s.substringAfter("?", s)
            val params = query.split("&").mapNotNull { kv ->
                val idx = kv.indexOf('=')
                if (idx <= 0) null
                else runCatching {
                    URLDecoder.decode(kv.substring(0, idx), "UTF-8") to URLDecoder.decode(kv.substring(idx + 1), "UTF-8")
                }.getOrNull()
            }.toMap()
            val code = (params["wp"] ?: "").uppercase().replace(Regex("[^A-Z0-9]"), "")
            if (code.length in 4..12) {
                val id = params["id"]?.trim().orEmpty()
                val media = if (id.isNotBlank()) {
                    WatchPartyMedia(
                        id = id,
                        type = if (params["t"] == "series") "series" else "movie",
                        name = params["n"]?.takeIf { it.isNotBlank() } ?: id,
                        episodeId = params["ep"]?.takeIf { it.isNotBlank() }
                    )
                } else null
                return code to media
            }
        }
        val clean = s.uppercase().replace(Regex("[^A-Z0-9]"), "")
        return if (clean.length in 4..12) (clean to null) else null
    }

    fun buildShareUrl(code: String = roomCode, media: WatchPartyMedia? = currentMedia): String {
        if (code.isBlank()) return SHARE_ORIGIN
        val sb = StringBuilder(SHARE_ORIGIN).append("?wp=").append(URLEncoder.encode(code, "UTF-8"))
        if (media != null) {
            sb.append("&t=").append(if (media.type == "series") "series" else "movie")
            sb.append("&id=").append(URLEncoder.encode(media.id.substringBefore(":"), "UTF-8"))
            if (!media.episodeId.isNullOrBlank()) {
                sb.append("&ep=").append(URLEncoder.encode(media.episodeId, "UTF-8"))
            }
            if (media.name.isNotBlank()) {
                sb.append("&n=").append(URLEncoder.encode(media.name.take(80), "UTF-8"))
            }
        }
        return sb.toString()
    }

    fun createRoom(media: WatchPartyMedia?, myName: String): String {
        val code = generateCode()
        connectRoom(code, asHost = true, initialMedia = media, myName = myName)
        return code
    }

    fun joinRoom(rawInput: String, myName: String): Boolean {
        val parsed = parseShareInput(rawInput) ?: return false
        connectRoom(parsed.first, asHost = false, initialMedia = parsed.second, myName = myName)
        if (parsed.second != null) {
            val k = "${parsed.second!!.type}:${parsed.second!!.id}:${parsed.second!!.episodeId.orEmpty()}"
            lastAutoOpenedKey = k
            pendingOpenMedia = System.currentTimeMillis() to parsed.second!!
        }
        return true
    }

    private fun connectRoom(code: String, asHost: Boolean, initialMedia: WatchPartyMedia?, myName: String) {
        disconnectInternal(sendBye = false)
        myDisplayName = myName.trim().ifBlank { "Ami" }.take(24)
        roomCode = code
        isHost = asHost
        hostId = if (asHost) clientId else ""
        hostOnly = false
        currentMedia = initialMedia
        lastAutoOpenedKey = ""
        statusText = if (asHost) "🟢 Hôte • Synchro active" else "🟢 Connecté • Synchro active"
        members.clear()
        members.add(WatchPartyMember(clientId, myDisplayName, asHost, System.currentTimeMillis()))
        chatMessages.clear()
        addChat("", if (asHost) "Salle $code créée. Partagez le lien à vos amis !" else "Connexion à la salle $code...", isSystem = true)

        val topic = "$TOPIC_PREFIX${code.lowercase()}"
        streamJob = scope.launch {
            publish(JSONObject().put("op", "hello"))
            while (isActive && roomCode == code) {
                try {
                    val req = Request.Builder().url("$RELAY_BASE/$topic/json").get().build()
                    streamClient.newCall(req).execute().use { resp ->
                        val source = resp.body?.source() ?: return@use
                        while (isActive && roomCode == code) {
                            val line = source.readUtf8Line() ?: break
                            if (line.isBlank()) continue
                            runCatching {
                                val outer = JSONObject(line)
                                when (outer.optString("event")) {
                                    "open" -> publish(JSONObject().put("op", "hello"))
                                    "message" -> {
                                        val inner = outer.optString("message", "")
                                        if (inner.isNotBlank()) handleIncoming(inner)
                                    }
                                }
                            }
                        }
                    }
                } catch (_: Exception) {
                    delay(1800)
                }
            }
        }
    }

    fun leaveRoom() {
        disconnectInternal(sendBye = true)
    }

    private fun disconnectInternal(sendBye: Boolean) {
        val prevCode = roomCode
        if (sendBye && prevCode.isNotBlank()) {
            scope.launch { publishToCode(prevCode, JSONObject().put("op", "bye")) }
        }
        streamJob?.cancel()
        streamJob = null
        roomCode = ""
        isHost = false
        hostId = ""
        hostOnly = false
        currentMedia = null
        members.clear()
        statusText = "Déconnecté"
    }

    fun updateActiveMedia(media: WatchPartyMedia) {
        currentMedia = media
        if (isActive && isHost) {
            scope.launch {
                publish(JSONObject().put("op", "media").put("media", mediaToJson(media)).put("pos", 0.0).put("playing", true))
            }
        }
    }

    fun sendControl(action: String, posSec: Double, playing: Boolean) {
        if (!isActive) return
        if (System.currentTimeMillis() < suppressLocalUntilMs) return
        if (hostOnly && !isHost) return
        scope.launch {
            publish(
                JSONObject()
                    .put("op", "control")
                    .put("action", action)
                    .put("pos", posSec.coerceAtLeast(0.0))
                    .put("playing", playing)
                    .put("seq", ++seq)
            )
        }
    }

    fun sendStateHeartbeat(media: WatchPartyMedia?, posSec: Double, playing: Boolean) {
        if (!isActive) return
        if (media != null) currentMedia = media
        upsertMember(clientId, myDisplayName, isHost)
        if (!isHost) return
        val m = media ?: currentMedia
        scope.launch {
            val obj = JSONObject()
                .put("op", "state")
                .put("hostId", clientId)
                .put("hostName", myDisplayName)
                .put("hostOnly", hostOnly)
                .put("pos", posSec.coerceAtLeast(0.0))
                .put("playing", playing)
                .put("seq", ++seq)
            if (m != null) obj.put("media", mediaToJson(m))
            publish(obj)
        }
    }

    fun sendReaction(emoji: String) {
        if (!isActive) return
        val now = System.currentTimeMillis()
        floatingReaction = WatchPartyFloatingReaction(now, emoji, myDisplayName)
        addChat(myDisplayName, emoji, isSystem = false)
        scope.launch { publish(JSONObject().put("op", "react").put("emoji", emoji)) }
    }

    fun sendChat(text: String) {
        val clean = text.trim().take(220)
        if (!isActive || clean.isBlank()) return
        addChat(myDisplayName, clean, isSystem = false)
        scope.launch { publish(JSONObject().put("op", "chat").put("text", clean)) }
    }

    fun requestResync() {
        if (!isActive) return
        scope.launch { publish(JSONObject().put("op", "hello")) }
    }

    fun setHostOnlyMode(enabled: Boolean) {
        if (!isActive || !isHost) return
        hostOnly = enabled
        addChat("", if (enabled) "🔒 Contrôle réservé à l'hôte." else "🔓 Tous les membres peuvent contrôler la lecture.", isSystem = true)
        scope.launch { publish(JSONObject().put("op", "hostOnly").put("hostOnly", enabled)) }
    }

    fun clearPendingOpenMedia() { pendingOpenMedia = null }

    private fun mediaToJson(m: WatchPartyMedia): JSONObject = JSONObject()
        .put("id", m.id.substringBefore(":"))
        .put("type", m.type)
        .put("name", m.name)
        .put("poster", m.poster ?: "")
        .put("episodeId", m.episodeId ?: JSONObject.NULL)

    private fun parseMediaJson(o: JSONObject?): WatchPartyMedia? {
        if (o == null) return null
        val id = o.optString("id", "").trim()
        if (id.isBlank()) return null
        return WatchPartyMedia(
            id = id,
            type = o.optString("type", "movie").ifBlank { "movie" },
            name = o.optString("name", id).ifBlank { id },
            poster = o.optString("poster", "").takeIf { it.isNotBlank() },
            episodeId = if (o.isNull("episodeId")) null else o.optString("episodeId", "").takeIf { it.isNotBlank() }
        )
    }

    private fun publish(payload: JSONObject) {
        publishToCode(roomCode, payload)
    }

    private fun publishToCode(code: String, payload: JSONObject) {
        if (code.isBlank()) return
        val topic = "$TOPIC_PREFIX${code.lowercase()}"
        val bodyStr = payload
            .put("room", code)
            .put("senderId", clientId)
            .put("senderName", myDisplayName)
            .put("sentAt", System.currentTimeMillis())
            .toString()
        runCatching {
            val req = Request.Builder()
                .url("$RELAY_BASE/$topic")
                .post(bodyStr.toRequestBody("text/plain; charset=utf-8".toMediaType()))
                .build()
            postClient.newCall(req).execute().close()
        }
    }

    private suspend fun handleIncoming(raw: String) {
        val msg = runCatching { JSONObject(raw) }.getOrNull() ?: return
        val op = msg.optString("op", "")
        val msgRoom = msg.optString("room", "")
        val senderId = msg.optString("senderId", "")
        val senderName = msg.optString("senderName", "Ami").ifBlank { "Ami" }
        if (op.isBlank() || msgRoom != roomCode || senderId == clientId) return
        val sentAt = msg.optLong("sentAt", System.currentTimeMillis())
        val latencySec = ((System.currentTimeMillis() - sentAt) / 1000.0).coerceIn(0.0, 8.0)

        withContext(Dispatchers.Main) {
            val msgHostId = msg.optString("hostId", "").ifBlank { hostId }
            upsertMember(senderId, senderName, senderId == msgHostId && msgHostId.isNotBlank())

            when (op) {
                "hello" -> {
                    addChat("", "$senderName a rejoint la Watch Party.", isSystem = true)
                    lastToast = System.currentTimeMillis() to "👥 $senderName a rejoint la Watch Party"
                    if (isHost) {
                        val m = currentMedia
                        scope.launch {
                            val obj = JSONObject()
                                .put("op", "state")
                                .put("hostId", clientId)
                                .put("hostName", myDisplayName)
                                .put("hostOnly", hostOnly)
                                .put("pos", lastKnownHostPosSec)
                                .put("playing", lastKnownHostPlaying)
                                .put("seq", ++seq)
                            if (m != null) obj.put("media", mediaToJson(m))
                            publish(obj)
                        }
                    }
                }
                "bye" -> {
                    members.removeAll { it.id == senderId }
                    addChat("", "$senderName a quitté la salle.", isSystem = true)
                }
                "state" -> {
                    if (msgHostId.isNotBlank()) hostId = msgHostId
                    if (msg.has("hostOnly")) hostOnly = msg.optBoolean("hostOnly", false)
                    val m = parseMediaJson(msg.optJSONObject("media"))
                    if (m != null) {
                        currentMedia = m
                        val k = "${m.type}:${m.id}:${m.episodeId.orEmpty()}"
                        if (k != lastAutoOpenedKey) {
                            lastAutoOpenedKey = k
                            pendingOpenMedia = System.currentTimeMillis() to m
                        }
                    }
                    val playing = msg.optBoolean("playing", false)
                    val targetPos = msg.optDouble("pos", 0.0) + if (playing) latencySec else 0.0
                    remoteControl = WatchPartyRemoteControl(System.currentTimeMillis(), "state", targetPos, playing, senderName, forceSeek = false)
                }
                "control" -> {
                    if (hostOnly && senderId != hostId) return@withContext
                    val action = msg.optString("action", "seek")
                    val playing = msg.optBoolean("playing", false)
                    val targetPos = msg.optDouble("pos", 0.0) + if (playing) latencySec else 0.0
                    remoteControl = WatchPartyRemoteControl(System.currentTimeMillis(), action, targetPos, playing, senderName, forceSeek = (action == "seek"))
                    val actLbl = when (action) {
                        "pause" -> "a mis en pause"
                        "play" -> "a relancé la lecture"
                        else -> "a déplacé la lecture"
                    }
                    lastToast = System.currentTimeMillis() to "👥 $senderName $actLbl"
                }
                "media" -> {
                    val m = parseMediaJson(msg.optJSONObject("media"))
                    if (m != null) {
                        currentMedia = m
                        val k = "${m.type}:${m.id}:${m.episodeId.orEmpty()}"
                        lastAutoOpenedKey = k
                        pendingOpenMedia = System.currentTimeMillis() to m
                        addChat("", "$senderName a lancé « ${m.name} ».", isSystem = true)
                    }
                }
                "react" -> {
                    val emoji = msg.optString("emoji", "")
                    if (emoji.isNotBlank()) {
                        floatingReaction = WatchPartyFloatingReaction(System.currentTimeMillis(), emoji, senderName)
                        addChat(senderName, emoji, isSystem = false)
                    }
                }
                "chat" -> {
                    val txt = msg.optString("text", "")
                    if (txt.isNotBlank()) {
                        addChat(senderName, txt, isSystem = false)
                        lastToast = System.currentTimeMillis() to "💬 $senderName : ${txt.take(60)}"
                    }
                }
                "hostOnly" -> {
                    hostOnly = msg.optBoolean("hostOnly", false)
                    addChat("", if (hostOnly) "🔒 Contrôle réservé à l'hôte." else "🔓 Tous les membres peuvent contrôler la lecture.", isSystem = true)
                }
            }
        }
    }

    @Volatile var lastKnownHostPosSec: Double = 0.0
    @Volatile var lastKnownHostPlaying: Boolean = false

    private fun upsertMember(id: String, name: String, isH: Boolean) {
        val now = System.currentTimeMillis()
        members.removeAll { it.id != clientId && now - it.lastSeenMs > 45_000L }
        val idx = members.indexOfFirst { it.id == id }
        val entry = WatchPartyMember(id, name, isH, now)
        if (idx >= 0) members[idx] = entry else members.add(entry)
    }

    private fun addChat(author: String, text: String, isSystem: Boolean) {
        chatMessages.add(WatchPartyChatItem(author = author, text = text, isSystem = isSystem))
        if (chatMessages.size > 60) chatMessages.removeAt(0)
    }
}
