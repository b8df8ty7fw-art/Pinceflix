package com.pirateflix.app.data

import java.util.UUID

enum class PlaybackLanguageMode(val id: String, val shortLabel: String, val label: String) {
    VF("vf", "VF", "VF (Français — sous-titres coupés)"),
    VOSTFR("vostfr", "VOSTFR", "VOSTFR (Version Originale + sous-titres FR)");

    companion object {
        fun fromId(id: String?): PlaybackLanguageMode = entries.firstOrNull { it.id == id } ?: VF
    }
}

enum class SubtitleReadMode(val id: String, val label: String) {
    NEURAL("neural", "Voix Française HD intégrée (13 voix, fluide Chromecast 4K, marche sans TalkBack — recommandé)"),
    TALKBACK("talkback", "TalkBack Android uniquement"),
    TTS_FR("tts_fr", "Synthèse vocale Android FR (secours)");

    companion object {
        fun fromId(id: String?): SubtitleReadMode = entries.firstOrNull { it.id == id } ?: NEURAL
    }
}

data class NeuralVoiceOption(val id: String, val label: String)

val NEURAL_FRENCH_VOICES = listOf(
    NeuralVoiceOption("fr-FR-HenriNeural", "Henri — France (Masculin naturel)"),
    NeuralVoiceOption("fr-FR-DeniseNeural", "Denise — France (Féminin naturel)"),
    NeuralVoiceOption("fr-FR-RemyMultilingualNeural", "Rémy — France (Masculin dynamique)"),
    NeuralVoiceOption("fr-FR-VivienneMultilingualNeural", "Vivienne — France (Féminin chaleureux)"),
    NeuralVoiceOption("fr-FR-EloiseNeural", "Éloïse — France (Féminin doux)"),
    NeuralVoiceOption("fr-FR-YvesNeural", "Yves — France (Masculin posé)"),
    NeuralVoiceOption("fr-FR-YvetteNeural", "Yvette — France (Féminin clair)"),
    NeuralVoiceOption("fr-BE-GerardNeural", "Gérard — Belgique (Masculin)"),
    NeuralVoiceOption("fr-BE-CharlineNeural", "Charline — Belgique (Féminin)"),
    NeuralVoiceOption("fr-CH-FabriceNeural", "Fabrice — Suisse (Masculin)"),
    NeuralVoiceOption("fr-CH-ArianeNeural", "Ariane — Suisse (Féminin)"),
    NeuralVoiceOption("fr-CA-AntoineNeural", "Antoine — Québec (Masculin)"),
    NeuralVoiceOption("fr-CA-SylvieNeural", "Sylvie — Québec (Féminin)")
)

enum class HeadphoneAudioMode(val id: String, val label: String) {
    AUTO("auto", "Auto (Casque / Bluetooth détecté — recommandé)"),
    ALWAYS("always", "Toujours actif (Stéréo + voix claires)"),
    OFF("off", "Désactivé (Multicanal brut HDMI)");

    companion object {
        fun fromId(id: String?): HeadphoneAudioMode = entries.firstOrNull { it.id == id } ?: AUTO
    }
}

enum class IntroSoundMode(val id: String, val label: String) {
    CUSTOM("custom", "Audio PINCEFLIX (« J'aime l'argent »)"),
    MUTE("mute", "Muet");

    companion object {
        fun fromId(id: String?): IntroSoundMode = entries.firstOrNull { it.id == id } ?: CUSTOM
    }
}

enum class ContentRating(val id: String) {
    LIKED("liked"),
    DISLIKED("disliked");

    companion object {
        fun fromId(id: String?): ContentRating? = entries.firstOrNull { it.id == id }
    }
}

enum class SkipSegmentKind(val id: String, val buttonTitle: String) {
    RECAP("recap", "Passer le récap"),
    INTRO("intro", "Passer l'intro"),
    OUTRO("outro", "Passer l'outro")
}

data class SkipSegment(
    val kind: SkipSegmentKind,
    val startSeconds: Double,
    val endSeconds: Double,
    val source: String
) {
    val id: String get() = "${kind.id}_${startSeconds.toInt()}_${endSeconds.toInt()}"
}

