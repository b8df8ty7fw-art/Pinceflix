package com.pirateflix.app.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

data class NuvioSession(
    val email: String,
    val accessToken: String,
    val refreshToken: String,
    val expiresAtMs: Long
)

data class NuvioRemoteProfile(
    val profileIndex: Int,
    val name: String,
    val avatarColorHex: String?,
    val manifestURL: String,
    val extraManifestURLs: List<String> = emptyList(),
    val avatarUrl: String? = null
)

data class NuvioProgressRow(
    val contentId: String,
    val contentType: String,
    val videoId: String,
    val season: Int?,
    val episode: Int?,
    val positionMs: Long,
    val durationMs: Long,
    val lastWatchedMs: Long
)

data class NuvioCredsBundle(
    val tmdbKey: String? = null,
    val traktClientId: String? = null,
    val traktClientSecret: String? = null,
    val simklClientId: String? = null
)

class NuvioSyncService(context: Context) {
    private val prefs = context.getSharedPreferences("pinceflix_nuvio_v1", Context.MODE_PRIVATE)
    private val baseUrl = "https://api.nuvio.tv"
    private val apiKey = "sb_publishable_1Clq8rlTVACkdcZuqr6_AD__xUUC_EN"
    private val jsonType = "application/json; charset=utf-8".toMediaType()

    fun loadSession(): NuvioSession? {
        val raw = prefs.getString("session", null) ?: return null
        return try {
            val o = JSONObject(raw)
            NuvioSession(
                email = o.getString("email"),
                accessToken = o.getString("accessToken"),
                refreshToken = o.getString("refreshToken"),
                expiresAtMs = o.getLong("expiresAtMs")
            )
        } catch (_: Exception) { null }
    }

    fun saveSession(session: NuvioSession?) {
        if (session == null) {
            prefs.edit().remove("session").apply()
        } else {
            val o = JSONObject()
                .put("email", session.email)
                .put("accessToken", session.accessToken)
                .put("refreshToken", session.refreshToken)
                .put("expiresAtMs", session.expiresAtMs)
            prefs.edit().putString("session", o.toString()).apply()
        }
    }