data class AddonProfile(
    val id: String = UUID.randomUUID().toString(),
    val name: String,
    val manifestURL: String,
    val colorHex: String = "#B91C1C",
    val tmdbApiKey: String? = null,
    val nuvioProfileIndex: Int? = null,
    val isTvMode: Boolean = false,
    val isKidsMode: Boolean = false,
    val extraManifestURLs: List<String> = emptyList(),
    val avatarImageBase64: String? = null,
    val avatarImageUrl: String? = null
)

data class TvChannelItem(
    val id: String,
    val type: String,
    val name: String,
    val logo: String? = null,
    val category: String = "TV en direct",
    val genres: List<String> = emptyList(),
    val channelNumber: Int = 1,
    val sourceBaseUrl: String = ""
) {
    val uniqueKey: String get() = "$type:$id"
    fun toMetaPreview(): MetaPreview = MetaPreview(
        id = id,
        type = type,
        name = name,
        poster = logo,
        background = logo,
        description = category,
        genres = genres
    )
}

data class StremioCatalogDef(
    val type: String,
    val id: String,
    val name: String,
    val isHomeVisible: Boolean,
    val isSearchable: Boolean = false
) {
    val uniqueKey: String get() = "$type:$id"
}

data class StremioManifest(
    val id: String,
    val name: String,
    val catalogs: List<StremioCatalogDef>
)

data class MetaPreview(
    val id: String,
    val type: String,
    val name: String,
    val poster: String? = null,
    val background: String? = null,
    val description: String? = null,
    val releaseInfo: String? = null,
    val imdbRating: String? = null,
    val genres: List<String> = emptyList(),
    val originalLanguage: String? = null,
    val logo: String? = null
) {
    val uniqueKey: String get() = "$type:$id"

    val needsMetadataRepair: Boolean
        get() = poster.isNullOrBlank() || looksLikeRawId(name, id)

    companion object {
        fun looksLikeRawId(name: String, id: String): Boolean {
            val clean = name.trim()
            if (clean.isEmpty() || clean.equals(id, ignoreCase = true)) return true
            val low = clean.lowercase()
            return low.startsWith("tmdb:") || low.startsWith("tt") && clean.drop(2).all { it.isDigit() }
        }
    }
}

data class VideoEpisode(
    val id: String,
    val title: String?,
    val name: String?,
    val season: Int?,
    val episode: Int?,
    val released: String? = null,
    val overview: String? = null,
    val thumbnail: String? = null
) {
    val displayTitle: String
        get() {
            val s = season ?: 1
            val e = episode ?: 0
            val base = title?.takeIf { it.isNotBlank() } ?: name?.takeIf { it.isNotBlank() } ?: "Épisode $e"
            return if (e > 0) "S%02dE%02d • %s".format(s, e, base) else base
        }
}

data class MetaDetail(
    val id: String,
    val type: String,
    val name: String,
    val poster: String? = null,
    val background: String? = null,
    val description: String? = null,
    val releaseInfo: String? = null,
    val imdbRating: String? = null,
    val genres: List<String> = emptyList(),
    val runtime: String? = null,
    val videos: List<VideoEpisode> = emptyList(),
    val streamId: String = id,
    val originalLanguage: String? = null,
    val status: String? = null,
    val numberOfSeasons: Int? = null,
    val numberOfEpisodes: Int? = null,
    val rawReleaseInfo: String? = null
) {
    fun toPreview(): MetaPreview = MetaPreview(
        id = id,
        type = type,
        name = name,
        poster = poster,
        background = background,
        description = description,
        releaseInfo = releaseInfo,
        imdbRating = imdbRating,
        genres = genres,
        originalLanguage = originalLanguage
    )
}

data class StremioStream(
    val id: String = UUID.randomUUID().toString(),
    val name: String?,
    val title: String?,
    val description: String?,
    val url: String?,
    val filename: String? = null,
    val bingeGroup: String? = null
) {
    val displayName: String get() = name?.trim()?.takeIf { it.isNotEmpty() } ?: "Flux"
    val displayDetails: String get() = (description ?: title ?: "").trim()
}

data class StremioSubtitle(
    val id: String,
    val url: String,
    val lang: String
) {
    val isFrench: Boolean
        get() {
            val l = lang.lowercase()
            return l == "fre" || l == "fra" || l == "fr" || l.startsWith("fr-") || l.contains("french") || l.contains("français")
        }
}

data class WatchProgress(
    val item: MetaPreview,
    val episodeId: String? = null,
    val episodeTitle: String? = null,
    val positionSeconds: Double,
    val durationSeconds: Double,
    val updatedAtMs: Long = System.currentTimeMillis(),
    val isUpNext: Boolean = false
) {
    val progressFraction: Double
        get() = if (isUpNext) 0.04 else if (durationSeconds > 1.0) (positionSeconds / durationSeconds).coerceIn(0.0, 1.0) else 0.0
}

data class RatedContentEntry(
    val key: String,
    val itemId: String,
    val type: String,
    val name: String,
    val genres: List<String>,
    val rating: ContentRating,
    val updatedAtMs: Long = System.currentTimeMillis()
)

data class HeroSlide(
    val item: MetaPreview,
    val badge: String
)

data class HomeRow(
    val id: String,
    val title: String,
    val type: String,
    val items: List<MetaPreview>
)

data class QRLoginSession(
    val provider: String, // "nuvio", "trakt", "simkl"
    val deviceCode: String,
    val userCode: String,
    val verificationURI: String,
    val qrURL: String,
    val intervalSeconds: Int,
    val anonToken: String = "",
    val deviceNonce: String = "",
    val expiresAtMs: Long = System.currentTimeMillis() + 600_000L
)

enum class PosterCardSize(
    val id: String,
    val label: String,
    val tvWidthDp: Int,
    val mobileWidthDp: Int
) {
    COMPACT("compact", "Réduit", 104, 94),
    STANDARD("standard", "Standard", 124, 108),
    LARGE("large", "Grand", 148, 128);

    companion object {
        fun fromId(raw: String?): PosterCardSize =
            entries.firstOrNull { it.id == raw } ?: STANDARD
    }
}

data class PlaybackRequest(
    val preview: MetaPreview,
    val streams: List<StremioStream>,
    val startIndex: Int,
    val subtitles: List<StremioSubtitle>,
    val selectedSubtitle: StremioSubtitle?,
    val title: String,
    val episodeId: String?,
    val episodeTitle: String?,
    val allEpisodes: List<VideoEpisode>,
    val startAtSeconds: Double,
    val canonicalContentId: String? = null,
    val isLiveTv: Boolean = false,
    val isTrailer: Boolean = false,
    val tvChannel: TvChannelItem? = null
)

data class CastMember(
    val id: String,
    val name: String,
    val roleFr: String,
    val character: String? = null,
    val photoUrl: String? = null,
    val tmdbPersonId: Int? = null,
    val wikidataId: String? = null,
    val isDirectorMode: Boolean = false
)

data class PersonCredit(
    val preview: MetaPreview,
    val roleFr: String? = null,
    val year: String? = null,
    val runtimeMinutes: Int = 0
)

data class DirectorSagaSuggestion(
    val sagaName: String,
    val viaTitle: String,
    val items: List<MetaPreview>
)

data class DirectorFilmographyBuckets(
    val features: List<PersonCredit> = emptyList(),
    val mediums: List<PersonCredit> = emptyList(),
    val shorts: List<PersonCredit> = emptyList(),
    val series: List<PersonCredit> = emptyList(),
    val sagas: List<DirectorSagaSuggestion> = emptyList()
)

data class AlphanemaDirectorEntry(
    val name: String,
    val tmdbId: Int = 0,
    val wikidataId: String = "",
    val sortKey: String = "",
    val letter: String = "#"
)

data class PersonProfile(
    val name: String,
    val photoUrl: String? = null,
    val professionFr: String? = null,
    val birthInfoFr: String? = null,
    val biographyFr: String? = null,
    val filmography: List<PersonCredit> = emptyList(),
    val directorBuckets: DirectorFilmographyBuckets? = null
)

data class CalendarEntry(
    val id: String,
    val kind: String, // "episode" | "movie"
    val dateIso: String, // YYYY-MM-DD
    val airTime: String? = null, // HH:mm heure locale (séries uniquement)
    val title: String,
    val subtitle: String? = null,
    val episodeCode: String? = null,
    val overview: String? = null,
    val poster: String? = null,
    val isFollowed: Boolean = false,
    val isRecommended: Boolean = false,
    val preview: MetaPreview
)