    suspend fun signIn(email: String, password: String): Result<NuvioSession> = withContext(Dispatchers.IO) {
        try {
            val body = JSONObject().put("email", email.trim()).put("password", password).toString()
            val req = Request.Builder()
                .url("$baseUrl/auth/v1/token?grant_type=password")
                .header("apikey", apiKey)
                .post(body.toRequestBody(jsonType))
                .build()
            StremioClient.http.newCall(req).execute().use { resp ->
                val txt = resp.body?.string().orEmpty()
                if (!resp.isSuccessful) return@withContext Result.failure(Exception("Identifiants Nuvio invalides (HTTP ${resp.code})"))
                val o = JSONObject(txt)
                val ttl = maxOf(60L, o.optLong("expires_in", 3600L) - 60L)
                val sess = NuvioSession(
                    email = o.optJSONObject("user")?.optString("email")?.takeIf { it.isNotBlank() } ?: email.trim(),
                    accessToken = o.getString("access_token"),
                    refreshToken = o.getString("refresh_token"),
                    expiresAtMs = System.currentTimeMillis() + ttl * 1000L
                )
                saveSession(sess)
                Result.success(sess)
            }
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    suspend fun startQRLogin(deviceName: String): Result<QRLoginSession> = withContext(Dispatchers.IO) {
        try {
            val sReq = Request.Builder()
                .url("$baseUrl/auth/v1/signup")
                .header("apikey", apiKey)
                .header("Authorization", "Bearer $apiKey")
                .post(JSONObject().put("data", JSONObject()).toString().toRequestBody(jsonType))
                .build()
            val anonToken = StremioClient.http.newCall(sReq).execute().use { resp ->
                if (!resp.isSuccessful) throw Exception("Init QR Nuvio échoué (HTTP ${resp.code})")
                JSONObject(resp.body?.string().orEmpty()).getString("access_token")
            }
            val nonce = UUID.randomUUID().toString().replace("-", "").lowercase()
            val payload = JSONObject()
                .put("p_device_nonce", nonce)
                .put("p_redirect_base_url", "https://nuvio.tv/link")
                .put("p_device_type", "tv")
                .put("p_device_name", deviceName)
            val dReq = Request.Builder()
                .url("$baseUrl/rest/v1/rpc/start_device_login_session")
                .header("apikey", apiKey)
                .header("Authorization", "Bearer $anonToken")
                .post(payload.toString().toRequestBody(jsonType))
                .build()
            StremioClient.http.newCall(dReq).execute().use { resp ->
                if (!resp.isSuccessful) throw Exception("Génération QR Nuvio échouée (HTTP ${resp.code})")
                val arr = JSONArray(resp.body?.string().orEmpty())
                val row = arr.getJSONObject(0)
                val userCode = row.getString("user_code")
                val verUri = row.optString("verification_uri", "https://nuvio.tv/link")
                val complete = row.optString("verification_uri_complete", "$verUri?code=$userCode")
                Result.success(
                    QRLoginSession(
                        provider = "nuvio",
                        deviceCode = row.getString("device_code"),
                        userCode = userCode,
                        verificationURI = verUri,
                        qrURL = complete,
                        intervalSeconds = maxOf(2, row.optInt("poll_interval_seconds", 3)),
                        anonToken = anonToken,
                        deviceNonce = nonce
                    )
                )
            }
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    suspend fun pollQRLogin(qr: QRLoginSession): String = withContext(Dispatchers.IO) {
        try {
            val payload = JSONObject()
                .put("p_code", qr.deviceCode)
                .put("p_device_nonce", qr.deviceNonce)
            val req = Request.Builder()
                .url("$baseUrl/rest/v1/rpc/poll_tv_login_session")
                .header("apikey", apiKey)
                .header("Authorization", "Bearer ${qr.anonToken}")
                .post(payload.toString().toRequestBody(jsonType))
                .build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext "pending"
                val arr = JSONArray(resp.body?.string().orEmpty())
                arr.optJSONObject(0)?.optString("status", "pending")?.lowercase() ?: "pending"
            }
        } catch (_: Exception) { "pending" }
    }

    suspend fun exchangeQRLogin(qr: QRLoginSession): Result<NuvioSession> = withContext(Dispatchers.IO) {
        try {
            val payload = JSONObject()
                .put("code", qr.deviceCode)
                .put("device_nonce", qr.deviceNonce)
            val req = Request.Builder()
                .url("$baseUrl/functions/v1/tv-logins-exchange")
                .header("apikey", apiKey)
                .header("Authorization", "Bearer ${qr.anonToken}")
                .post(payload.toString().toRequestBody(jsonType))
                .build()
            val ex = StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) throw Exception("Validation QR Nuvio échouée (HTTP ${resp.code})")
                JSONObject(resp.body?.string().orEmpty())
            }
            val access = ex.getString("access_token")
            val refresh = ex.getString("refresh_token")
            val ttl = maxOf(60L, ex.optLong("expires_in", 3600L) - 60L)
            var email = "Compte Nuvio"
            try {
                val uReq = Request.Builder()
                    .url("$baseUrl/auth/v1/user")
                    .header("apikey", apiKey)
                    .header("Authorization", "Bearer $access")
                    .build()
                StremioClient.http.newCall(uReq).execute().use { ur ->
                    if (ur.isSuccessful) {
                        JSONObject(ur.body?.string().orEmpty()).optString("email").takeIf { it.isNotBlank() }?.let { email = it }
                    }
                }
            } catch (_: Exception) {}
            val sess = NuvioSession(email, access, refresh, System.currentTimeMillis() + ttl * 1000L)
            saveSession(sess)
            Result.success(sess)
        } catch (e: Exception) {
            Result.failure(e)
        }
    }

    private suspend fun validToken(): String? = withContext(Dispatchers.IO) {
        val sess = loadSession() ?: return@withContext null
        if (sess.expiresAtMs > System.currentTimeMillis() + 60_000L) return@withContext sess.accessToken
        try {
            val req = Request.Builder()
                .url("$baseUrl/auth/v1/token?grant_type=refresh_token")
                .header("apikey", apiKey)
                .post(JSONObject().put("refresh_token", sess.refreshToken).toString().toRequestBody(jsonType))
                .build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext sess.accessToken
                val o = JSONObject(resp.body?.string().orEmpty())
                val ttl = maxOf(60L, o.optLong("expires_in", 3600L) - 60L)
                val updated = sess.copy(
                    accessToken = o.getString("access_token"),
                    refreshToken = o.optString("refresh_token", sess.refreshToken),
                    expiresAtMs = System.currentTimeMillis() + ttl * 1000L
                )
                saveSession(updated)
                updated.accessToken
            }
        } catch (_: Exception) { sess.accessToken }
    }

    private suspend fun rpcRaw(name: String, params: JSONObject): String? = withContext(Dispatchers.IO) {
        val tok = validToken() ?: return@withContext null
        try {
            val req = Request.Builder()
                .url("$baseUrl/rest/v1/rpc/$name")
                .header("apikey", apiKey)
                .header("Authorization", "Bearer $tok")
                .post(params.toString().toRequestBody(jsonType))
                .build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) null else resp.body?.string()
            }
        } catch (_: Exception) { null }
    }

    private suspend fun restGet(path: String): String? = withContext(Dispatchers.IO) {
        val tok = validToken() ?: return@withContext null
        try {
            val req = Request.Builder()
                .url("$baseUrl/rest/v1/$path")
                .header("apikey", apiKey)
                .header("Authorization", "Bearer $tok")
                .build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) null else resp.body?.string()
            }
        } catch (_: Exception) { null }
    }

    private fun extractEnabledManifests(rows: JSONArray?): List<String> {
        if (rows == null) return emptyList()
        val urls = mutableListOf<String>()
        for (i in 0 until rows.length()) {
            val r = rows.optJSONObject(i) ?: continue
            if (r.has("enabled") && !r.optBoolean("enabled", true)) continue
            val u = r.optString("url").trim()
            if (u.startsWith("http")) {
                val norm = if (u.endsWith("/manifest.json")) u else "${u.trimEnd('/')}/manifest.json"
                if (!urls.contains(norm)) urls.add(norm)
            }
        }
        return urls
    }

    private fun pickBestManifest(rows: JSONArray?): String? {
        val urls = extractEnabledManifests(rows)
        return urls.firstOrNull { it.lowercase().contains("aiostreams") }
            ?: urls.firstOrNull { !it.lowercase().contains("cinemeta") }
            ?: urls.firstOrNull()
    }

    suspend fun pullProfilesWithAddons(): List<NuvioRemoteProfile> {
        val profTxt = restGet("profiles?select=*&order=profile_index.asc") ?: return emptyList()
        val profArr = try { JSONArray(profTxt) } catch (_: Exception) { return emptyList() }
        val primaryAddons = restGet("addons?select=*&profile_id=eq.1&order=sort_order.asc")?.let { try { JSONArray(it) } catch (_: Exception) { null } }
        val allAddons = restGet("addons?select=*&order=profile_id.asc,sort_order.asc")?.let { try { JSONArray(it) } catch (_: Exception) { null } }

        val out = mutableListOf<NuvioRemoteProfile>()
        for (i in 0 until profArr.length()) {
            val p = profArr.optJSONObject(i) ?: continue
            val idx = p.optInt("profile_index", i + 1)
            val name = p.optString("name").trim().ifEmpty { if (idx == 1) "Profil principal" else "Profil $idx" }
            val color = p.optString("avatar_color_hex").takeIf { it.isNotBlank() }
            val avatarUrl = p.optString("avatar_url").trim().takeIf { it.startsWith("http") }
            val usesPrimary = p.optBoolean("uses_primary_addons", false)

            val own = if (usesPrimary || idx == 1) primaryAddons
            else restGet("addons?select=*&profile_id=eq.$idx&order=sort_order.asc")?.let { try { JSONArray(it) } catch (_: Exception) { null } }
            val extras = extractEnabledManifests(own)
            val manifest = pickBestManifest(own) ?: pickBestManifest(primaryAddons) ?: pickBestManifest(allAddons) ?: continue
            out.add(NuvioRemoteProfile(idx, name, color, manifest, extras, avatarUrl))
        }
        return out.sortedBy { it.profileIndex }
    }

    suspend fun pullProviderCredentials(profileIndex: Int): NuvioCredsBundle {
        var tmdb: String? = null
        var traktId: String? = null
        var traktSecret: String? = null
        var simklId: String? = null
        val candidates = if (profileIndex == 1) listOf(1) else listOf(profileIndex, 1)
        for (pid in candidates) {
            val txt = rpcRaw("sync_pull_provider_credentials", JSONObject().put("p_profile_id", pid)) ?: continue
            val arr = try { JSONArray(txt) } catch (_: Exception) { continue }
            for (i in 0 until arr.length()) {
                val row = arr.optJSONObject(i) ?: continue
                val prov = row.optString("provider").trim().lowercase()
                val cj = row.optJSONObject("credential_json")
                    ?: row.optString("credential_json").takeIf { it.startsWith("{") }?.let { try { JSONObject(it) } catch (_: Exception) { null } }
                    ?: continue
                when (prov) {
                    "tmdb" -> if (pid == profileIndex && tmdb == null) tmdb = cj.optString("api_key").ifBlank { cj.optString("apiKey") }.takeIf { it.isNotBlank() }
                    "trakt" -> {
                        if (traktId == null) traktId = cj.optString("client_id").takeIf { it.isNotBlank() }
                        if (traktSecret == null) traktSecret = cj.optString("client_secret").takeIf { it.isNotBlank() }
                    }
                    "simkl" -> if (simklId == null) simklId = cj.optString("client_id").takeIf { it.isNotBlank() }
                }
            }
        }
        return NuvioCredsBundle(tmdb, traktId, traktSecret, simklId)
    }

    suspend fun pushTrackerCredentials(profileIndex: Int, traktId: String?, traktSecret: String?, simklId: String?) {
        val rows = JSONArray()
        if (!traktId.isNullOrBlank() && !traktSecret.isNullOrBlank()) {
            rows.put(JSONObject().put("provider", "trakt").put("credential_json", JSONObject().put("client_id", traktId).put("client_secret", traktSecret)))
        }
        if (!simklId.isNullOrBlank()) {
            rows.put(JSONObject().put("provider", "simkl").put("credential_json", JSONObject().put("client_id", simklId)))
        }
        if (rows.length() == 0) return
        rpcRaw("sync_push_provider_credentials", JSONObject().put("p_profile_id", profileIndex).put("p_rows", rows))
    }

    suspend fun pullWatchProgress(profileIndex: Int): List<NuvioProgressRow> {
        val txt = rpcRaw("sync_pull_watch_progress", JSONObject().put("p_profile_id", profileIndex)) ?: return emptyList()
        val arr = try { JSONArray(txt) } catch (_: Exception) { return emptyList() }
        val out = mutableListOf<NuvioProgressRow>()
        for (i in 0 until arr.length()) {
            val r = arr.optJSONObject(i) ?: continue
            val cid = r.optString("content_id").takeIf { it.isNotBlank() } ?: continue
            val ctype = r.optString("content_type", "movie")
            out.add(
                NuvioProgressRow(
                    contentId = cid,
                    contentType = ctype,
                    videoId = r.optString("video_id", cid),
                    season = if (r.has("season") && !r.isNull("season")) r.optInt("season") else null,
                    episode = if (r.has("episode") && !r.isNull("episode")) r.optInt("episode") else null,
                    positionMs = r.optLong("position", 0L),
                    durationMs = r.optLong("duration", 0L),
                    lastWatchedMs = r.optLong("last_watched", System.currentTimeMillis())
                )
            )
        }
        return out
    }

    suspend fun pushWatchProgress(profileIndex: Int, progress: WatchProgress) {
        pushWatchProgressBatch(profileIndex, listOf(progress))
    }

    suspend fun pushWatchProgressBatch(profileIndex: Int, progresses: List<WatchProgress>) {
        if (progresses.isEmpty()) return
        for (chunk in progresses.chunked(50)) {
            val arr = JSONArray()
            for (progress in chunk) {
                val parts = progress.episodeId?.split(":") ?: emptyList()
                val season = if (parts.size >= 3) parts[parts.size - 2].toIntOrNull() else null
                val episode = if (parts.size >= 3) parts[parts.size - 1].toIntOrNull() else null
                val key = if (season != null && episode != null) "${progress.item.id}_s${season}e${episode}" else progress.item.id
                arr.put(
                    JSONObject()
                        .put("content_id", progress.item.id)
                        .put("content_type", progress.item.type)
                        .put("video_id", progress.episodeId ?: progress.item.id)
                        .put("season", season ?: JSONObject.NULL)
                        .put("episode", episode ?: JSONObject.NULL)
                        .put("position", (progress.positionSeconds * 1000.0).toLong())
                        .put("duration", (progress.durationSeconds * 1000.0).toLong())
                        .put("last_watched", progress.updatedAtMs)
                        .put("progress_key", key)
                )
            }
            rpcRaw("sync_push_watch_progress", JSONObject().put("p_profile_id", profileIndex).put("p_entries", arr))
        }
    }

    suspend fun pullLibrary(profileIndex: Int): List<MetaPreview> {
        val txt = rpcRaw("sync_pull_library", JSONObject().put("p_profile_id", profileIndex).put("p_limit", 200).put("p_offset", 0)) ?: return emptyList()
        val arr = try { JSONArray(txt) } catch (_: Exception) { return emptyList() }
        val out = mutableListOf<MetaPreview>()
        for (i in 0 until arr.length()) {
            val r = arr.optJSONObject(i) ?: continue
            val cid = r.optString("content_id").takeIf { it.isNotBlank() } ?: continue
            val genres = mutableListOf<String>()
            val ga = r.optJSONArray("genres") ?: JSONArray()
            for (j in 0 until ga.length()) ga.optString(j).takeIf { it.isNotBlank() }?.let(genres::add)
            out.add(
                MetaPreview(
                    id = cid,
                    type = r.optString("content_type", "movie"),
                    name = r.optString("name", cid).ifBlank { cid },
                    poster = r.optString("poster").takeIf { it.isNotBlank() },
                    background = r.optString("background").takeIf { it.isNotBlank() },
                    description = r.optString("description").takeIf { it.isNotBlank() },
                    releaseInfo = r.optString("release_info").takeIf { it.isNotBlank() },
                    imdbRating = if (r.has("imdb_rating") && !r.isNull("imdb_rating")) "%.1f".format(r.optDouble("imdb_rating")) else null,
                    genres = StremioClient.translateGenres(genres)
                )
            )
        }
        return out
    }

    suspend fun pushLibrary(profileIndex: Int, items: List<MetaPreview>) {
        if (items.isEmpty()) return
        val arr = JSONArray()
        val now = System.currentTimeMillis()
        for (it in items) {
            arr.put(
                JSONObject()
                    .put("content_id", it.id)
                    .put("content_type", it.type)
                    .put("name", it.name)
                    .put("poster", it.poster ?: JSONObject.NULL)
                    .put("poster_shape", "POSTER")
                    .put("background", it.background ?: JSONObject.NULL)
                    .put("description", it.description ?: JSONObject.NULL)
                    .put("release_info", it.releaseInfo ?: JSONObject.NULL)
                    .put("imdb_rating", it.imdbRating?.toDoubleOrNull() ?: JSONObject.NULL)
                    .put("genres", JSONArray(it.genres))
                    .put("added_at", now)
            )
        }
        rpcRaw("sync_push_library", JSONObject().put("p_profile_id", profileIndex).put("p_items", arr))
    }

    private fun originClientId(): String {
        val existing = prefs.getString("pinceflix_origin_client_id", null)?.takeIf { it.isNotBlank() }
        if (existing != null) return existing
        val created = "pinceflix-android-${UUID.randomUUID().toString().replace("-", "").take(12)}"
        prefs.edit().putString("pinceflix_origin_client_id", created).apply()
        return created
    }

    private fun extractSettingsBlobRoot(raw: String?): JSONObject? {
        if (raw.isNullOrBlank()) return null
        val trimmed = raw.trim()
        return try {
            if (trimmed.startsWith("[")) {
                val arr = JSONArray(trimmed)
                val first = arr.optJSONObject(0) ?: return null
                parseSettingsJsonField(first)
            } else if (trimmed.startsWith("{")) {
                val obj = JSONObject(trimmed)
                parseSettingsJsonField(obj)
            } else null
        } catch (_: Exception) { null }
    }

    private fun parseSettingsJsonField(obj: JSONObject): JSONObject {
        if (obj.has("settings_json")) {
            obj.optJSONObject("settings_json")?.let { return it }
            val s = obj.optString("settings_json", "").trim()
            if (s.startsWith("{")) {
                try { return JSONObject(s) } catch (_: Exception) {}
            }
            return JSONObject()
        }
        return obj
    }

    suspend fun pullRawSettingsBlob(profileIndex: Int): JSONObject? {
        val txt = rpcRaw(
            "sync_pull_profile_settings_blob",
            JSONObject().put("p_profile_id", profileIndex).put("p_platform", "tv")
        )
        return extractSettingsBlobRoot(txt)
    }

    suspend fun pullPirateFlixProfileConfig(profileIndex: Int): JSONObject? {
        val root = pullRawSettingsBlob(profileIndex) ?: return null
        return root.optJSONObject("pinceflix_v1")
    }

    suspend fun pullRawHomeCatalogSettings(profileIndex: Int): JSONObject? {
        val txt = rpcRaw(
            "sync_pull_home_catalog_settings",
            JSONObject().put("p_profile_id", profileIndex).put("p_platform", "tv")
        )
        return extractSettingsBlobRoot(txt)
    }

    private fun mergeLightFlags(baseCfg: JSONObject?, flags: JSONObject?): JSONObject? {
        if (flags == null) return baseCfg
        val out = if (baseCfg != null) JSONObject(baseCfg.toString()) else JSONObject()
        val fTvTs = flags.optLong("tvModeUpdatedAtMs", flags.optLong("updatedAtMs", 0L))
        val bTvTs = out.optLong("tvModeUpdatedAtMs", out.optLong("updatedAtMs", 0L))
        if (flags.has("isTvMode") && (!out.has("isTvMode") || fTvTs >= bTvTs)) {
            out.put("isTvMode", flags.optBoolean("isTvMode", false))
            if (fTvTs > 0L) out.put("tvModeUpdatedAtMs", fTvTs)
        }
        val fKidsTs = flags.optLong("kidsModeUpdatedAtMs", flags.optLong("updatedAtMs", 0L))
        val bKidsTs = out.optLong("kidsModeUpdatedAtMs", out.optLong("updatedAtMs", 0L))
        if (flags.has("isKidsMode") && (!out.has("isKidsMode") || fKidsTs >= bKidsTs)) {
            out.put("isKidsMode", flags.optBoolean("isKidsMode", false))
            if (fKidsTs > 0L) out.put("kidsModeUpdatedAtMs", fKidsTs)
        }
        val fUp = flags.optLong("updatedAtMs", 0L)
        if (fUp > out.optLong("updatedAtMs", 0L)) out.put("updatedAtMs", fUp)
        return out
    }

    suspend fun pullAllPirateFlixProfileConfigs(profileIndices: List<Int>): Map<Int, JSONObject> {
        val out = mutableMapOf<Int, JSONObject>()
        val txt = restGet("profile_settings_blobs?select=profile_id,settings_json,updated_at&platform=eq.tv")
        if (!txt.isNullOrBlank() && txt.trim().startsWith("[")) {
            try {
                val arr = JSONArray(txt)
                for (i in 0 until arr.length()) {
                    val row = arr.optJSONObject(i) ?: continue
                    val pid = row.optInt("profile_id", -1)
                    if (pid <= 0) continue
                    val root = parseSettingsJsonField(row)
                    root.optJSONObject("pinceflix_v1")?.let { out[pid] = it }
                }
            } catch (_: Exception) {}
        }
        // Fallback RPC pour tout profil non renvoyé par le GET direct
        for (pid in profileIndices.distinct()) {
            if (!out.containsKey(pid)) {
                pullPirateFlixProfileConfig(pid)?.let { out[pid] = it }
            }
        }
        // 2e canal cloud léger (home_catalog_settings) : garantit 100 % la récupération de isTvMode / isKidsMode
        // même si un gros blob avatar a été tronqué ou rejeté !
        val flagsMap = mutableMapOf<Int, JSONObject>()
        val hTxt = restGet("home_catalog_settings?select=profile_id,settings_json,updated_at&platform=eq.tv")
        if (!hTxt.isNullOrBlank() && hTxt.trim().startsWith("[")) {
            try {
                val arr = JSONArray(hTxt)
                for (i in 0 until arr.length()) {
                    val row = arr.optJSONObject(i) ?: continue
                    val pid = row.optInt("profile_id", -1)
                    if (pid <= 0) continue
                    val root = parseSettingsJsonField(row)
                    root.optJSONObject("pinceflix_flags_v1")?.let { flagsMap[pid] = it }
                }
            } catch (_: Exception) {}
        }
        for (pid in profileIndices.distinct()) {
            if (!flagsMap.containsKey(pid)) {
                pullRawHomeCatalogSettings(pid)?.optJSONObject("pinceflix_flags_v1")?.let { flagsMap[pid] = it }
            }
            val merged = mergeLightFlags(out[pid], flagsMap[pid])
            if (merged != null) out[pid] = merged
        }
        return out
    }

    suspend fun pushPirateFlixProfileConfig(profileIndex: Int, config: JSONObject): Boolean {
        val existingRoot = pullRawSettingsBlob(profileIndex) ?: JSONObject()
        existingRoot.put("pinceflix_v1", config)
        val payload = JSONObject()
            .put("p_profile_id", profileIndex)
            .put("p_platform", "tv")
            .put("p_origin_client_id", originClientId())
            .put("p_settings_json", existingRoot)
        var ok = rpcRaw("sync_push_profile_settings_blob", payload) != null

        // Si le blob complet (ex. avec avatar base64 volumineux) a été rejeté, retente immédiatement sans l'avatar base64
        if (!ok && config.optString("avatarImageBase64", "").isNotEmpty()) {
            val slimCfg = JSONObject(config.toString()).apply { put("avatarImageBase64", "") }
            val slimRoot = JSONObject(existingRoot.toString()).apply { put("pinceflix_v1", slimCfg) }
            val slimPayload = JSONObject()
                .put("p_profile_id", profileIndex)
                .put("p_platform", "tv")
                .put("p_origin_client_id", originClientId())
                .put("p_settings_json", slimRoot)
            ok = rpcRaw("sync_push_profile_settings_blob", slimPayload) != null
        }

        // Miroir ultra-léger (< 250 octets) des drapeaux critiques (Mode Box TV / Mode Enfant) dans home_catalog_settings
        try {
            val hRoot = pullRawHomeCatalogSettings(profileIndex) ?: JSONObject()
            val lightFlags = JSONObject()
                .put("version", 1)
                .put("isTvMode", config.optBoolean("isTvMode", false))
                .put("tvModeUpdatedAtMs", config.optLong("tvModeUpdatedAtMs", config.optLong("updatedAtMs", System.currentTimeMillis())))
                .put("isKidsMode", config.optBoolean("isKidsMode", false))
                .put("kidsModeUpdatedAtMs", config.optLong("kidsModeUpdatedAtMs", config.optLong("updatedAtMs", System.currentTimeMillis())))
                .put("updatedAtMs", config.optLong("updatedAtMs", System.currentTimeMillis()))
            hRoot.put("pinceflix_flags_v1", lightFlags)
            val hPayload = JSONObject()
                .put("p_profile_id", profileIndex)
                .put("p_platform", "tv")
                .put("p_origin_client_id", originClientId())
                .put("p_settings_json", hRoot)
            val hOk = rpcRaw("sync_push_home_catalog_settings", hPayload) != null
            if (hOk) ok = true
        } catch (_: Exception) {}
        return ok
    }
}
