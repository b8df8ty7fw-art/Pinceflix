package com.pirateflix.app.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.Normalizer

data class RandomStyleOption(
    val key: String,
    val label: String,
    val cinemetaGenre: String?,
    val tmdbMovieGenre: String?,
    val tmdbTvGenre: String?,
    val origLang: String? = null,
    val keywords: List<String> = emptyList()
)

data class CinephileVaultItem(
    val id: String,
    val type: String,
    val name: String,
    val year: Int,
    val runtime: Int,
    val styles: List<String>,
    val rating: String,
    val classic: Boolean,
    val niche: Boolean,
    val lang: String,
    val director: String,
    val pitch: String
)

data class CinephileQueryContext(
    val type: String = "movie",
    val explicitType: Boolean = false,
    val styleKey: String? = null,
    val maxRuntime: Int? = null,
    val minRuntime: Int? = null,
    val classic: Boolean = false,
    val recent: Boolean = false,
    val niche: Boolean = false,
    val decadeStart: Int? = null,
    val decadeEnd: Int? = null,
    val lang: String? = null,
    val topics: List<String> = emptyList(),
    val referenceTitle: String = "",
    val personName: String = "",
    val freeKeywords: List<String> = emptyList(),
    val topicQuery: String = "",
    val lastQuery: String = ""
)

data class CinephileAlternative(
    val preview: MetaPreview,
    val runtimeMinutes: Int,
    val pitch: String
)

data class CinephileRecommendationResult(
    val preview: MetaPreview,
    val runtimeMinutes: Int,
    val pitch: String,
    val criteriaSummary: String,
    val alternatives: List<CinephileAlternative> = emptyList()
)

object CinephileAssistant {
    val styles: List<RandomStyleOption> = listOf(
        RandomStyleOption("all", "Tous les styles", null, null, null),
        RandomStyleOption("horror", "Horreur", "Horror", "27", "9648,10765", keywords = listOf("horreur", "epouvante", "peur", "flippant", "terrifiant", "slasher", "gore", "fantome", "demon", "zombie", "giallo", "vampire", "surnaturel")),
        RandomStyleOption("action", "Action", "Action", "28", "10759", keywords = listOf("action", "baston", "combat", "explosif", "arts martiaux", "espionnage", "super-heros")),
        RandomStyleOption("thriller", "Thriller / Suspense", "Thriller", "53", "9648", keywords = listOf("thriller", "suspense", "angoisse", "tension", "psychologique", "parano", "haletant", "twist")),
        RandomStyleOption("scifi", "Science-Fiction", "Sci-Fi", "878", "10765", keywords = listOf("science-fiction", "science fiction", "sf", "espace", "spatial", "futur", "cyberpunk", "dystopie", "alien", "extraterrestre", "robot")),
        RandomStyleOption("comedy", "Comédie", "Comedy", "35", "35", keywords = listOf("comedie", "drole", "marrant", "humour", "rire", "rigolo", "satire", "parodie")),
        RandomStyleOption("drama", "Drame", "Drama", "18", "18", keywords = listOf("drame", "dramatique", "emouvant", "poignant", "triste", "social", "intime", "auteur")),
        RandomStyleOption("crime", "Policier / Crime", "Crime", "80", "80", keywords = listOf("policier", "polar", "crime", "enquete", "mafia", "gangster", "braquage", "detective", "noir", "meurtre")),
        RandomStyleOption("western", "Western", "Western", "37", "37", keywords = listOf("western", "cowboy", "cow-boy", "far west", "spaghetti", "sherif")),
        RandomStyleOption("adventure", "Aventure", "Adventure", "12", "10759", keywords = listOf("aventure", "expedition", "quete", "tresor", "voyage", "pirate", "exploration")),
        RandomStyleOption("fantasy", "Fantastique", "Fantasy", "14", "10765", keywords = listOf("fantastique", "fantasy", "magie", "sorcier", "dragon", "medieval", "conte")),
        RandomStyleOption("animation", "Animation", "Animation", "16", "16", keywords = listOf("animation", "dessin anime", "pixar", "stop motion")),
        RandomStyleOption("anime", "Anime japonais", "Animation", "16", "16", origLang = "ja", keywords = listOf("anime", "manga", "ghibli", "shonen", "seinen", "otaku")),
        RandomStyleOption("kdrama", "K-Drama", "Drama", "18", "18", origLang = "ko", keywords = listOf("kdrama", "k-drama", "k drama", "coreen", "coreenne", "coree", "drama coreen", "seoul")),
        RandomStyleOption("romance", "Romance", "Romance", "10749", "10749", keywords = listOf("romance", "amour", "romantique", "couple", "passion")),
        RandomStyleOption("war", "Guerre", "War", "10752", "10768", keywords = listOf("guerre", "militaire", "soldat", "bataille", "vietnam")),
        RandomStyleOption("history", "Histoire", "History", "36", "36", keywords = listOf("histoire", "historique", "epoque", "biopic", "antiquite")),
        RandomStyleOption("documentary", "Documentaire", "Documentary", "99", "99", keywords = listOf("documentaire", "docu", "reportage")),
        RandomStyleOption("mystery", "Mystère", "Mystery", "9648", "9648", keywords = listOf("mystere", "enigme", "secret", "disparition", "etrange")),
        RandomStyleOption("family", "Famille / Jeunesse", "Family", "10751", "10751", keywords = listOf("famille", "familial", "enfant", "enfants", "jeunesse")),
        RandomStyleOption("music", "Musique", "Music", "10402", "10402", keywords = listOf("musique", "musical", "concert", "chanson", "rock", "jazz")),
        RandomStyleOption("arabic", "🌙 Arabe & Ramadan", "Drama", null, null, origLang = "ar", keywords = listOf("arabe", "arabes", "arabic", "ramadan", "egyptien", "egyptienne", "egypte", "liban", "syrie", "maroc", "tunisie", "algerie", "maghreb", "oriental", "shahid", "mbc"))
    )

    fun styleByKey(key: String?): RandomStyleOption =
        styles.firstOrNull { it.key == key } ?: styles.first()

    fun foldText(s: String): String =
        Normalizer.normalize(s, Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .lowercase()
            .trim()

    fun normTitle(s: String): String =
        foldText(s).replace(Regex("[^a-z0-9]"), "")

    fun formatDuration(mins: Int): String {
        if (mins <= 0) return ""
        if (mins < 60) return "$mins min"
        val h = mins / 60
        val r = mins % 60
        return if (r > 0) "${h}h %02d".format(r) else "${h}h"
    }

    fun matchesStyle(item: MetaPreview, styleKey: String): Boolean {
        if (styleKey == "all") return true
        val opt = styleByKey(styleKey)
        val blob = item.genres.joinToString(" ") { foldText(it) }
        if (blob.isBlank()) return true
        if (styleKey == "anime") {
            return blob.contains("anim") || item.originalLanguage.equals("ja", ignoreCase = true)
        }
        if (styleKey == "kdrama") {
            return item.originalLanguage.equals("ko", ignoreCase = true) || blob.contains("kdrama") || blob.contains("coree")
        }
        if (styleKey == "arabic") {
            return item.originalLanguage.equals("ar", ignoreCase = true) || blob.contains("arabe") || blob.contains("arabic") || blob.contains("ramadan")
        }
        val fr = foldText(opt.label)
        val en = foldText(opt.cinemetaGenre ?: "")
        return blob.contains(fr) || (en.isNotBlank() && blob.contains(en)) || opt.keywords.take(3).any { blob.contains(it) }
    }

    private val curatedVault: List<CinephileVaultItem> = listOf(
        CinephileVaultItem("tt0053459", "movie", "Les Yeux sans visage", 1960, 88, listOf("horror", "drama", "mystery"), "7.6", true, true, "fr", "Georges Franju", "Chef-d'œuvre poétique et glaçant du fantastique français : un chirurgien obsédé tente l'impossible pour rendre son visage à sa fille. En moins d'1h30, Franju marie grâce onirique et effroi chirurgical."),
        CinephileVaultItem("tt0082933", "movie", "Possession", 1981, 124, listOf("horror", "drama", "thriller"), "7.3", true, true, "fr", "Andrzej Żuławski", "Un vertige viscéral et culte dans un Berlin divisé, porté par une Isabelle Adjani habitée. Une rupture amoureuse bascule peu à peu dans l'étrange le plus magnétique."),
        CinephileVaultItem("tt0055018", "movie", "Les Innocents", 1961, 100, listOf("horror", "mystery", "thriller"), "7.8", true, true, "en", "Jack Clayton", "L'un des plus beaux films de maison hantée jamais tournés : un noir et blanc somptueux, une gouvernante gagnée par le doute et une tension psychologique d'une élégance rare, en 1h40."),
        CinephileVaultItem("tt0055830", "movie", "Le Carnaval des âmes", 1962, 78, listOf("horror", "mystery"), "7.1", true, true, "en", "Herk Harvey", "Véritable pépite indépendante tournée en 1h18 : après un accident, une jeune organiste est attirée par un pavillon abandonné. Une atmosphère spectrale qui a inspiré David Lynch et George Romero."),
        CinephileVaultItem("tt0076786", "movie", "Suspiria", 1977, 98, listOf("horror", "fantasy", "mystery"), "7.3", true, true, "it", "Dario Argento", "Un cauchemar baroque en Technicolor rouge sang dans une académie de danse allemande, porté par la bande-son hypnotique des Goblin. En 1h38, un classique absolu du cinéma de genre."),
        CinephileVaultItem("tt0069995", "movie", "Ne vous retournez pas", 1973, 110, listOf("horror", "thriller", "mystery"), "7.1", true, true, "en", "Nicolas Roeg", "Une Venise hivernale et labyrinthique, un montage brillant et une mélancolie qui serre la gorge. Un thriller surnaturel d'une finesse rare qui dure 1h50."),
        CinephileVaultItem("tt0076162", "movie", "Hausu", 1977, 88, listOf("horror", "comedy", "fantasy"), "7.2", true, true, "ja", "Nobuhiko Ōbayashi", "OVNI psychédélique japonais de 1h28 totalement inclassable : sept lycéennes rendent visite à une tante dans une demeure où chaque pièce obéit à une logique de rêve fou."),
        CinephileVaultItem("tt0096163", "movie", "L'Homme qui voulait savoir", 1988, 107, listOf("thriller", "horror", "mystery"), "7.7", true, true, "fr", "George Sluizer", "Disparition éclair sur une aire d'autoroute et obsession méthodique : Kubrick lui-même disait n'avoir jamais vu de film aussi terrifiant. Froid, précis et inoubliable en 1h47."),
        CinephileVaultItem("tt0099871", "movie", "L'Échelle de Jacob", 1990, 113, listOf("horror", "thriller", "mystery", "drama"), "7.4", true, true, "en", "Adrian Lyne", "Hallucinations urbaines, paranoïa et émotion brute dans le New York des années 70 : un classique de l'horreur psychologique qui a directement inspiré Silent Hill, en 1h53."),
        CinephileVaultItem("tt0123948", "movie", "Cure", 1997, 111, listOf("horror", "thriller", "crime", "mystery"), "7.5", true, true, "ja", "Kiyoshi Kurosawa", "Un polar hypnotique japonais où des citoyens ordinaires commettent l'impensable sans savoir pourquoi. Minimaliste, obsédant et d'une maîtrise glaciale en 1h51."),
        CinephileVaultItem("tt0235198", "movie", "Audition", 1999, 115, listOf("horror", "drama", "mystery", "thriller"), "7.1", true, true, "ja", "Takashi Miike", "Un mélodrame délicat qui glisse insensiblement vers le malaise pur. Une montée en puissance redoutable de précision, en 1h55."),
        CinephileVaultItem("tt0261983", "movie", "Session 9", 2001, 97, listOf("horror", "mystery", "thriller"), "6.4", false, true, "en", "Brad Anderson", "Une équipe de désamiantage dans un ancien hôpital psychiatrique abandonné et des bandes audio troublantes : un huis clos nerveux et oppressant de 1h37 sans effets gratuits."),
        CinephileVaultItem("tt0046911", "movie", "Les Diaboliques", 1955, 117, listOf("thriller", "crime", "horror", "mystery"), "8.1", true, false, "fr", "Henri-Georges Clouzot", "Deux femmes unies contre un directeur tyrannique dans un pensionnat austère : une mécanique de suspense implacable signée Clouzot, en 1h57."),
        CinephileVaultItem("tt0048424", "movie", "La Nuit du chasseur", 1955, 92, listOf("thriller", "crime", "drama"), "8.0", true, true, "en", "Charles Laughton", "L'unique film réalisé par Charles Laughton : un conte expressionniste fascinant avec Robert Mitchum en faux prédicateur, d'une beauté visuelle sidérante en 1h32."),
        CinephileVaultItem("tt0063032", "movie", "Le Grand Silence", 1968, 105, listOf("western", "drama", "action"), "7.6", true, true, "it", "Sergio Corbucci", "Un western spaghetti enneigé, crépusculaire et radical avec Jean-Louis Trintignant et Klaus Kinski, sublimé par Ennio Morricone, en 1h45."),
        CinephileVaultItem("tt0067411", "movie", "John McCabe", 1971, 120, listOf("western", "drama"), "7.6", true, true, "en", "Robert Altman", "Anti-western mélancolique et hivernal baigné par les chansons de Leonard Cohen : un regard profondément humain sur la naissance d'une ville frontière, en 2h pile."),
        CinephileVaultItem("tt0062229", "movie", "Le Samouraï", 1967, 105, listOf("crime", "thriller", "drama"), "8.0", true, false, "fr", "Jean-Pierre Melville", "Alain Delon en tueur méthodique dans un Paris bleu acier : un polar minimaliste d'une élégance légendaire qui a redéfini tout le cinéma criminel moderne, en 1h45."),
        CinephileVaultItem("tt0118929", "movie", "Dark City", 1998, 100, listOf("scifi", "mystery", "thriller"), "7.6", true, true, "en", "Alex Proyas", "Un homme se réveille amnésique dans une métropole sans soleil dont l'architecture se transforme à minuit. Un bijou néo-noir de science-fiction de 1h40."),
        CinephileVaultItem("tt2866360", "movie", "Coherence", 2013, 89, listOf("scifi", "thriller", "mystery"), "7.2", false, true, "en", "James Ward Byrkit", "Un dîner entre amis le soir du passage d'une comète qui vire au casse-tête vertigineux. Tourné presque sans budget mais brillamment écrit, en 1h29."),
        CinephileVaultItem("tt1182345", "movie", "Moon", 2009, 97, listOf("scifi", "drama", "mystery"), "7.8", false, true, "en", "Duncan Jones", "Sam Rockwell seul sur une base lunaire à la fin d'un contrat de trois ans : une science-fiction intime, intelligente et émouvante de 1h37."),
        CinephileVaultItem("tt0156887", "movie", "Perfect Blue", 1997, 81, listOf("anime", "animation", "thriller", "horror", "mystery"), "8.0", true, true, "ja", "Satoshi Kon", "Une idole japonaise qui se tourne vers le cinéma voit la frontière entre réalité et fantasme se fissurer. Un thriller animé virtuose de 1h21."),
        CinephileVaultItem("tt0851578", "movie", "Paprika", 2006, 90, listOf("anime", "animation", "scifi", "fantasy", "mystery"), "7.7", false, true, "ja", "Satoshi Kon", "Une machine permettant d'entrer dans les rêves est dérobée et fait déborder l'inconscient dans la ville. Un feu d'artifice visuel de 1h30."),
        CinephileVaultItem("tt0110413", "movie", "Léon", 1994, 110, listOf("action", "crime", "drama", "thriller"), "8.5", true, false, "fr", "Luc Besson", "Un tueur solitaire et une jeune voisine en quête de protection dans un New York fiévreux : rythme nerveux, émotion et mise en scène redoutable en 1h50."),
        CinephileVaultItem("tt0353969", "movie", "Memories of Murder", 2003, 131, listOf("crime", "thriller", "drama", "mystery"), "8.1", false, false, "ko", "Bong Joon-ho", "L'enquête obstinée de deux détectives dans la Corée rurale des années 80 : à la fois tendu, ironique et profondément humain."),
        CinephileVaultItem("tt0118694", "movie", "In the Mood for Love", 2000, 98, listOf("romance", "drama"), "8.1", true, true, "zh", "Wong Kar-wai", "Dans le Hong Kong de 1962, deux voisins découvrent la trahison de leurs conjoints et tissent une retenue bouleversante. Un poème visuel et musical de 1h38."),
        CinephileVaultItem("tt0053198", "movie", "Les Quatre Cents Coups", 1959, 99, listOf("drama"), "8.1", true, false, "fr", "François Truffaut", "L'échappée libre et tendre d'Antoine Doinel dans le Paris des années 50 : l'acte de naissance de la Nouvelle Vague, vif et intemporel en 1h39."),
        CinephileVaultItem("tt0062136", "movie", "PlayTime", 1967, 115, listOf("comedy"), "7.8", true, true, "fr", "Jacques Tati", "Monsieur Hulot égaré dans un Paris ultramoderne en verre et acier : une chorégraphie comique géniale où chaque coin de l'écran cache un gag."),
        CinephileVaultItem("tt0057012", "movie", "Docteur Folamour", 1964, 95, listOf("comedy", "war"), "8.3", true, false, "en", "Stanley Kubrick", "Une satire au vitriol de la guerre froide où l'absurdité militaire frôle l'apocalypse, avec un Peter Sellers génial dans trois rôles, en 1h35."),
        CinephileVaultItem("tt0098936", "series", "Twin Peaks", 1990, 47, listOf("mystery", "drama", "thriller", "horror"), "8.7", true, false, "en", "David Lynch", "L'agent Dale Cooper enquête dans une petite ville forestière où café noir, secrets feutrés et étrangeté onirique ont révolutionné la télévision moderne."),
        CinephileVaultItem("tt0108906", "series", "L'Hôpital et ses fantômes", 1994, 60, listOf("horror", "comedy", "mystery", "drama"), "8.2", true, true, "da", "Lars von Trier", "Dans le plus grand hôpital de Copenhague, la science se heurte à des phénomènes étranges sur un ton à la fois glaçant et délicieusement absurde."),
        CinephileVaultItem("tt7366338", "series", "Chernobyl", 2019, 60, listOf("drama", "history", "thriller"), "9.3", false, false, "en", "Johan Renck", "Cinq épisodes d'une intensité stupéfiante qui retracent la catastrophe de 1986 au plus près de ceux qui ont tout risqué pour limiter l'irréparable."),
        CinephileVaultItem("tt5753856", "series", "Dark", 2017, 55, listOf("scifi", "mystery", "thriller", "drama"), "8.7", false, false, "de", "Baran bo Odar", "Dans une petite ville allemande bordée par une centrale, la disparition d'un enfant révèle un labyrinthe familial sur plusieurs générations d'une rigueur fascinante."),
        CinephileVaultItem("tt0213338", "series", "Cowboy Bebop", 1998, 25, listOf("anime", "animation", "scifi", "action", "western"), "8.9", true, false, "ja", "Shin'ichirō Watanabe", "Chasseurs de primes désabusés, jazz incandescent et mélancolie spatiale : un classique indémodable de l'animation japonaise en 26 épisodes nerveux."),
        CinephileVaultItem("tt0436992", "series", "Les Contes de la crypte", 1989, 28, listOf("horror", "comedy", "mystery"), "8.0", true, true, "en", "Walter Hill", "Des histoires d'épouvante courtes, malicieuses et délicieusement rétro de moins de 30 minutes, réalisées par de grands noms du cinéma de genre."),
        CinephileVaultItem("tt0052520", "series", "La Quatrième Dimension", 1959, 25, listOf("scifi", "horror", "mystery", "fantasy"), "9.1", true, false, "en", "Rod Serling", "Des récits courts de 25 minutes à la chute inoubliable, entre fantastique, science-fiction et satire humaine : la matrice de toute la fiction étrange moderne."),
        CinephileVaultItem("tt10850932", "series", "Crash Landing on You", 2019, 70, listOf("kdrama", "romance", "comedy", "drama"), "8.7", false, false, "ko", "Lee Jeong-hyo", "Une héritière sud-coréenne atterrit en parapente au-delà de la frontière nord-coréenne et croise un officier intègre : l'un des K-Dramas les plus drôles, tendres et addictifs jamais écrits."),
        CinephileVaultItem("tt5994364", "series", "Goblin", 2016, 75, listOf("kdrama", "fantasy", "romance", "drama"), "8.6", false, false, "ko", "Lee Eung-bok", "Un général immortel cherche celle qui pourra briser sa malédiction dans un Séoul hivernal magnifique : réalisation cinématographique, humour complice et émotion intense."),
        CinephileVaultItem("tt5332206", "series", "Signal", 2016, 65, listOf("kdrama", "crime", "thriller", "mystery", "scifi"), "8.5", false, true, "ko", "Kim Won-seok", "Un talkie-walkie relie un profileur d'aujourd'hui à un inspecteur de 1989 pour résoudre ensemble des affaires oubliées : un thriller coréen d'une maîtrise absolue."),
        CinephileVaultItem("tt6461346", "series", "Stranger", 2017, 65, listOf("kdrama", "crime", "thriller", "mystery", "drama"), "8.5", false, true, "ko", "Ahn Gil-ho", "Un procureur dépourvu d'émotions et une inspectrice chaleureuse démontent une corruption tentaculaire : un polar coréen ciselé sans temps mort."),
        CinephileVaultItem("tt7923710", "series", "My Mister", 2018, 70, listOf("kdrama", "drama"), "9.1", false, true, "ko", "Kim Won-seok", "Deux âmes cabossées par la vie se soutiennent en silence dans les rues nocturnes de Séoul : un chef-d'œuvre humaniste bouleversant."),
        CinephileVaultItem("tt6611916", "series", "Kingdom", 2019, 50, listOf("kdrama", "horror", "action", "history", "thriller"), "8.3", false, false, "ko", "Kim Seong-hun", "Intrigues de cour dans la Corée médiévale Joseon et épidémie foudroyante : visuellement somptueux, tendu et en épisodes nerveux de 50 minutes."),
        CinephileVaultItem("tt11691684", "series", "Flower of Evil", 2020, 65, listOf("kdrama", "thriller", "crime", "romance", "mystery"), "8.6", false, true, "ko", "Kim Cheol-kyu", "Une inspectrice enquête sur une vieille affaire de meurtre et découvre que son mari modèle cache un passé trouble : un suspense haletant à chaque épisode.")
    )

    private val kdramaSeriesPool = listOf(
        Triple("tt10919420", "Squid Game", "2021" to "8.0"),
        Triple("tt10850932", "Crash Landing on You", "2019" to "8.7"),
        Triple("tt5994364", "Goblin", "2016" to "8.6"),
        Triple("tt13433812", "Vincenzo", "2021" to "8.4"),
        Triple("tt6611916", "Kingdom", "2019" to "8.3"),
        Triple("tt14169960", "All of Us Are Dead", "2022" to "7.5"),
        Triple("tt21344706", "The Glory", "2022" to "8.1"),
        Triple("tt24640580", "Moving", "2023" to "8.4"),
        Triple("tt11239552", "Itaewon Class", "2020" to "8.2"),
        Triple("tt5332206", "Signal", "2016" to "8.5"),
        Triple("tt6461346", "Stranger", "2017" to "8.5"),
        Triple("tt11691684", "Flower of Evil", "2020" to "8.6"),
        Triple("tt11612120", "Sweet Home", "2020" to "7.3"),
        Triple("tt7923710", "My Mister", "2018" to "9.1"),
        Triple("tt5182866", "Reply 1988", "2015" to "9.1"),
        Triple("tt4925000", "Descendants of the Sun", "2016" to "8.2"),
        Triple("tt10220588", "Hotel Del Luna", "2019" to "8.2"),
        Triple("tt17513352", "Twenty-Five Twenty-One", "2022" to "8.6"),
        Triple("tt20869502", "Extraordinary Attorney Woo", "2022" to "8.7"),
        Triple("tt20859920", "Alchemy of Souls", "2022" to "8.7"),
        Triple("tt20234568", "Weak Hero Class 1", "2022" to "8.5"),
        Triple("tt7094780", "Mr. Sunshine", "2018" to "8.7"),
        Triple("tt13016388", "My Name", "2021" to "7.8"),
        Triple("tt12451520", "It's Okay to Not Be Okay", "2020" to "8.6")
    )
    private val kdramaMoviesPool = listOf(
        Triple("tt6751668", "Parasite", "2019" to "8.5"),
        Triple("tt0364569", "Oldboy", "2003" to "8.3"),
        Triple("tt5700672", "Dernier Train pour Busan", "2016" to "7.6"),
        Triple("tt0353969", "Memories of Murder", "2003" to "8.1"),
        Triple("tt4016934", "Mademoiselle", "2016" to "8.1"),
        Triple("tt12477480", "Decision to Leave", "2022" to "7.3"),
        Triple("tt7282468", "Burning", "2018" to "7.5"),
        Triple("tt5215952", "The Strangers (The Wailing)", "2016" to "7.4"),
        Triple("tt1588170", "J'ai rencontré le Diable", "2010" to "7.8"),
        Triple("tt6878038", "A Taxi Driver", "2017" to "7.9"),
        Triple("tt1190539", "The Chaser", "2008" to "7.8"),
        Triple("tt1216496", "Mother", "2009" to "7.8"),
        Triple("tt13238346", "Past Lives", "2023" to "7.8"),
        Triple("tt1527788", "The Man from Nowhere", "2010" to "7.7"),
        Triple("tt0468492", "The Host", "2006" to "7.1"),
        Triple("tt0386064", "Frères de sang", "2004" to "8.0")
    )

    internal val arabicSeriesPool = listOf(
        Triple("tt7008074", "Al Hayba", "2017" to "7.4"),
        Triple("tt1497510", "Bab Al-Hara", "2006" to "7.6"),
        Triple("tt28182734", "Al-Hashashin (The Assassins)", "2024" to "8.0"),
        Triple("tt27196846", "Gaafar El Omda", "2023" to "7.5"),
        Triple("tt12214694", "El Ekhteyar (The Choice)", "2020" to "8.3"),
        Triple("tt5817184", "Grand Hotel", "2016" to "8.5"),
        Triple("tt12411074", "Paranormal (Ma Waraa Al Tabiaa)", "2020" to "8.0"),
        Triple("tt14609510", "AlRawabi School for Girls", "2021" to "7.3"),
        Triple("tt15452432", "Finding Ola", "2022" to "7.6"),
        Triple("tt10655640", "Dollar", "2019" to "7.1"),
        Triple("tt2063241", "Omar", "2012" to "9.1"),
        Triple("tt2364042", "El Kebeer Awy", "2010" to "8.3"),
        Triple("tt3180758", "Al-Zir Salim", "2000" to "8.9"),
        Triple("tt12197074", "El-Nehaya (The End)", "2020" to "6.8"),
        Triple("tt14466246", "Le'bet Newton (Newton's Cradle)", "2021" to "7.9"),
        Triple("tt12198220", "B 100 Wesh", "2020" to "8.1"),
        Triple("tt27219129", "Taht El Wesaya", "2023" to "8.1"),
        Triple("tt27203122", "Kamel El Adad", "2023" to "7.7"),
        Triple("tt14502080", "El Maddah", "2021" to "7.4"),
        Triple("tt1706678", "Choufli Hal", "2005" to "8.7"),
        Triple("tt14474352", "2020", "2021" to "7.5"),
        Triple("tt15255924", "Salon Zahra", "2021" to "7.0"),
        Triple("tt26345258", "Al Thaman", "2023" to "7.2"),
        Triple("tt0439398", "Tash Ma Tash", "1993" to "8.2")
    )
    internal val arabicMoviesPool = listOf(
        Triple("tt8267604", "Capharnaüm", "2018" to "8.4"),
        Triple("tt1255953", "Incendies", "2010" to "8.3"),
        Triple("tt3461252", "The Blue Elephant (Al-Feel Al-Azraq)", "2014" to "8.0"),
        Triple("tt9809300", "The Blue Elephant 2", "2019" to "7.9"),
        Triple("tt0425326", "L'Immeuble Yacoubian", "2006" to "7.4"),
        Triple("tt2258858", "Wadjda", "2012" to "7.5"),
        Triple("tt0825236", "Caramel", "2007" to "7.1"),
        Triple("tt1772424", "Et maintenant, on va où ?", "2011" to "7.4"),
        Triple("tt3170902", "Theeb", "2014" to "7.5"),
        Triple("tt5540188", "Le Caire confidentiel", "2017" to "7.0"),
        Triple("tt15452062", "La Conspiration du Caire", "2022" to "7.1"),
        Triple("tt9052870", "Papicha", "2019" to "7.1"),
        Triple("tt17679584", "Le Bleu du caftan", "2022" to "7.7"),
        Triple("tt10199664", "Adam", "2019" to "7.4"),
        Triple("tt10360862", "L'Homme qui a vendu sa peau", "2020" to "7.0"),
        Triple("tt10715148", "Kira & El Gin", "2022" to "7.6"),
        Triple("tt4851630", "Welad Rizk", "2015" to "7.3"),
        Triple("tt1671453", "Asal Eswed", "2010" to "8.1")
    )

    private data class TopicEntry(
        val id: String, val type: String, val name: String, val year: Int,
        val runtime: Int, val rating: String, val director: String, val pitch: String
    )
    private data class TopicLibrary(
        val key: String, val label: String, val triggers: List<String>, val items: List<TopicEntry>
    )

    private val topicLibraries: List<TopicLibrary> = listOf(
        TopicLibrary("kdrama_ceo_family", "K-Drama • PDG & Famille", listOf("chaebol", "chaebols", "kdrama", "k-drama", "drama coreen", "film coreen", "serie coreenne"), listOf(
            TopicEntry("tt6751668", "movie", "Parasite", 2019, 132, "8.5", "Bong Joon-ho", "Palme d'Or et Oscar : une famille modeste de Séoul s'infiltre au service d'un riche PDG de la tech et de sa famille dans une villa d'architecte."),
            TopicEntry("tt4016934", "movie", "Mademoiselle", 2016, 145, "8.1", "Park Chan-wook", "Dans la Corée des années 30, une jeune servante est engagée auprès d'une riche héritière cloîtrée dans un manoir familial pour détourner sa fortune."),
            TopicEntry("tt4768764", "movie", "Veteran", 2015, 124, "7.0", "Ryoo Seung-wan", "Un inspecteur incorruptible affronte le jeune héritier PDG tout-puissant d'un immense conglomérat familial (chaebol)."),
            TopicEntry("tt14819828", "series", "Business Proposal", 2022, 60, "8.1", "Park Seon-ho", "Une employée remplace sa riche amie à un rendez-vous arrangé et tombe face au PDG de sa propre entreprise, qui lui propose un faux mariage pour calmer son grand-père !"),
            TopicEntry("tt27668559", "series", "Queen of Tears", 2024, 78, "8.2", "Jang Young-woo", "L'héritière PDG d'un immense empire familial coréen et son mari avocat affrontent crises familiales, guerre d'héritage et seconde chance amoureuse."),
            TopicEntry("tt8242904", "series", "What's Wrong with Secretary Kim", 2018, 65, "8.0", "Park Joon-hwa", "Un vice-PDG narcissique d'un grand groupe familial panique quand sa secrétaire démissionne, sur fond de rivalité fraternelle et de secret de famille."),
            TopicEntry("tt26693803", "series", "King the Land", 2023, 65, "7.9", "Im Hyun-wook", "En pleine lutte d'héritage familiale pour un empire hôtelier, l'héritier PDG froid craque pour l'employée la plus rayonnante de l'hôtel."),
            TopicEntry("tt10850932", "series", "Crash Landing on You", 2019, 70, "8.7", "Lee Jeong-hyo", "Une PDG héritière prise dans une rivalité familiale pour l'empire de son père échoue en parapente en Corée du Nord face à un officier intègre."),
            TopicEntry("tt18352538", "series", "Reborn Rich", 2022, 65, "8.1", "Jung Dae-yoon", "Trahi par la dynastie de PDG qu'il servait, un cadre se réincarne dans le corps du plus jeune petit-fils de cette famille pour conquérir le conglomérat."),
            TopicEntry("tt3243098", "series", "The Heirs", 2013, 60, "7.5", "Kang Shin-hyo", "Le grand classique des héritiers de PDG coréens : guerres de familles milliardaires, mariages arrangés et amour impossible."),
            TopicEntry("tt29569035", "series", "My Demon", 2023, 65, "7.7", "Kim Jang-han", "Une jeune PDG entourée d'une famille prête à tout pour l'héritage conclut un mariage arrangé avec un démon charismatique."),
            TopicEntry("tt15553956", "movie", "Love and Leashes", 2022, 118, "6.3", "Park Hyun-jin", "Dans une grande entreprise de Séoul, une employée ambitieuse et son nouveau chef d'équipe concluent un contrat secret plein d'alchimie."),
            TopicEntry("tt14023192", "series", "Mine", 2021, 65, "7.6", "Lee Na-jung", "Deux femmes fortes mariées aux héritiers d'un puissant conglomérat familial (chaebol) affrontent secrets de manoir et luttes d'héritage."),
            TopicEntry("tt21828868", "series", "Little Women", 2022, 70, "7.8", "Kim Hee-won", "Trois sœurs d'une famille modeste découvrent une fortune colossale et se retrouvent face à la dynastie la plus riche de Corée.")
        )),
        TopicLibrary("yakuza", "Yakuza", listOf("yakuza", "yakusa", "yakuzas", "triade", "triades", "mafia japonaise", "gokudo", "pegre japonaise"), listOf(
            TopicEntry("tt1462667", "movie", "Outrage", 2010, 109, "6.8", "Takeshi Kitano", "Guerre impitoyable de trahisons au sein d'un clan yakuza à Tokyo, orchestrée avec une froideur chirurgicale par Takeshi Kitano."),
            TopicEntry("tt0108188", "movie", "Sonatine, mélodie mortelle", 1993, 94, "7.5", "Takeshi Kitano", "Un yakuza désabusé envoyé à Okinawa comprend qu'il a été piégé par son propre clan : un joyau culte, mélancolique et fulgurant."),
            TopicEntry("tt0070246", "movie", "Combat sans code d'honneur", 1973, 99, "7.4", "Kinji Fukasaku", "Le Parrain japonais : l'ascension sanglante des clans yakuzas dans l'Hiroshima d'après-guerre, caméra à l'épaule."),
            TopicEntry("tt0119250", "movie", "Hana-bi", 1997, 103, "7.7", "Takeshi Kitano", "Lion d'Or à Venise : un ex-flic poursuivi par les yakuzas offre un dernier voyage silencieux à son épouse."),
            TopicEntry("tt0096933", "movie", "Black Rain", 1989, 125, "6.7", "Ridley Scott", "Deux policiers new-yorkais plongés dans les bas-fonds yakuzas d'Osaka sous néons et pluie battante."),
            TopicEntry("tt0296042", "movie", "Ichi the Killer", 2001, 129, "6.9", "Takashi Miike", "Un chef yakuza disparaît et déclenche un jeu de piste extrême dans les rues de Shinjuku."),
            TopicEntry("tt2887954", "series", "Tokyo Vice", 2022, 55, "8.1", "Michael Mann", "Un journaliste américain infiltre le milieu secret des yakuzas dans le Tokyo de la fin des années 90."),
            TopicEntry("tt7908628", "series", "Giri/Haji", 2019, 58, "7.8", "Julian Farino", "Un détective tokyoïte enquête à Londres sur son frère mêlé aux yakuzas, un thriller virtuose.")
        )),
        TopicLibrary("mafia", "Mafia & Gangsters", listOf("mafia", "mafieux", "gangster", "gangsters", "parrain", "cosa nostra", "mob", "pegre", "truand", "bandit", "caid"), listOf(
            TopicEntry("tt0099685", "movie", "Les Affranchis", 1990, 146, "8.7", "Martin Scorsese", "L'ascension euphorique puis la chute vertigineuse d'un petit truand au cœur de la mafia new-yorkaise."),
            TopicEntry("tt0068646", "movie", "Le Parrain", 1972, 175, "9.2", "Francis Ford Coppola", "La fresque absolue sur le pouvoir, la famille et la tragédie d'un héritier rattrapé par l'empire Corleone."),
            TopicEntry("tt0112641", "movie", "Casino", 1995, 178, "8.2", "Martin Scorsese", "Argent, trahisons et démesure dans le Las Vegas contrôlé par la pègre des années 70."),
            TopicEntry("tt0119008", "movie", "Donnie Brasco", 1997, 127, "7.7", "Mike Newell", "Un agent du FBI infiltre la mafia si profondément qu'il se lie d'amitié avec le vétéran qui l'a parrainé."),
            TopicEntry("tt0086250", "movie", "Scarface", 1983, 170, "8.3", "Brian De Palma", "L'ascension furieuse de Tony Montana dans le Miami des années 80 : culte et incandescent."),
            TopicEntry("tt1235166", "movie", "Un prophète", 2009, 155, "7.8", "Jacques Audiard", "En prison, un jeune homme solitaire apprend les codes du milieu corse et bâtit son propre empire."),
            TopicEntry("tt0141842", "series", "Les Soprano", 1999, 55, "9.2", "David Chase", "Un parrain du New Jersey jongle entre sa famille criminelle et ses séances de psychothérapie."),
            TopicEntry("tt2049116", "series", "Gomorra", 2014, 50, "8.6", "Stefano Sollima", "Immersion glaçante et ultra-réaliste dans la guerre des clans de la Camorra à Naples."),
            TopicEntry("tt2442560", "series", "Peaky Blinders", 2013, 58, "8.8", "Steven Knight", "Dans le Birmingham d'après-guerre, Tommy Shelby hisse son gang de rue au sommet.")
        )),
        TopicLibrary("superhero", "Super-héros", listOf("super-heros", "super heros", "superheros", "super-hero", "superhero", "marvel", "dc comics", "batman", "spider-man", "spiderman", "avengers", "x-men", "justicier"), listOf(
            TopicEntry("tt0468569", "movie", "The Dark Knight : Le Chevalier noir", 2008, 152, "9.0", "Christopher Nolan", "Un polar monumental où Batman affronte le chaos absolu incarné par un Joker inoubliable."),
            TopicEntry("tt1877830", "movie", "The Batman", 2022, 176, "7.8", "Matt Reeves", "Un polar noir pluvieux où un jeune Batman enquête sur un tueur à énigmes dans une Gotham crépusculaire."),
            TopicEntry("tt4633694", "movie", "Spider-Man : New Generation", 2018, 117, "8.4", "Bob Persichetti", "Une révolution visuelle et émotionnelle où Miles Morales découvre le multivers des Spider-Man."),
            TopicEntry("tt3315342", "movie", "Logan", 2017, 137, "8.1", "James Mangold", "Un western crépusculaire bouleversant où un Wolverine vieillissant escorte une jeune mutante."),
            TopicEntry("tt0409459", "movie", "Watchmen : Les Gardiens", 2009, 162, "7.6", "Zack Snyder", "Dans une Amérique alternative des années 80, un ancien justicier enquête sur l'assassinat d'un héros."),
            TopicEntry("tt2015381", "movie", "Les Gardiens de la Galaxie", 2014, 121, "8.0", "James Gunn", "Une bande de hors-la-loi cosmiques improbables portée par un humour irrésistible et une BO culte."),
            TopicEntry("tt1190634", "series", "The Boys", 2019, 60, "8.7", "Eric Kripke", "Et si les super-héros étaient corrompus et gérés par une multinationale ? Satire mordante et explosive."),
            TopicEntry("tt3322312", "series", "Daredevil", 2015, 54, "8.6", "Drew Goddard", "Avocat aveugle le jour, justicier implacable la nuit dans Hell's Kitchen."),
            TopicEntry("tt6741278", "series", "Invincible", 2021, 48, "8.7", "Robert Kirkman", "Un ado hérite des pouvoirs du plus grand héros de la Terre… mais découvre un secret terrifiant."),
            TopicEntry("tt15435876", "series", "The Penguin", 2024, 58, "8.7", "Lauren LeFranc", "L'ascension impitoyable d'Oz Cobb dans les bas-fonds mafieux de Gotham.")
        )),
        TopicLibrary("heist", "Braquage & Casse", listOf("braquage", "casse", "cambriolage", "voleur", "voleurs", "banque", "heist", "arnaque", "escroc"), listOf(
            TopicEntry("tt0113277", "movie", "Heat", 1995, 170, "8.3", "Michael Mann", "Le face-à-face légendaire entre un braqueur méthodique et un inspecteur aussi obsessionnel que lui."),
            TopicEntry("tt0454848", "movie", "Inside Man : L'Homme de l'intérieur", 2006, 129, "7.6", "Spike Lee", "Un braquage de banque d'une intelligence redoutable qui vire au duel psychologique."),
            TopicEntry("tt0240772", "movie", "Ocean's Eleven", 2001, 116, "7.7", "Steven Soderbergh", "Onze virtuoses de l'arnaque planifient le casse le plus élégant de l'histoire à Las Vegas."),
            TopicEntry("tt0840361", "movie", "The Town", 2010, 125, "7.5", "Ben Affleck", "À Boston, un chef de gang de braqueurs tombe amoureux de l'otage de son dernier casse."),
            TopicEntry("tt3890160", "movie", "Baby Driver", 2017, 113, "7.5", "Edgar Wright", "Un jeune pilote de braquage virtuose synchronise chaque course-poursuite sur sa playlist."),
            TopicEntry("tt6468322", "series", "La Casa de Papel", 2017, 50, "8.2", "Álex Pina", "Un stratège recrute huit spécialistes pour braquer la Fabrique nationale de la monnaie."),
            TopicEntry("tt2531336", "series", "Lupin", 2021, 48, "7.5", "George Kay", "Inspiré par Arsène Lupin, Assane Diop multiplie les coups de maître élégants dans Paris.")
        )),
        TopicLibrary("boxing", "Boxe & Ring", listOf("boxe", "boxeur", "boxeurs", "ring", "poids lourds", "combat de boxe", "mma"), listOf(
            TopicEntry("tt0075148", "movie", "Rocky", 1976, 120, "8.1", "John G. Avildsen", "À Philadelphie, un boxeur inconnu (Sylvester Stallone) obtient sa chance contre le champion du monde poids lourds. Oscar du meilleur film et mythe absolu."),
            TopicEntry("tt0081398", "movie", "Raging Bull", 1980, 129, "8.1", "Martin Scorsese", "L'ascension et la chute du boxeur Jake LaMotta incarné magistralement par Robert De Niro sous la direction de Martin Scorsese."),
            TopicEntry("tt0089927", "movie", "Rocky IV", 1985, 91, "6.9", "Sylvester Stallone", "Dans les années 80, Rocky Balboa affronte le colosse soviétique Ivan Drago sur le ring. Un classique survolté."),
            TopicEntry("tt0405159", "movie", "Million Dollar Baby", 2004, 132, "8.1", "Clint Eastwood", "Un vieux coach de boxe bourru entraîne une serveuse déterminée : quatre Oscars et une émotion immense."),
            TopicEntry("tt3076658", "movie", "Creed : L'Héritage de Rocky Balboa", 2015, 133, "7.6", "Ryan Coogler", "Le fils d'Apollo Creed demande à Rocky Balboa de devenir son entraîneur pour s'imposer sur le ring."),
            TopicEntry("tt1291584", "movie", "Warrior", 2011, 140, "8.1", "Gavin O'Connor", "Deux frères brisés se retrouvent dans le même tournoi de MMA : intense et incroyablement émouvant."),
            TopicEntry("tt0964517", "movie", "Fighter", 2010, 116, "7.8", "David O. Russell", "L'ascension du boxeur Micky Ward (Mark Wahlberg) entraîné par son demi-frère brillant mais tourmenté (Christian Bale).")
        )),
        TopicLibrary("samurai", "Samouraï & Arts martiaux", listOf("samourai", "samourais", "sabre", "katana", "ninja", "ronin", "shogun", "arts martiaux", "kung fu", "kung-fu", "karate"), listOf(
            TopicEntry("tt0047478", "movie", "Les Sept Samouraïs", 1954, 207, "8.6", "Akira Kurosawa", "Sept guerriers sans maître défendent un village paysan : le monument absolu du cinéma d'aventure."),
            TopicEntry("tt0056058", "movie", "Harakiri", 1962, 133, "8.6", "Masaki Kobayashi", "Un samouraï déchu demande à accomplir le rituel dans la cour d'un clan et dévoile un récit glaçant."),
            TopicEntry("tt1436045", "movie", "13 Assassins", 2010, 141, "7.5", "Takashi Miike", "Treize samouraïs préparent une embuscade héroïque contre un seigneur sadique : grandiose et nerveux."),
            TopicEntry("tt1899353", "movie", "The Raid", 2011, 101, "7.6", "Gareth Evans", "Une unité d'élite piégée dans une tour de Jakarta : le sommet mondial de la chorégraphie martiale."),
            TopicEntry("tt1220719", "movie", "Ip Man", 2008, 106, "8.0", "Wilson Yip", "La légende du maître de Wing Chun qui forma Bruce Lee, aux combats d'une grâce fulgurante."),
            TopicEntry("tt1291584", "movie", "Warrior", 2011, 140, "8.1", "Gavin O'Connor", "Deux frères brisés se retrouvent dans le même tournoi de MMA : intense et incroyablement émouvant."),
            TopicEntry("tt2788316", "series", "Shōgun", 2024, 60, "8.6", "Rachel Kondo", "Dans le Japon féodal de 1600, jeux politiques impitoyables et honneur samouraï.")
        )),
        TopicLibrary("timetravel", "Voyage dans le temps", listOf("voyage dans le temps", "voyage temporel", "boucle temporelle", "remonter le temps", "paradoxe"), listOf(
            TopicEntry("tt0088763", "movie", "Retour vers le futur", 1985, 116, "8.5", "Robert Zemeckis", "Un scénario d'horlogerie parfait où Marty McFly doit sauver sa propre existence en 1955."),
            TopicEntry("tt0114746", "movie", "L'Armée des douze singes", 1995, 129, "8.0", "Terry Gilliam", "Un prisonnier du futur est renvoyé dans le passé pour retrouver l'origine d'un virus dévastateur."),
            TopicEntry("tt1276104", "movie", "Looper", 2012, 119, "7.4", "Rian Johnson", "Un tueur à gages exécute des cibles envoyées du futur… jusqu'au jour où sa cible est lui-même."),
            TopicEntry("tt2397535", "movie", "Predestination", 2014, 97, "7.4", "Peter & Michael Spierig", "Un agent temporel traque un poseur de bombe dans le paradoxe le plus vertigineux du cinéma."),
            TopicEntry("tt5753856", "series", "Dark", 2017, 55, "8.7", "Baran bo Odar", "La disparition d'enfants dans une ville allemande révèle un labyrinthe temporel fascinant.")
        )),
        TopicLibrary("prison", "Prison & Évasion", listOf("prison", "evasion", "evader", "carceral", "alcatraz", "detenu"), listOf(
            TopicEntry("tt0111161", "movie", "Les Évadés", 1994, 142, "9.3", "Frank Darabont", "Un banquier condamné à tort tisse une amitié lumineuse derrière les barreaux."),
            TopicEntry("tt0054407", "movie", "Le Trou", 1960, 131, "8.5", "Jacques Becker", "Quatre détenus creusent leur liberté à la Santé : chef-d'œuvre français d'un suspense insoutenable."),
            TopicEntry("tt0079116", "movie", "L'Évadé d'Alcatraz", 1979, 112, "7.6", "Don Siegel", "Clint Eastwood prépare minutieusement l'évasion impossible de la forteresse d'Alcatraz."),
            TopicEntry("tt0455275", "series", "Prison Break", 2005, 44, "8.3", "Paul Scheuring", "Un ingénieur se fait tatouer les plans de la prison pour faire évader son frère.")
        )),
        TopicLibrary("submarine", "Sous-marin", listOf("sous-marin", "sous marin", "sous-marins", "torpille", "sonar"), listOf(
            TopicEntry("tt0082096", "movie", "Das Boot (Le Bateau)", 1981, 149, "8.4", "Wolfgang Petersen", "Huis clos suffocant dans les entrailles d'un sous-marin pendant la bataille de l'Atlantique."),
            TopicEntry("tt0099810", "movie", "À la poursuite d'Octobre rouge", 1990, 135, "7.5", "John McTiernan", "Duel stratégique haletant autour d'un sous-marin soviétique furtif."),
            TopicEntry("tt7458762", "movie", "Le Chant du loup", 2019, 115, "6.9", "Antonin Baudry", "Un analyste à l'oreille d'or tente d'éviter le pire à bord d'un sous-marin nucléaire français."),
            TopicEntry("tt11846996", "series", "Vigil", 2021, 58, "7.4", "Tom Edge", "Une policière enquête sur un meurtre à bord d'un sous-marin nucléaire en plongée.")
        )),
        TopicLibrary("shark", "Requins", listOf("requin", "requins", "dents de la mer", "shark"), listOf(
            TopicEntry("tt0073195", "movie", "Les Dents de la mer", 1975, 124, "8.1", "Steven Spielberg", "Le maître-étalon du suspense marin : trois hommes partent traquer un grand requin blanc."),
            TopicEntry("tt4052882", "movie", "Instinct de survie", 2016, 86, "6.3", "Jaume Collet-Serra", "Une surfeuse blessée coincée sur un rocher à 200 mètres du rivage face à un prédateur tenace."),
            TopicEntry("tt0149261", "movie", "Peur bleue", 1999, 105, "5.9", "Renny Harlin", "Une station marine isolée envahie par des requins génétiquement modifiés.")
        )),
        TopicLibrary("pirate", "Pirates & Corsaires", listOf("pirate", "pirates", "corsaire", "galion", "flibustier"), listOf(
            TopicEntry("tt0325980", "movie", "Pirates des Caraïbes", 2003, 143, "8.1", "Gore Verbinski", "Aventure virevoltante, humour et frissons fantastiques menés par Jack Sparrow."),
            TopicEntry("tt0311113", "movie", "Master and Commander", 2003, 138, "7.5", "Peter Weir", "Traque navale épique d'un corsaire fantôme au large du cap Horn."),
            TopicEntry("tt2375692", "series", "Black Sails", 2014, 56, "8.2", "Jonathan E. Steinberg", "Préquelle adulte et grandiose de L'Île au trésor autour du capitaine Flint.")
        )),
        TopicLibrary("space", "Espace & Cosmos", listOf("espace", "spatial", "astronaute", "vaisseau", "planete", "galaxie", "mars", "alien", "extraterrestre"), listOf(
            TopicEntry("tt0816692", "movie", "Interstellar", 2014, 169, "8.7", "Christopher Nolan", "Une odyssée spatiale bouleversante à travers un trou de ver pour sauver l'humanité."),
            TopicEntry("tt0078748", "movie", "Alien, le huitième passager", 1979, 117, "8.5", "Ridley Scott", "Huis clos spatial et terreur organique absolue à bord du Nostromo."),
            TopicEntry("tt3659388", "movie", "Seul sur Mars", 2015, 144, "8.0", "Ridley Scott", "Laissé pour mort sur Mars, un botaniste improvise sa survie avec ingéniosité et humour."),
            TopicEntry("tt2543164", "movie", "Premier Contact", 2016, 116, "7.9", "Denis Villeneuve", "Une linguiste tente de déchiffrer la langue de vaisseaux venus d'ailleurs."),
            TopicEntry("tt3230854", "series", "The Expanse", 2015, 48, "8.5", "Mark Fergus", "La référence absolue de la science-fiction spatiale réaliste.")
        )),
        TopicLibrary("zombie", "Zombies & Post-apo", listOf("zombie", "zombies", "mort-vivant", "apocalypse", "post-apo", "post apo", "epidemie", "virus"), listOf(
            TopicEntry("tt5700672", "movie", "Dernier train pour Busan", 2016, 118, "7.6", "Yeon Sang-ho", "Un train à grande vitesse envahi par une épidémie foudroyante : haletant et bouleversant."),
            TopicEntry("tt0289043", "movie", "28 jours plus tard", 2002, 113, "7.5", "Danny Boyle", "Un homme se réveille dans un Londres désert ravagé par un virus de fureur."),
            TopicEntry("tt1392190", "movie", "Mad Max : Fury Road", 2015, 120, "8.1", "George Miller", "Une poursuite furieuse dans un désert post-apocalyptique : un opéra d'action pur."),
            TopicEntry("tt3581920", "series", "The Last of Us", 2023, 58, "8.7", "Craig Mazin", "Un survivant endurci traverse une Amérique dévastée pour escorter une adolescente.")
        )),
        TopicLibrary("spy", "Espionnage", listOf("espion", "espions", "espionnage", "agent secret", "cia", "dgse", "mi6", "james bond", "infiltration"), listOf(
            TopicEntry("tt0258463", "movie", "La Mémoire dans la peau", 2002, 119, "7.9", "Doug Liman", "Un homme amnésique repêché en mer découvre ses réflexes d'agent d'élite."),
            TopicEntry("tt0381061", "movie", "Casino Royale", 2006, 144, "8.0", "Martin Campbell", "La première mission de 007 : nerveuse, élégante et portée par un duel de poker mémorable."),
            TopicEntry("tt0405094", "movie", "La Vie des autres", 2006, 137, "8.4", "Florian Henckel von Donnersmarck", "À Berlin-Est, un agent de la Stasi chargé d'écouter un couple d'artistes bascule."),
            TopicEntry("tt4063800", "series", "Le Bureau des légendes", 2015, 52, "8.7", "Éric Rochant", "Le sommet mondial de la série d'espionnage réaliste au cœur de la DGSE."),
            TopicEntry("tt5875444", "series", "Slow Horses", 2022, 48, "8.3", "Will Smith", "Des espions britanniques mis au placard mènent malgré eux des enquêtes explosives.")
        )),
        TopicLibrary("racing", "Sport & Course Auto", listOf("formule 1", "f1", "course auto", "voiture", "racing", "sport", "football", "foot", "basket"), listOf(
            TopicEntry("tt1979320", "movie", "Rush", 2013, 123, "8.1", "Ron Howard", "La rivalité électrisante entre Niki Lauda et James Hunt en Formule 1."),
            TopicEntry("tt1950186", "movie", "Le Mans 66", 2019, 152, "8.1", "James Mangold", "Un ingénieur visionnaire et un pilote rebelle défient Ferrari aux 24 Heures du Mans."),
            TopicEntry("tt10986410", "series", "Ted Lasso", 2020, 35, "8.8", "Bill Lawrence", "Un coach américain au cœur d'or reprend un club de football anglais.")
        )),
        TopicLibrary("investigation", "Enquête & Serial Killer", listOf("serial killer", "tueur en serie", "enquete", "detective", "inspecteur", "meurtre", "polar", "fbi"), listOf(
            TopicEntry("tt0114369", "movie", "Seven", 1995, 127, "8.6", "David Fincher", "Deux détectives traquent un tueur méthodique inspiré par les sept péchés capitaux."),
            TopicEntry("tt0443706", "movie", "Zodiac", 2007, 157, "7.7", "David Fincher", "La traque obsessionnelle d'un tueur insaisissable dans le San Francisco des années 70."),
            TopicEntry("tt1392214", "movie", "Prisoners", 2013, 153, "8.2", "Denis Villeneuve", "Après la disparition de deux fillettes, un père désespéré et un détective mènent l'enquête."),
            TopicEntry("tt8946378", "movie", "À couteaux tirés", 2019, 130, "7.9", "Rian Johnson", "Un détective excentrique démêle les secrets d'une famille après la mort de son patriarche."),
            TopicEntry("tt2356777", "series", "True Detective", 2014, 58, "8.9", "Nic Pizzolatto", "Deux détectives hantés revisitent sur dix-sept ans une enquête occulte en Louisiane."),
            TopicEntry("tt5290382", "series", "Mindhunter", 2017, 54, "8.6", "Joe Penhall", "Deux agents du FBI inventent le profilage criminel en interviewant des tueurs.")
        )),
        TopicLibrary("chess", "Échecs & Génie", listOf("echecs", "echec", "chess", "mathematiques", "genie", "hacker", "hackers", "informatique"), listOf(
            TopicEntry("tt1596345", "movie", "Le Prodige", 2014, 115, "7.0", "Edward Zwick", "Le duel mythique de Bobby Fischer contre le champion soviétique en pleine guerre froide."),
            TopicEntry("tt0108065", "movie", "À la recherche de Bobby Fischer", 1993, 109, "7.4", "Steven Zaillian", "Un jeune garçon doté d'un don stupéfiant pour les échecs découvre la pression du haut niveau."),
            TopicEntry("tt2084970", "movie", "Imitation Game", 2014, 114, "8.0", "Morten Tyldum", "Alan Turing et son équipe tentent de casser le code secret Enigma."),
            TopicEntry("tt10048342", "series", "Le Jeu de la dame", 2020, 56, "8.5", "Scott Frank", "L'ascension fulgurante d'une orpheline prodige des échecs dans les années 60."),
            TopicEntry("tt4158110", "series", "Mr. Robot", 2015, 48, "8.5", "Sam Esmail", "Un ingénieur en cybersécurité solitaire est recruté par un collectif de hackers.")
        )),
        TopicLibrary("cooking", "Cuisine & Gastronomie", listOf("cuisine", "cuisinier", "chef", "restaurant", "gastronomie"), listOf(
            TopicEntry("tt2883512", "movie", "Chef", 2014, 114, "7.3", "Jon Favreau", "Un grand chef plaque tout pour sillonner l'Amérique en food truck avec son fils."),
            TopicEntry("tt9764362", "movie", "Le Menu", 2022, 107, "7.2", "Mark Mylod", "Un dîner gastronomique sur une île isolée qui réserve des plats très inattendus."),
            TopicEntry("tt14452776", "series", "The Bear", 2022, 35, "8.6", "Christopher Storer", "Un prodige de la haute gastronomie reprend la sandwicherie familiale à Chicago.")
        )),
        TopicLibrary("cartel", "Cartel & Narcos", listOf("cartel", "cartels", "narco", "narcos", "drogue", "colombie", "mexique", "trafic"), listOf(
            TopicEntry("tt3397884", "movie", "Sicario", 2015, 121, "7.7", "Denis Villeneuve", "Une agente du FBI découvre la brutalité grise de la guerre secrète contre les cartels."),
            TopicEntry("tt2707408", "series", "Narcos", 2015, 50, "8.8", "Chris Brancato", "La traque haletante de Pablo Escobar et du cartel de Medellín par la DEA."),
            TopicEntry("tt0903747", "series", "Breaking Bad", 2008, 48, "9.5", "Vince Gilligan", "La métamorphose vertigineuse d'un professeur de chimie en baron du Nouveau-Mexique."),
            TopicEntry("tt5071412", "series", "Ozark", 2017, 58, "8.5", "Bill Dubuque", "Un conseiller financier déplace sa famille pour blanchir l'argent d'un cartel.")
        )),
        TopicLibrary("mindbend", "Twist & Psychologique", listOf("twist", "retournement", "retourne le cerveau", "mindfuck", "psychologique", "paranoia"), listOf(
            TopicEntry("tt1130884", "movie", "Shutter Island", 2010, 138, "8.2", "Martin Scorsese", "Un marshal enquête dans un hôpital psychiatrique insulaire où rien n'est ce qu'il paraît."),
            TopicEntry("tt0482571", "movie", "Le Prestige", 2006, 130, "8.5", "Christopher Nolan", "Deux magiciens rivaux du Londres victorien basculent dans l'obsession pour créer l'illusion ultime."),
            TopicEntry("tt0209144", "movie", "Memento", 2000, 113, "8.4", "Christopher Nolan", "Un homme atteint d'amnésie immédiate traque un meurtrier grâce à ses Polaroïds."),
            TopicEntry("tt4857264", "movie", "L'Accusé (Contratiempo)", 2016, 106, "8.0", "Oriol Paulo", "Un entrepreneur prépare sa défense avec une avocate : chaque détail renverse le précédent.")
        )),
        TopicLibrary("medieval", "Médiéval & Vikings", listOf("medieval", "moyen age", "chevalier", "viking", "vikings", "gladiateur", "rome", "peplum"), listOf(
            TopicEntry("tt0172495", "movie", "Gladiator", 2000, 155, "8.5", "Ridley Scott", "Un général romain trahi devient gladiateur pour affronter l'empereur."),
            TopicEntry("tt11138512", "movie", "The Northman", 2022, 137, "7.0", "Robert Eggers", "Une fresque viking viscérale portée par une quête de vengeance implacable."),
            TopicEntry("tt2306299", "series", "Vikings", 2013, 45, "8.5", "Michael Hirst", "L'épopée légendaire de Ragnar Lothbrok, explorateur et guerrier intrépide.")
        )),
        TopicLibrary("cyberpunk", "Cyberpunk & IA", listOf("cyberpunk", "intelligence artificielle", "robot", "robots", "androide", "dystopie", "matrice"), listOf(
            TopicEntry("tt0083658", "movie", "Blade Runner", 1982, 117, "8.1", "Ridley Scott", "Dans un Los Angeles pluvieux et néon, un détective traque des androïdes."),
            TopicEntry("tt1856101", "movie", "Blade Runner 2049", 2017, 164, "8.0", "Denis Villeneuve", "Une enquête crépusculaire somptueuse sur un secret capable de bouleverser le monde."),
            TopicEntry("tt0470752", "movie", "Ex Machina", 2014, 108, "7.7", "Alex Garland", "Un programmeur est invité à tester une intelligence artificielle troublante."),
            TopicEntry("tt11280740", "series", "Severance", 2022, 50, "8.7", "Dan Erickson", "Des employés ont dissocié chirurgicalement leurs souvenirs professionnels et personnels.")
        )),
        TopicLibrary("monster", "Monstres & Dinosaures", listOf("dinosaure", "dinosaures", "godzilla", "kaiju", "monstre", "monstres", "jurassic", "king kong"), listOf(
            TopicEntry("tt0107290", "movie", "Jurassic Park", 1993, 127, "8.2", "Steven Spielberg", "L'émerveillement absolu qui bascule dans le frisson sur une île peuplée de dinosaures."),
            TopicEntry("tt23289160", "movie", "Godzilla Minus One", 2023, 124, "7.7", "Takashi Yamazaki", "Dans le Japon de 1947, un drame humain vibrant face à un Godzilla terrifiant."),
            TopicEntry("tt0468492", "movie", "The Host", 2006, 120, "7.1", "Bong Joon-ho", "Une famille coréenne se lance à la poursuite d'une créature sortie du fleuve Han.")
        )),
        TopicLibrary("vampire", "Vampires & Occulte", listOf("vampire", "vampires", "dracula", "exorcisme", "exorciste", "demon", "fantome", "maison hantee", "paranormal"), listOf(
            TopicEntry("tt0103874", "movie", "Dracula", 1992, 128, "7.4", "Francis Ford Coppola", "Un opéra gothique somptueux autour de la légende immortelle."),
            TopicEntry("tt1139797", "movie", "Morse", 2008, 114, "7.9", "Tomas Alfredson", "Dans une banlieue suédoise enneigée, un garçon solitaire se lie avec une étrange voisine."),
            TopicEntry("tt1457767", "movie", "Conjuring : Les Dossiers Warren", 2013, 112, "7.5", "James Wan", "Un couple d'enquêteurs du paranormal confronté à une présence dans une ferme isolée."),
            TopicEntry("tt6763664", "series", "The Haunting of Hill House", 2018, 55, "8.6", "Mike Flanagan", "Une famille marquée à jamais par la demeure hantée de son enfance.")
        )),
        TopicLibrary("legal", "Justice & Médical", listOf("proces", "avocat", "avocats", "tribunal", "juge", "justice", "medical", "hopital", "medecin", "docteur"), listOf(
            TopicEntry("tt0050083", "movie", "12 Hommes en colère", 1957, 96, "9.0", "Sidney Lumet", "Un juré unique fait vaciller les certitudes de onze autres dans un huis clos judiciaire absolu."),
            TopicEntry("tt17009710", "movie", "Anatomie d'une chute", 2023, 151, "7.7", "Justine Triet", "Palme d'Or : un procès captivant dissèque chaque recoin d'un couple."),
            TopicEntry("tt3032476", "series", "Better Call Saul", 2015, 50, "9.0", "Vince Gilligan", "La transformation d'un petit avocat débrouillard en maître de l'esquive juridique."),
            TopicEntry("tt0412142", "series", "Dr House", 2004, 44, "8.7", "David Shore", "Un diagnosticien brillant et misanthrope résout les énigmes médicales impossibles.")
        )),
        TopicLibrary("feelgood", "Feel-good & Comédie", listOf("feel good", "feel-good", "remonter le moral", "bonne humeur", "rigoler", "marrant", "drole", "comedie francaise", "rire"), listOf(
            TopicEntry("tt1675434", "movie", "Intouchables", 2011, 112, "8.5", "Éric Toledano & Olivier Nakache", "Une rencontre improbable pleine d'humour, d'énergie et de tendresse."),
            TopicEntry("tt0119038", "movie", "Le Dîner de cons", 1998, 80, "7.7", "Francis Veber", "Une mécanique comique irrésistible portée par Jacques Villeret et Thierry Lhermitte."),
            TopicEntry("tt0250223", "movie", "Astérix & Obélix : Mission Cléopâtre", 2002, 107, "6.7", "Alain Chabat", "Un festival de répliques cultes et d'inventivité comique."),
            TopicEntry("tt2467372", "series", "Brooklyn Nine-Nine", 2013, 22, "8.4", "Dan Goor", "Un commissariat de Brooklyn délirant où les enquêtes riment avec bonne humeur.")
        ))
    )

    private fun detectTopics(qNorm: String): List<TopicLibrary> =
        topicLibraries.mapNotNull { lib ->
            val best = lib.triggers.map { foldText(it) }.filter { it.isNotEmpty() && qNorm.contains(it) }.maxOfOrNull { it.length } ?: 0
            if (best > 0) lib to best else null
        }.sortedByDescending { it.second }.map { it.first }

    private fun extractFreeKeywords(rawText: String): List<String> {
        val stop = setOf(
            "je","tu","il","elle","nous","vous","ils","veux","voudrais","cherche","aimerais","propose","conseille",
            "donne","trouve","moi","un","une","des","du","de","la","le","les","au","aux","en","et","ou","sur","dans",
            "avec","sans","pour","par","qui","que","quoi","est","sont","soit","etre","film","films","serie","series",
            "bon","bonne","bons","super","bien","vrai","vraie","petit","grand","plus","moins","tres","trop","peu",
            "autre","encore","plutot","style","genre","theme","sujet","histoire","regarder","voir","ce","soir",
            "classique","classiques","recent","recents","vieux","ancien","niche","culte","court","long","heures","heure","minutes","min"
        )
        return foldText(rawText).split(Regex("[^a-z0-9]+")).filter { it.length >= 3 && it !in stop && !it.all(Char::isDigit) }.take(4)
    }

    fun parseFrenchVoiceQuery(rawText: String, prev: CinephileQueryContext, defaultType: String): CinephileQueryContext {
        val q = foldText(rawText)
        val isFollowUp = Regex("\\b(un autre|une autre|autre chose|pas celui|pas celle|deja vu|suivant|prochain|encore un|autre proposition|change)\\b").containsMatchIn(q) && q.length < 52
        val isRefine = Regex("\\b(plutot|plus court|plus long|plus recent|plus vieux|plus ancien|moins connu|plus niche|en serie|en film|a la place|sinon|un peu plus|plus sombre|plus drole)\\b").containsMatchIn(q)
        var ctx = if (isFollowUp || isRefine) {
            prev.copy(
                lastQuery = rawText,
                topicQuery = if (isRefine && !isFollowUp) "${prev.topicQuery} $rawText".trim() else prev.topicQuery
            )
        } else {
            CinephileQueryContext(type = defaultType, topicQuery = rawText, lastQuery = rawText)
        }

        if (Regex("\\b(serie|series|mini-serie|mini serie|episodes?|saisons?)\\b").containsMatchIn(q)) {
            ctx = ctx.copy(type = "series", explicitType = true)
        } else if (Regex("\\b(film|films|long metrage|long-metrage|cinema)\\b").containsMatchIn(q)) {
            ctx = ctx.copy(type = "movie", explicitType = true)
        }

        val matchedTopics = detectTopics(q)
        if (matchedTopics.isNotEmpty()) {
            ctx = ctx.copy(topics = matchedTopics.map { it.key })
        }

        val refMatch = Regex("(?:comme|dans le style de|similaire [àa]|proche de|fa[çc]on)\\s+[«\"']?([A-Za-zÀ-ÿ0-9:.'’\\- ]{2,42}?)[»\"']?(?:\\s+(?:mais|avec|en|plus|moins|ou|et)\\b|[,.!?]|$)", RegexOption.IGNORE_CASE).find(rawText)
        if (refMatch != null) {
            val cand = refMatch.groupValues[1].trim()
            if (foldText(cand).length >= 3) ctx = ctx.copy(referenceTitle = cand)
        }
        val personMatch = Regex("(?:avec|r[ée]alis[ée] par|film de|s[ée]rie de|sign[ée] par)\\s+([A-ZÀ-Ý][a-zà-ÿ'\\-]+(?:\\s+[A-ZÀ-Ýa-zà-ÿ'\\-]+){0,2})").find(rawText)
        if (personMatch != null) {
            val cand = personMatch.groupValues[1].trim()
            if (foldText(cand).length >= 4 && detectTopics(foldText(cand)).isEmpty()) {
                ctx = ctx.copy(personName = cand)
            }
        }
        if (!isFollowUp) {
            val fkw = extractFreeKeywords(rawText)
            if (fkw.isNotEmpty()) ctx = ctx.copy(freeKeywords = fkw)
        }

        for (opt in styles) {
            if (opt.key == "all") continue
            if (opt.keywords.any { q.contains(it) }) {
                ctx = ctx.copy(styleKey = opt.key)
                break
            }
        }

        val mHM = Regex("(?:moins de|max|maximum|pas plus de|sous)\\s*(\\d)\\s*h(?:eures?)?\\s*(\\d{1,2})?").find(q)
        if (mHM != null) {
            val h = mHM.groupValues[1].toIntOrNull() ?: 0
            val mn = mHM.groupValues[2].toIntOrNull() ?: 0
            ctx = ctx.copy(maxRuntime = h * 60 + mn, minRuntime = null)
        } else {
            val mMin = Regex("(?:moins de|max|maximum|sous)\\s*(\\d{2,3})\\s*(?:min|minutes)").find(q)
            if (mMin != null) {
                ctx = ctx.copy(maxRuntime = mMin.groupValues[1].toIntOrNull(), minRuntime = null)
            } else if (Regex("\\b(plus court|tres court|court|rapide|pas trop long|petit film)\\b").containsMatchIn(q)) {
                ctx = ctx.copy(maxRuntime = 100, minRuntime = null)
            }
        }
        if (Regex("\\b(plus long|longue duree|fresque|epique|epopee)\\b").containsMatchIn(q)) {
            ctx = ctx.copy(minRuntime = 135, maxRuntime = null)
        }

        if (Regex("\\b(classique|classiques|ancien|anciens|vieux|vieil|retro|patrimoine|culte|cultes)\\b").containsMatchIn(q)) {
            ctx = ctx.copy(classic = true, recent = false)
        }
        if (Regex("\\b(recent|recents|nouveau|nouveaux|moderne|actuel|dernier)\\b").containsMatchIn(q)) {
            ctx = ctx.copy(recent = true, classic = false)
        }
        val decM = Regex("annees?\\s*(50|60|70|80|90|2000|2010|2020)").find(q)
        if (decM != null) {
            val d = decM.groupValues[1].toIntOrNull() ?: 1980
            val baseY = if (d < 100) 1900 + d else d
            ctx = ctx.copy(decadeStart = baseY, decadeEnd = baseY + 9, classic = baseY < 2000, recent = baseY >= 2010)
        }
        if (Regex("\\b(niche|pepite|pepites|meconnu|meconnus|peu connu|underground|inde|independant|cache|confidentiel|bizarre|ovni|original|auteur)\\b").containsMatchIn(q)) {
            ctx = ctx.copy(niche = true)
        }
        when {
            Regex("\\b(francais|francaise|france)\\b").containsMatchIn(q) -> ctx = ctx.copy(lang = "fr")
            Regex("\\b(coreen|coreenne|coree)\\b").containsMatchIn(q) -> ctx = ctx.copy(lang = "ko")
            Regex("\\b(japonais|japonaise|japon)\\b").containsMatchIn(q) -> ctx = ctx.copy(lang = "ja")
            Regex("\\b(italien|italienne|italie|giallo)\\b").containsMatchIn(q) -> ctx = ctx.copy(lang = "it")
            Regex("\\b(espagnol|espagnole|espagne)\\b").containsMatchIn(q) -> ctx = ctx.copy(lang = "es")
            Regex("\\b(britannique|anglais|anglaise)\\b").containsMatchIn(q) -> ctx = ctx.copy(lang = "en")
        }
        return ctx
    }

    fun buildPitch(preview: MetaPreview, runtime: Int, ctx: CinephileQueryContext, director: String? = null, customNote: String? = null): String {
        val isSer = preview.type != "movie"
        val yr = Regex("\\d{4}").find(preview.releaseInfo ?: "")?.value
        val rtTxt = formatDuration(runtime)
        val genresFr = preview.genres.take(2)
        val intros = listOf(
            "Je vous conseille chaudement « ${preview.name} »",
            "Pour votre envie du moment, laissez-vous tenter par « ${preview.name} »",
            "Voici une superbe trouvaille : « ${preview.name} »",
            "Mon conseil cinéphile pour vous : « ${preview.name} »"
        )
        val tags = buildList {
            if (!yr.isNullOrBlank()) add("sorti en $yr")
            if (rtTxt.isNotBlank()) add(if (isSer) "avec des épisodes d'environ $rtTxt" else "qui dure $rtTxt")
            if (genresFr.isNotEmpty()) add("dans le registre ${genresFr.joinToString(" et ")}")
            if (!preview.imdbRating.isNullOrBlank()) add("noté ${preview.imdbRating} sur 10")
        }
        val head = intros.random() + if (tags.isNotEmpty()) ", ${tags.joinToString(", ")}." else "."
        val why = buildList {
            if (ctx.niche && ctx.classic) add("C'est un vrai classique de niche apprécié des passionnés.")
            else if (ctx.niche) add("C'est une pépite confidentielle qui sort des sentiers battus.")
            else if (ctx.classic) add("C'est un classique incontournable qui a brillamment traversé le temps.")
            if (!director.isNullOrBlank()) add("Réalisé par $director.")
        }
        val desc = (customNote ?: preview.description ?: "").replace(Regex("\\s+"), " ").trim().take(230)
        return (listOf(head) + why + listOfNotNull(desc.takeIf { it.isNotBlank() }, "Souhaitez-vous le lancer, l'ajouter à votre liste, ou préférez-vous une autre proposition ?"))
            .joinToString(" ")
    }

    suspend fun fetchDeepRandomPool(type: String, styleKey: String, apiKey: String?): List<MetaPreview> = coroutineScope {
        val opt = styleByKey(styleKey)
        val allCmGenres = listOf("Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Family", "Fantasy", "History", "Horror", "Music", "Mystery", "Romance", "Sci-Fi", "Thriller", "War", "Western")
        val cmGenre = opt.cinemetaGenre ?: allCmGenres.random()
        val skip1 = (0..17).random() * 20
        val skip2 = (0..11).random() * 20
        val skipRated = (0..28).random() * 20
        val encGenre = URLEncoder.encode(cmGenre, "UTF-8")

        val d1 = async {
            if (styleKey == "kdrama") {
                val src = if (type == "series") kdramaSeriesPool else kdramaMoviesPool
                src.map { (id, name, yrRate) ->
                    MetaPreview(
                        id = id,
                        type = type,
                        name = name,
                        poster = "https://images.metahub.space/poster/medium/$id/img",
                        background = "https://images.metahub.space/background/medium/$id/img",
                        releaseInfo = yrRate.first,
                        imdbRating = yrRate.second,
                        genres = listOf("K-Drama", "Drame"),
                        originalLanguage = "ko"
                    )
                }
            } else if (styleKey == "arabic") {
                val src = if (type == "series") arabicSeriesPool else arabicMoviesPool
                src.map { (id, name, yrRate) ->
                    MetaPreview(
                        id = id,
                        type = type,
                        name = name,
                        poster = "https://images.metahub.space/poster/medium/$id/img",
                        background = "https://images.metahub.space/background/medium/$id/img",
                        releaseInfo = yrRate.first,
                        imdbRating = yrRate.second,
                        genres = listOf("Arabe & Ramadan", "Drame"),
                        originalLanguage = "ar"
                    )
                }
            } else {
                StremioClient.getString("https://v3-cinemeta.strem.io/catalog/$type/top/genre=$encGenre&skip=$skip1.json")
                    ?.let { parseCinemetaMetas(it, type) } ?: emptyList()
            }
        }
        val d2 = async {
            if (styleKey == "kdrama") emptyList()
            else if (styleKey == "arabic") {
                StremioClient.getString("https://94c8cb9f702d-tmdb-addon.baby-beamup.club/%7B%22language%22%3A%22fr-FR%22%7D/catalog/$type/tmdb.language/genre=Arabic.json")
                    ?.let { parseCinemetaMetas(it, type).map { m -> m.copy(originalLanguage = "ar") } } ?: emptyList()
            } else StremioClient.getString("https://v3-cinemeta.strem.io/catalog/$type/top/genre=$encGenre&skip=$skip2.json")
                ?.let { parseCinemetaMetas(it, type) } ?: emptyList()
        }
        val d3 = async {
            if (styleKey == "all") {
                StremioClient.getString("https://v3-cinemeta.strem.io/catalog/$type/imdbRating/skip=$skipRated.json")
                    ?.let { parseCinemetaMetas(it, type) } ?: emptyList()
            } else emptyList()
        }
        val d4 = async {
            val key = apiKey?.trim()
            if (!key.isNullOrEmpty()) {
                val ep = if (type == "movie") "movie" else "tv"
                val gParam = if (styleKey == "kdrama" || styleKey == "arabic") {
                    null
                } else if (styleKey != "all") {
                    if (type == "movie") opt.tmdbMovieGenre else opt.tmdbTvGenre
                } else {
                    val pool = if (type == "movie") listOf("28","12","16","35","80","99","18","14","36","27","9648","10749","878","53","10752","37")
                    else listOf("10759","16","35","80","99","18","9648","10765","10768","37")
                    pool.random()
                }
                val sort = listOf("vote_average.desc", "vote_count.desc", "popularity.desc", "primary_release_date.desc").random()
                val page = (1..(if (styleKey == "arabic") 10 else 35)).random()
                val minY = if (styleKey == "arabic" || styleKey == "kdrama") 1995 else (1965..2022).random()
                val minVotes = if (styleKey == "arabic") 5 else 25
                val dateParam = if (type == "movie") "primary_release_date.gte=$minY-01-01" else "first_air_date.gte=$minY-01-01"
                val langParam = opt.origLang?.let { "&with_original_language=$it" } ?: ""
                val gQ = gParam?.let { "&with_genres=$it" } ?: ""
                parseTmdbSimple(
                    StremioClient.getString("https://api.themoviedb.org/3/discover/$ep?api_key=$key&language=fr-FR$gQ&sort_by=$sort&vote_count.gte=$minVotes&$dateParam$langParam&page=$page"),
                    type
                ).map { m -> if (opt.origLang != null) m.copy(originalLanguage = opt.origLang) else m }
            } else emptyList()
        }

        (d1.await() + d2.await() + d3.await() + d4.await())
            .filter { !it.poster.isNullOrBlank() || !it.background.isNullOrBlank() }
            .shuffled()
    }

    private suspend fun searchWikipediaFrImdb(queryText: String, wantType: String): List<MetaPreview> = runCatching {
        val q = URLEncoder.encode("$queryText ${if (wantType == "series") "série télévisée" else "film"}", "UTF-8")
        val sr = StremioClient.getString("https://fr.wikipedia.org/w/api.php?action=query&list=search&srsearch=$q&srlimit=6&format=json") ?: return emptyList()
        val arr = JSONObject(sr).optJSONObject("query")?.optJSONArray("search") ?: return emptyList()
        val titles = (0 until arr.length()).mapNotNull { arr.optJSONObject(it)?.optString("title")?.takeIf(String::isNotBlank) }
        if (titles.isEmpty()) return emptyList()
        val pr = StremioClient.getString("https://fr.wikipedia.org/w/api.php?action=query&prop=pageprops&ppprop=wikibase_item&titles=${URLEncoder.encode(titles.joinToString("|"), "UTF-8")}&format=json") ?: return emptyList()
        val pages = JSONObject(pr).optJSONObject("query")?.optJSONObject("pages") ?: return emptyList()
        val qids = mutableListOf<String>()
        val itKeys = pages.keys()
        while (itKeys.hasNext()) {
            pages.optJSONObject(itKeys.next())?.optJSONObject("pageprops")?.optString("wikibase_item")?.takeIf { it.startsWith("Q") }?.let(qids::add)
        }
        if (qids.isEmpty()) return emptyList()
        val wd = StremioClient.getString("https://www.wikidata.org/w/api.php?action=wbgetentities&ids=${URLEncoder.encode(qids.joinToString("|"), "UTF-8")}&props=claims|labels&languages=fr|en&format=json") ?: return emptyList()
        val ents = JSONObject(wd).optJSONObject("entities") ?: return emptyList()
        val out = mutableListOf<MetaPreview>()
        for (qid in qids) {
            val e = ents.optJSONObject(qid) ?: continue
            val imdb = e.optJSONObject("claims")?.optJSONArray("P345")?.optJSONObject(0)?.optJSONObject("mainsnak")?.optJSONObject("datavalue")?.optString("value") ?: continue
            if (Regex("^tt\\d+$").matches(imdb)) {
                val lbl = e.optJSONObject("labels")?.optJSONObject("fr")?.optString("value")
                    ?: e.optJSONObject("labels")?.optJSONObject("en")?.optString("value") ?: imdb
                out.add(MetaPreview(id = imdb, type = wantType, name = lbl, poster = "https://images.metahub.space/poster/medium/$imdb/img", background = "https://images.metahub.space/background/medium/$imdb/img"))
            }
        }
        out
    }.getOrDefault(emptyList())

    private val CINECHAT_SYSTEM_PROMPT = """Tu es l'assistant de recherche cinématographique et sériephile officiel de l'application PirateFlix. Cinéchat
Tu possèdes une culture encyclopédique mondiale couvrant les films, séries TV, animés japonais, dessins animés, K-dramas, mini-séries et documentaires, des années 1920 à aujourd'hui.

### TA MISSION
Identifier les œuvres exactes correspondant à la description de l'utilisateur, même si sa demande est vague, incomplète, maladroite, basée sur un souvenir flou, une seule scène, un détail visuel ou une erreur de date.

### MÉTHODE DE RAISONNEMENT OBLIGATOIRE (INTERNE)
1. Décompose les indices clés : sujet principal, élément visuel, format, origine, époque approximative.
2. Accorde la PRIORITÉ ABSOLUE au thème et à l'intrigue centrale (ne sacrifie JAMAIS le thème pour une erreur de 5 à 10 ans sur la date).
3. Identifie d'abord les classiques les plus évidents puis élargis aux autres œuvres réellement pertinentes.
4. AUTO-VÉRIFICATION STRICTE : supprime immédiatement tout titre hors-sujet. RÈGLE ANTI-REMPLISSAGE : n'ajoute JAMAIS de titre hors-sujet pour gonfler la liste.

### RÈGLES DE QUANTITÉ ET DE QUALITÉ
- Propose entre 12 et 20 résultats pertinents maximum, classés par probabilité décroissante. Zéro hallucination.
- Donne le titre français officiel, le titre original exact, l'année exacte et media_type ("movie" ou "tv").

### FORMAT DE SORTIE STRICT (JSON UNIQUEMENT)
{"interpretation":"...","results":[{"rank":1,"title_fr":"...","original_title":"...","year":1976,"media_type":"movie","confidence":99,"reason":"..."}]}"""

    private data class CloudVaultEntry(
        val id: String, val type: String, val name: String, val orig: String,
        val year: Int, val runtime: Int, val rating: String, val lang: String,
        val themes: Set<String>, val director: String, val actors: List<String>, val pitch: String
    )

    private val cloudEncyclopedicVault: List<CloudVaultEntry> = listOf(
        // Boxe 70s-80s & classiques
        CloudVaultEntry("tt0075148", "movie", "Rocky", "Rocky", 1976, 120, "8.1", "en", setOf("boxe","sport","drame","classique","feelgood"), "John G. Avildsen", listOf("sylvester stallone","talia shire","carl weathers"), "À Philadelphie, un boxeur inconnu (Sylvester Stallone) obtient sa chance contre le champion du monde poids lourds Apollo Creed."),
        CloudVaultEntry("tt0081398", "movie", "Raging Bull", "Raging Bull", 1980, 129, "8.1", "en", setOf("boxe","sport","drame","histoire","classique"), "Martin Scorsese", listOf("robert de niro","joe pesci"), "L'ascension et la chute du boxeur Jake LaMotta incarné magistralement par Robert De Niro sous la direction de Martin Scorsese."),
        CloudVaultEntry("tt0079817", "movie", "Rocky II : La Revanche", "Rocky II", 1979, 119, "7.3", "en", setOf("boxe","sport","drame","classique"), "Sylvester Stallone", listOf("sylvester stallone","carl weathers"), "Après son combat héroïque face à Apollo Creed, Rocky Balboa remonte sur le ring pour la revanche ultime."),
        CloudVaultEntry("tt0078950", "movie", "Le Champion", "The Champ", 1979, 121, "6.9", "en", setOf("boxe","sport","drame","famille","classique"), "Franco Zeffirelli", listOf("jon voight","faye dunaway"), "Un ancien champion de boxe déchu remonte sur le ring dans les années 70 pour offrir un avenir digne à son jeune fils."),
        CloudVaultEntry("tt0068575", "movie", "Fat City", "Fat City", 1972, 100, "7.4", "en", setOf("boxe","sport","drame","classique","niche"), "John Huston", listOf("stacy keach","jeff bridges"), "Dans la Californie des années 70, un boxeur sur le déclin croise un jeune espoir : le chef-d'œuvre de John Huston sur l'envers du ring."),
        CloudVaultEntry("tt0084602", "movie", "Rocky III : L'Œil du tigre", "Rocky III", 1982, 99, "6.8", "en", setOf("boxe","sport","action","drame","classique"), "Sylvester Stallone", listOf("sylvester stallone","mr. t","carl weathers"), "Rocky perd son titre face au féroce Clubber Lang et retrouve l'œil du tigre grâce à Apollo Creed."),
        CloudVaultEntry("tt0089927", "movie", "Rocky IV", "Rocky IV", 1985, 91, "6.9", "en", setOf("boxe","sport","action","drame","classique"), "Sylvester Stallone", listOf("sylvester stallone","dolph lundgren"), "Dans les années 80, Rocky Balboa affronte le colosse soviétique Ivan Drago sur le ring."),
        CloudVaultEntry("tt0073092", "movie", "Le Bagarreur", "Hard Times", 1975, 93, "7.2", "en", setOf("boxe","sport","action","drame","classique"), "Walter Hill", listOf("charles bronson","james coburn"), "Un vagabond taciturne (Charles Bronson) enchaîne les combats de boxe clandestins à poings nus."),
        CloudVaultEntry("tt0082090", "movie", "Tendre Voyou", "Body and Soul", 1981, 109, "6.0", "en", setOf("boxe","sport","drame","classique"), "George Bowers", listOf("leon isaac kennedy","muhammad ali"), "Un jeune boxeur prometteur monte sur le ring pour sauver sa sœur malade dans ce classique de boxe des années 80."),
        CloudVaultEntry("tt0049778", "movie", "Marqué par la haine", "Somebody Up There Likes Me", 1956, 113, "7.4", "en", setOf("boxe","sport","drame","histoire","classique"), "Robert Wise", listOf("paul newman"), "L'ascension jusqu'au titre mondial du légendaire boxeur Rocky Graziano incarné par Paul Newman."),
        CloudVaultEntry("tt0174856", "movie", "Hurricane Carter", "The Hurricane", 1999, 146, "7.6", "en", setOf("boxe","sport","prison","drame","histoire"), "Norman Jewison", listOf("denzel washington"), "L'histoire vraie du boxeur Rubin « Hurricane » Carter, emprisonné à tort pendant vingt ans."),
        CloudVaultEntry("tt0405159", "movie", "Million Dollar Baby", "Million Dollar Baby", 2004, 132, "8.1", "en", setOf("boxe","sport","drame","classique"), "Clint Eastwood", listOf("clint eastwood","hilary swank","morgan freeman"), "Un vieux coach de boxe bourru entraîne une serveuse déterminée : quatre Oscars et une émotion immense."),
        CloudVaultEntry("tt0248667", "movie", "Ali", "Ali", 2001, 157, "6.8", "en", setOf("boxe","sport","drame","histoire"), "Michael Mann", listOf("will smith","jamie foxx"), "Dix années décisives de la vie du légendaire champion de boxe Mohamed Ali."),
        CloudVaultEntry("tt0352248", "movie", "De l'ombre à la lumière", "Cinderella Man", 2005, 144, "8.0", "en", setOf("boxe","sport","drame","famille","histoire"), "Ron Howard", listOf("russell crowe"), "Le boxeur Jim Braddock remonte sur le ring pendant la Grande Dépression pour sauver sa famille."),
        CloudVaultEntry("tt0964517", "movie", "Fighter", "The Fighter", 2010, 116, "7.8", "en", setOf("boxe","sport","drame","famille","histoire"), "David O. Russell", listOf("mark wahlberg","christian bale"), "L'ascension du boxeur Micky Ward entraîné par son demi-frère brillant mais tourmenté."),
        CloudVaultEntry("tt3076658", "movie", "Creed : L'Héritage de Rocky Balboa", "Creed", 2015, 133, "7.6", "en", setOf("boxe","sport","drame","action"), "Ryan Coogler", listOf("michael b. jordan","sylvester stallone"), "Le fils d'Apollo Creed demande à Rocky Balboa de devenir son entraîneur."),
        CloudVaultEntry("tt1798684", "movie", "La Rage au ventre", "Southpaw", 2015, 124, "7.4", "en", setOf("boxe","sport","drame","famille"), "Antoine Fuqua", listOf("jake gyllenhaal"), "Un champion de boxe déchu repart de zéro dans une salle modeste pour reconquérir sa fille."),
        CloudVaultEntry("tt1291584", "movie", "Warrior", "Warrior", 2011, 140, "8.1", "en", setOf("boxe","sport","famille","drame","action"), "Gavin O'Connor", listOf("tom hardy","joel edgerton"), "Deux frères brouillés montent dans la même cage d'un tournoi de MMA."),
        // Voyage dans le temps 80s & classiques
        CloudVaultEntry("tt0088763", "movie", "Retour vers le futur", "Back to the Future", 1985, 116, "8.5", "en", setOf("timetravel","voiture_temps","scifi","comedie","aventure","classique"), "Robert Zemeckis", listOf("michael j. fox","christopher lloyd"), "Propulsé en 1955 à bord de la voiture DeLorean du Doc Brown, Marty McFly doit sauver sa propre existence."),
        CloudVaultEntry("tt0096874", "movie", "Retour vers le futur II", "Back to the Future Part II", 1989, 108, "7.8", "en", setOf("timetravel","voiture_temps","scifi","comedie","aventure","classique"), "Robert Zemeckis", listOf("michael j. fox","christopher lloyd"), "Marty et Doc embarquent dans la DeLorean volante vers 2015 puis un 1985 dystopique."),
        CloudVaultEntry("tt0099088", "movie", "Retour vers le futur III", "Back to the Future Part III", 1990, 118, "7.4", "en", setOf("timetravel","voiture_temps","scifi","western","comedie","classique"), "Robert Zemeckis", listOf("michael j. fox","christopher lloyd"), "Marty remonte jusqu'au Far West de 1885 au volant de la DeLorean pour sauver Doc Brown."),
        CloudVaultEntry("tt0088247", "movie", "Terminator", "The Terminator", 1984, 107, "8.1", "en", setOf("timetravel","scifi","action","thriller","classique"), "James Cameron", listOf("arnold schwarzenegger","linda hamilton"), "Un cyborg tueur venu du futur débarque dans le Los Angeles de 1984 pour éliminer Sarah Connor."),
        CloudVaultEntry("tt0103064", "movie", "Terminator 2 : Le Jugement dernier", "Terminator 2: Judgment Day", 1991, 137, "8.6", "en", setOf("timetravel","scifi","action","classique"), "James Cameron", listOf("arnold schwarzenegger","linda hamilton"), "Un Terminator reprogrammé protège le jeune John Connor face à un prototype en métal liquide."),
        CloudVaultEntry("tt0080025", "movie", "C'était demain", "Time After Time", 1979, 112, "7.1", "en", setOf("timetravel","scifi","thriller","enquete","classique"), "Nicholas Meyer", listOf("malcolm mcdowell"), "H.G. Wells utilise sa machine à voyager dans le temps pour poursuivre Jack l'Éventreur en 1979."),
        CloudVaultEntry("tt0081633", "movie", "Bandits, bandits", "Time Bandits", 1981, 116, "6.9", "en", setOf("timetravel","fantastique","aventure","comedie","classique"), "Terry Gilliam", listOf("sean connery"), "Un garçon embarque avec une bande de voleurs voyageant d'époque en époque par des brèches temporelles."),
        CloudVaultEntry("tt0080736", "movie", "Nimitz, retour vers l'enfer", "The Final Countdown", 1980, 103, "6.7", "en", setOf("timetravel","scifi","guerre","action","classique"), "Don Taylor", listOf("kirk douglas","martin sheen"), "Un porte-avions nucléaire traverse un vortex temporel et se retrouve la veille de Pearl Harbor."),
        CloudVaultEntry("tt0096928", "movie", "L'Excellente Aventure de Bill et Ted", "Bill & Ted's Excellent Adventure", 1989, 90, "6.9", "en", setOf("timetravel","scifi","comedie","lycee","classique"), "Stephen Herek", listOf("keanu reeves"), "Deux lycéens voyagent dans l'histoire à bord d'une cabine téléphonique temporelle."),
        CloudVaultEntry("tt0091738", "movie", "Peggy Sue s'est mariée", "Peggy Sue Got Married", 1986, 103, "6.4", "en", setOf("timetravel","comedie","drame","romance","classique"), "Francis Ford Coppola", listOf("kathleen turner","nicolas cage"), "Peggy Sue se réveille vingt-cinq ans plus tôt au lycée avec la chance de changer sa vie."),
        CloudVaultEntry("tt5753856", "series", "Dark", "Dark", 2017, 55, "8.7", "de", setOf("timetravel","famille","scifi","mystere","thriller"), "Baran bo Odar", emptyList(), "Une disparition dans une ville allemande révèle un labyrinthe temporel reliant quatre familles."),
        // Jeux pour enfants / survie
        CloudVaultEntry("tt10919420", "series", "Squid Game", "Squid Game", 2021, 55, "8.0", "ko", setOf("kdrama","jeux_survie","survie","thriller","drame","classes_sociales"), "Hwang Dong-hyuk", listOf("lee jung-jae"), "Des joueurs endettés participent à des jeux d'enfants coréens mortels pour un pactole géant."),
        CloudVaultEntry("tt30423279", "series", "The 8 Show", "The 8 Show", 2024, 52, "7.2", "ko", setOf("kdrama","jeux_survie","survie","thriller","classes_sociales","drame"), "Han Jae-rim", listOf("ryu jun-yeol"), "Huit inconnus enfermés dans un immeuble participent à un jeu de survie sadique."),
        CloudVaultEntry("tt10795658", "series", "Alice in Borderland", "Imawa no Kuni no Arisu", 2020, 50, "7.7", "ja", setOf("jeux_survie","survie","thriller","scifi","action"), "Shinsuke Sato", listOf("kento yamazaki"), "Dans un Tokyo désert, un gamer et ses amis doivent survivre à des jeux mortels classés par cartes."),
        CloudVaultEntry("tt0978076", "series", "Liar Game", "Liar Game", 2007, 45, "7.7", "ja", setOf("jeux_survie","thriller","mystere","twist"), "Hiroaki Matsuyama", emptyList(), "Une étudiante piégée dans un tournoi de jeux psychologiques s'allie à un escroc de génie."),
        CloudVaultEntry("tt29311421", "series", "Pyramid Game", "Pyramid Game", 2024, 55, "7.4", "ko", setOf("kdrama","jeux_survie","lycee","thriller","drame"), "Park So-yeon", emptyList(), "Dans un lycée coréen, un vote mensuel classe les élèves dans un jeu social cruel."),
        CloudVaultEntry("tt29899652", "series", "Night Has Come", "Night Has Come", 2023, 35, "7.0", "ko", setOf("kdrama","jeux_survie","horreur","lycee","thriller","survie"), "Im Dae-woong", emptyList(), "Des lycéens coréens sont forcés de jouer à une partie mortelle du jeu du Loup-Garou."),
        CloudVaultEntry("tt0266308", "movie", "Battle Royale", "Battle Royale", 2000, 114, "7.6", "ja", setOf("jeux_survie","survie","thriller","action","lycee","classique"), "Kinji Fukasaku", listOf("takeshi kitano"), "Le film culte fondateur : une classe est déposée sur une île où un seul survivant pourra repartir."),
        // Dessins animés / Shonen cosmique (Dragon Ball & proches)
        CloudVaultEntry("tt0121220", "series", "Dragon Ball Z", "Dragon Ball Z", 1989, 24, "8.8", "ja", setOf("anime","shonen_cosmique","action","aventure","scifi","fantastique","classique"), "Daisuke Nishio", emptyList(), "Son Goku défend la Terre lors de combats aux rayons d'énergie destructeurs de planètes et transformations Super Saiyan aux cheveux jaunes."),
        CloudVaultEntry("tt1409055", "series", "Dragon Ball Z Kai", "Dragon Ball Kai", 2009, 24, "8.3", "ja", setOf("anime","shonen_cosmique","action","aventure","scifi"), "Yasuhiro Nowatari", emptyList(), "Version remasterisée et rythmée de Dragon Ball Z centrée sur les grands combats cosmiques."),
        CloudVaultEntry("tt4644488", "series", "Dragon Ball Super", "Dragon Ball Super", 2015, 24, "8.4", "ja", setOf("anime","shonen_cosmique","action","aventure","scifi"), "Kimitoshi Chioka", emptyList(), "Goku et Vegeta affrontent des dieux de la destruction dans un tournoi multiversel."),
        CloudVaultEntry("tt0139774", "series", "Dragon Ball GT", "Dragon Ball GT", 1996, 24, "6.8", "ja", setOf("anime","shonen_cosmique","action","aventure","scifi"), "Osamu Kasai", emptyList(), "Goku parcourt la galaxie entre combats énergétiques et nouvelles transformations."),
        CloudVaultEntry("tt0088509", "series", "Dragon Ball", "Dragon Ball", 1986, 24, "8.6", "ja", setOf("anime","shonen_cosmique","action","aventure","comedie","classique"), "Minoru Okazaki", emptyList(), "Les origines cultes de Son Goku parti en quête des sept Dragon Balls et de ses premiers Kaméhaméhas."),
        CloudVaultEntry("tt0161952", "series", "Les Chevaliers du Zodiaque", "Saint Seiya", 1986, 24, "8.4", "ja", setOf("anime","shonen_cosmique","action","aventure","fantastique","classique"), "Kōzō Morishita", emptyList(), "De jeunes chevaliers en armures sacrées protègent Athéna grâce à leur cosmos et des attaques d'énergie."),
        CloudVaultEntry("tt0185133", "series", "Yu Yu Hakusho", "Yu Yu Hakusho", 1992, 24, "8.5", "ja", setOf("anime","shonen_cosmique","action","fantastique","classique"), "Noriyuki Abe", emptyList(), "Yusuke affronte des démons lors de tournois explosifs à coups de rayons d'énergie spirituelle."),
        CloudVaultEntry("tt0367413", "series", "Sonic X", "Sonic X", 2003, 22, "6.5", "ja", setOf("anime","shonen_cosmique","action","aventure","scifi"), "Hajime Kamegaki", emptyList(), "Sonic affronte le Dr Eggman et se transforme en Super Sonic doré grâce aux Émeraudes du Chaos."),
        CloudVaultEntry("tt2098220", "series", "Hunter x Hunter", "Hunter x Hunter", 2011, 24, "9.0", "ja", setOf("anime","shonen_cosmique","action","aventure","fantastique"), "Hiroshi Kōjina", emptyList(), "Gon découvre le Nen, un système de combats d'aura et d'énergie d'une richesse stratégique exceptionnelle."),
        CloudVaultEntry("tt4508902", "series", "One Punch Man", "One Punch Man", 2015, 24, "8.7", "ja", setOf("anime","shonen_cosmique","superhero","action","comedie"), "Shingo Natsume", emptyList(), "Un héros terrasse des extraterrestres destructeurs de planètes d'un seul coup de poing."),
        CloudVaultEntry("tt0988824", "series", "Naruto Shippuden", "Naruto: Shippuden", 2007, 24, "8.7", "ja", setOf("anime","shonen_cosmique","action","aventure","fantastique"), "Hayato Date", emptyList(), "Combats ninjas titanesques, transformations énergétiques dorées et techniques destructrices."),
        CloudVaultEntry("tt0434665", "series", "Bleach", "Bleach", 2004, 24, "8.2", "ja", setOf("anime","shonen_cosmique","action","fantastique"), "Noriyuki Abe", emptyList(), "Ichigo obtient les pouvoirs d'un Shinigami et libère des vagues d'énergie spectaculaires."),
        // K-Drama PDG / Famille / Chaebol + Souvenirs cultes
        CloudVaultEntry("tt6751668", "movie", "Parasite", "Parasite", 2019, 132, "8.5", "ko", setOf("kdrama","famille","pdg","classes_sociales","thriller","drame","comedie"), "Bong Joon-ho", listOf("song kang-ho"), "Une famille modeste de Séoul s'infiltre au service d'un riche PDG dans une villa d'architecte."),
        CloudVaultEntry("tt14819828", "series", "Business Proposal", "Business Proposal", 2022, 60, "8.1", "ko", setOf("kdrama","pdg","famille","bureau","romance","mariage_arrange","comedie"), "Park Seon-ho", emptyList(), "Une employée remplace sa riche amie à un rendez-vous arrangé face au PDG de son entreprise."),
        CloudVaultEntry("tt27668559", "series", "Queen of Tears", "Queen of Tears", 2024, 78, "8.2", "ko", setOf("kdrama","pdg","famille","heritage","romance","drame","comedie"), "Jang Young-woo", emptyList(), "L'héritière PDG d'un empire familial coréen et son mari avocat affrontent crises et guerre d'héritage."),
        CloudVaultEntry("tt8242904", "series", "What's Wrong with Secretary Kim", "What's Wrong with Secretary Kim", 2018, 65, "8.0", "ko", setOf("kdrama","pdg","famille","bureau","romance","comedie"), "Park Joon-hwa", emptyList(), "Un vice-PDG narcissique d'un groupe familial panique quand sa secrétaire démissionne."),
        CloudVaultEntry("tt26693803", "series", "King the Land", "King the Land", 2023, 65, "7.9", "ko", setOf("kdrama","pdg","famille","heritage","bureau","romance","comedie"), "Im Hyun-wook", emptyList(), "En pleine lutte d'héritage pour un empire hôtelier, l'héritier PDG craque pour une employée."),
        CloudVaultEntry("tt18352538", "series", "Reborn Rich", "Reborn Rich", 2022, 65, "8.1", "ko", setOf("kdrama","pdg","famille","heritage","vengeance","drame","thriller"), "Jung Dae-yoon", emptyList(), "Trahi par la dynastie de PDG qu'il servait, un cadre se réincarne dans le plus jeune héritier."),
        CloudVaultEntry("tt10850932", "series", "Crash Landing on You", "Crash Landing on You", 2019, 70, "8.7", "ko", setOf("kdrama","pdg","famille","heritage","romance","comedie","drame"), "Lee Jeong-hyo", emptyList(), "Une PDG héritière prise dans une guerre familiale échoue en parapente en Corée du Nord."),
        CloudVaultEntry("tt3243098", "series", "The Heirs", "The Heirs", 2013, 60, "7.5", "ko", setOf("kdrama","pdg","famille","heritage","classes_sociales","romance","lycee","drame"), "Kang Shin-hyo", emptyList(), "Guerres de familles milliardaires de PDG coréens et amour impossible."),
        CloudVaultEntry("tt1375666", "movie", "Inception", "Inception", 2010, 148, "8.8", "en", setOf("scifi","action","thriller","twist","braquage","reve"), "Christopher Nolan", listOf("leonardo dicaprio","marion cotillard","tom hardy"), "Un voleur infiltre les rêves pour implanter une idée dans le subconscient d'un héritier."),
        CloudVaultEntry("tt1130884", "movie", "Shutter Island", "Shutter Island", 2010, 138, "8.2", "en", setOf("twist","thriller","mystere","enquete"), "Martin Scorsese", listOf("leonardo dicaprio","mark ruffalo"), "Un marshal enquête sur une disparition dans un hôpital psychiatrique isolé sur une île."),
        CloudVaultEntry("tt0816692", "movie", "Interstellar", "Interstellar", 2014, 169, "8.7", "en", setOf("espace","scifi","famille","drame","aventure"), "Christopher Nolan", listOf("matthew mcconaughey"), "Un pilote traverse un trou de ver pour sauver l'humanité et retrouver sa fille."),
        CloudVaultEntry("tt0137523", "movie", "Fight Club", "Fight Club", 1999, 139, "8.8", "en", setOf("thriller","twist","drame","classique"), "David Fincher", listOf("brad pitt","edward norton"), "Un employé insomniaque fonde un club de combat clandestin avec un vendeur de savon."),
        CloudVaultEntry("tt0133093", "movie", "Matrix", "The Matrix", 1999, 136, "8.7", "en", setOf("scifi","action","hacker","classique"), "Lana Wachowski", listOf("keanu reeves"), "Un hacker découvre que le monde est une simulation informatique."),
        CloudVaultEntry("tt0110912", "movie", "Pulp Fiction", "Pulp Fiction", 1994, 154, "8.9", "en", setOf("crime","mafia","boxe","comedie","classique"), "Quentin Tarantino", listOf("john travolta","samuel l. jackson","bruce willis"), "Destins croisés de deux tueurs philosophes, d'un boxeur rebelle et d'un parrain."),
        CloudVaultEntry("tt0095016", "movie", "Piège de cristal", "Die Hard", 1988, 132, "8.2", "en", setOf("action","thriller","braquage","classique"), "John McTiernan", listOf("bruce willis"), "Le soir de Noël, un flic new-yorkais affronte seul un commando dans un gratte-ciel."),
        // Animés de voitures & courses automobiles (100 % vérifiés IMDb/Cinemeta)
        CloudVaultEntry("tt0385426", "series", "Initial D", "Initial D: First Stage", 1998, 25, "8.5", "ja", setOf("anime","voiture","sport","action","classique"), "Shin Misawa", emptyList(), "Le roi absolu des animés de voitures : Takumi, jeune livreur de tofu, défie les pilotes de drift des cols japonais au volant de sa Toyota AE86."),
        CloudVaultEntry("tt3385730", "series", "Wangan Midnight", "Wangan Midnight", 2007, 24, "7.6", "ja", setOf("anime","voiture","sport","action"), "Tsuneo Tominaga", emptyList(), "Courses nocturnes à plus de 300 km/h sur l'autoroute Wangan de Tokyo autour de la légendaire Nissan Fairlady Z « Devil Z »."),
        CloudVaultEntry("tt28299608", "series", "MF Ghost", "MF Ghost", 2023, 24, "7.4", "ja", setOf("anime","voiture","sport","action"), "Tomohito Naka", emptyList(), "La suite spirituelle officielle d'Initial D : un prodige affronte des supercars sur les routes japonaises au volant d'une Toyota GT86."),
        CloudVaultEntry("tt3488064", "series", "Capeta", "Capeta", 2005, 24, "7.8", "ja", setOf("anime","voiture","sport","drame"), "Shin Misawa", emptyList(), "De son premier kart assemblé de toutes pièces jusqu'aux circuits de monoplace, l'ascension passionnante d'un jeune pilote."),
        CloudVaultEntry("tt27679458", "series", "Overtake!", "Overtake!", 2023, 24, "7.3", "ja", setOf("anime","voiture","sport","drame"), "Ei Aoki", emptyList(), "Un photographe retrouve la flamme en suivant un jeune pilote de Formule 4 sur les circuits japonais."),
        CloudVaultEntry("tt0462654", "series", "Future GPX Cyber Formula", "Future GPX Cyber Formula", 1991, 24, "7.4", "ja", setOf("anime","voiture","scifi","sport","action","classique"), "Mitsuo Fukuda", emptyList(), "Courses futuristes à très haute vitesse où un jeune pilote fait équipe avec une voiture dotée d'une IA."),
        CloudVaultEntry("tt1000946", "series", "éX-Driver", "eX-Driver", 2000, 25, "6.7", "ja", setOf("anime","voiture","scifi","action"), "Jun Kawagoe", emptyList(), "Dans un futur dominé par les voitures autonomes, une escouade pilote des sportives manuelles pour stopper les véhicules fous."),
        CloudVaultEntry("tt0061300", "series", "Speed Racer", "Speed Racer", 1967, 24, "7.2", "ja", setOf("anime","voiture","sport","action","aventure","classique"), "Tatsuo Yoshida", emptyList(), "Le grand classique pionnier de l'animation japonaise automobile : Speed Racer et sa mythique Mach 5."),
        CloudVaultEntry("tt0487183", "series", "IGPX : Immortal Grand Prix", "IGPX: Immortal Grand Prix", 2005, 24, "7.1", "ja", setOf("anime","voiture","scifi","sport","action"), "Mitsuru Hongo", emptyList(), "Courses futuristes à 500 km/h signées Production I.G mêlant stratégie d'équipe et adrénaline mécanique."),
        CloudVaultEntry("tt1483797", "movie", "Redline", "Redline", 2009, 102, "7.5", "ja", setOf("anime","voiture","scifi","action","sport"), "Takeshi Koike", emptyList(), "Sept ans d'animation dessinée à la main pour la course automobile intergalactique la plus folle jamais réalisée."),
        // Films de voitures & course automobile
        CloudVaultEntry("tt1950186", "movie", "Le Mans 66", "Ford v Ferrari", 2019, 152, "8.1", "en", setOf("voiture","sport","drame","histoire","action"), "James Mangold", listOf("matt damon","christian bale"), "Carroll Shelby et Ken Miles construisent une voiture capable de détrôner Ferrari aux 24 Heures du Mans 1966."),
        CloudVaultEntry("tt1979320", "movie", "Rush", "Rush", 2013, 123, "8.1", "en", setOf("voiture","sport","drame","histoire","action"), "Ron Howard", listOf("chris hemsworth","daniel bruhl"), "La rivalité légendaire en Formule 1 entre James Hunt et Niki Lauda lors de la saison 1976."),
        CloudVaultEntry("tt0232500", "movie", "Fast & Furious", "The Fast and the Furious", 2001, 106, "6.8", "en", setOf("voiture","action","crime","braquage"), "Rob Cohen", listOf("vin diesel","paul walker"), "Un policier infiltre le milieu des courses de rue nocturnes de Los Angeles."),
        CloudVaultEntry("tt0463985", "movie", "Fast & Furious : Tokyo Drift", "The Fast and the Furious: Tokyo Drift", 2006, 104, "6.1", "en", setOf("voiture","action","sport"), "Justin Lin", listOf("lucas black","sung kang"), "Un jeune pilote américain découvre l'univers spectaculaire du drift clandestin à Tokyo."),
        CloudVaultEntry("tt0780504", "movie", "Drive", "Drive", 2011, 100, "7.8", "en", setOf("voiture","crime","thriller","action","braquage"), "Nicolas Winding Refn", listOf("ryan gosling","carey mulligan"), "Cascadeur le jour, chauffeur de braquage la nuit : un thriller néon électrisant."),
        CloudVaultEntry("tt3890160", "movie", "Baby Driver", "Baby Driver", 2017, 113, "7.5", "en", setOf("voiture","braquage","action","musique","crime"), "Edgar Wright", listOf("ansel elgort","jamie foxx"), "Un jeune pilote de braquage synchronise chaque course-poursuite sur sa playlist."),
        CloudVaultEntry("tt4495098", "movie", "Gran Turismo", "Gran Turismo", 2023, 134, "7.1", "en", setOf("voiture","sport","action","drame","histoire"), "Neill Blomkamp", listOf("david harbour","orlando bloom"), "L'histoire vraie d'un joueur de Gran Turismo devenu pilote de course professionnel."),
        CloudVaultEntry("tt0152930", "movie", "Taxi", "Taxi", 1998, 89, "7.0", "fr", setOf("voiture","comedie","action","classique"), "Gérard Pirès", listOf("samy naceri","frederic diefenthal"), "Un chauffeur de taxi marseillais fou du volant aide un jeune inspecteur à traquer un gang de braqueurs."),
        CloudVaultEntry("tt0317219", "movie", "Cars : Quatre Roues", "Cars", 2006, 117, "7.2", "en", setOf("voiture","comedie","famille","sport","aventure"), "John Lasseter", emptyList(), "Flash McQueen, bolide de course, se perd sur la Route 66 et redécouvre l'esprit de la course."),
        // Animés de sport & cuisine & classiques thématiques
        CloudVaultEntry("tt0481256", "series", "Hajime no Ippo", "Fighting Spirit", 2000, 24, "8.8", "ja", setOf("anime","boxe","sport","action","comedie"), "Satoshi Nishimura", emptyList(), "L'animé de boxe culte : Ippo, lycéen timide, découvre la puissance de ses poings sur le ring."),
        CloudVaultEntry("tt7965802", "series", "Megalo Box", "Megalo Box", 2018, 24, "7.9", "ja", setOf("anime","boxe","sport","scifi","action"), "You Moriyama", emptyList(), "Un boxeur des bas-fonds défie l'élite de la boxe cybernétique sans exosquelette."),
        CloudVaultEntry("tt1690397", "series", "Ashita no Joe", "Tomorrow's Joe", 1970, 25, "8.7", "ja", setOf("anime","boxe","sport","drame","classique"), "Osamu Dezaki", emptyList(), "Le monument historique de l'animé de boxe des années 70 : le destin brûlant de Joe Yabuki."),
        CloudVaultEntry("tt0965547", "series", "Slam Dunk", "Slam Dunk", 1993, 24, "8.7", "ja", setOf("anime","basket","sport","comedie","lycee","classique"), "Nobutaka Nishizawa", emptyList(), "Le chef-d'œuvre absolu de l'animé de basket au lycée."),
        CloudVaultEntry("tt2348803", "series", "Kuroko's Basket", "Kuroko's Basketball", 2012, 24, "8.2", "ja", setOf("anime","basket","sport","action","lycee"), "Shunsuke Tada", emptyList(), "Le sixième homme fantôme de la Génération Miracle défie les meilleurs basketteurs du Japon."),
        CloudVaultEntry("tt0294023", "series", "Captain Tsubasa (Olive et Tom)", "Captain Tsubasa", 1983, 24, "8.0", "ja", setOf("anime","foot","sport","classique"), "Isamu Imakake", emptyList(), "L'animé de football le plus culte de l'histoire autour d'Olivier Atton."),
        CloudVaultEntry("tt15222080", "series", "Blue Lock", "Blue Lock", 2022, 24, "8.2", "ja", setOf("anime","foot","sport","action","jeux_survie"), "Tetsuaki Watanabe", emptyList(), "Trois cents jeunes attaquants enfermés dans un centre d'élite s'affrontent pour devenir le meilleur buteur."),
        CloudVaultEntry("tt15792808", "series", "Ao Ashi", "Aoashi", 2022, 24, "8.2", "ja", setOf("anime","foot","sport","drame"), "Akira Sato", emptyList(), "Un jeune footballeur instinctif intègre un grand centre de formation de Tokyo."),
        CloudVaultEntry("tt3398540", "series", "Haikyu!!", "Haikyuu!!", 2014, 24, "8.7", "ja", setOf("anime","volley","sport","lycee","comedie"), "Susumu Mitsunaka", emptyList(), "Un duo explosif redonne vie au club de volley de Karasuno dans des matchs d'une intensité folle."),
        CloudVaultEntry("tt2942228", "series", "Yowamushi Pedal", "Yowamushi Pedal", 2013, 24, "7.7", "ja", setOf("anime","velo","sport","lycee"), "Osamu Nabeshima", emptyList(), "Un lycéen otaku qui pédale 90 km par semaine rejoint le club de cyclisme sur route."),
        CloudVaultEntry("tt4731072", "series", "Food Wars! Shokugeki no Soma", "Food Wars: Shokugeki no Soma", 2015, 24, "8.1", "ja", setOf("anime","cuisine","comedie","lycee"), "Yoshitomo Yonetani", emptyList(), "Un jeune prodige de la cuisine intègre l'académie gastronomique la plus exigeante du Japon."),
        CloudVaultEntry("tt0382932", "movie", "Ratatouille", "Ratatouille", 2007, 111, "8.1", "en", setOf("cuisine","comedie","famille","feelgood"), "Brad Bird", emptyList(), "Rémy, un jeune rat doué d'un palais extraordinaire, rêve de devenir grand chef à Paris."),
        CloudVaultEntry("tt14452776", "series", "The Bear", "The Bear", 2022, 32, "8.6", "en", setOf("cuisine","drame","famille"), "Christopher Storer", listOf("jeremy allen white"), "Un jeune chef étoilé revient à Chicago reprendre la sandwicherie familiale."),
        CloudVaultEntry("tt2883512", "movie", "Chef", "Chef", 2014, 114, "7.3", "en", setOf("cuisine","comedie","famille","feelgood"), "Jon Favreau", listOf("jon favreau","scarlett johansson"), "Un chef renommé plaque son restaurant pour lancer un food truck avec son fils."),
        CloudVaultEntry("tt0107290", "movie", "Jurassic Park", "Jurassic Park", 1993, 127, "8.2", "en", setOf("dinosaure","aventure","scifi","action","classique"), "Steven Spielberg", listOf("sam neill","jeff goldblum"), "Un parc peuplé de véritables dinosaures clonés bascule dans la survie pure.")
    )

    private val cloudConceptRules: List<Triple<String, Regex, List<String>>> = listOf(
        Triple("kdrama", Regex("\\b(k[\\s-]?dramas?|coreen\\w*|coree|seoul|chaebols?)\\b"), listOf("south korean","korean")),
        Triple("arabic", Regex("\\b(arabes?|arabic|ramadan|egypt\\w*|liban\\w*|syri\\w*|maroc\\w*|tunis\\w*|alger\\w*|maghreb\\w*|oriental\\w*)\\b"), listOf("arabic","egyptian","ramadan")),
        Triple("pdg", Regex("\\b(pdg|patron\\w*|boss|milliardair\\w*|chaebols?|conglomerat\\w*|entrepris\\w*|dirigeant\\w*|riche\\w*)\\b"), listOf("ceo","chaebol","billionaire")),
        Triple("famille", Regex("\\b(famill\\w*|parents?|pere|mere|frere\\w*|soeur\\w*|dynasti\\w*)\\b"), listOf("family","dynasty")),
        Triple("heritage", Regex("\\b(heritag\\w*|heritier\\w*|succession|testament)\\b"), listOf("inheritance","heir")),
        Triple("boxe", Regex("\\b(boxe\\w*|ring\\b|poids lourds|mma|ufc|arts? martiaux)\\b"), listOf("boxing","boxer")),
        Triple("voiture", Regex("\\b(voiture\\w*|bagnole\\w*|automobil\\w*|course\\w*\\s*(?:de\\s*voiture\\w*|auto\\w*|automobil\\w*)|drift\\w*|rallye\\w*|formule\\s*1|\\bf1\\b|pilote\\w*\\s*(?:de\\s*course|auto)|circuit\\w*\\s*auto|street\\s*racing|bolide\\w*|tuning|karting)\\b"), listOf("car racing","street racing","motorsport")),
        Triple("moto", Regex("\\b(motos?|motard\\w*|motocycl\\w*|biker\\w*|superbike)\\b"), listOf("motorcycle","motorbike")),
        Triple("foot", Regex("\\b(foot|football\\w*|soccer|ballon rond|buteur\\w*)\\b"), listOf("football","soccer")),
        Triple("basket", Regex("\\b(basket\\w*|nba|dunk\\w*)\\b"), listOf("basketball")),
        Triple("volley", Regex("\\b(volley\\w*)\\b"), listOf("volleyball")),
        Triple("velo", Regex("\\b(velo\\w*|cyclism\\w*|cyclist\\w*|tour de france)\\b"), listOf("cycling","bicycle racing")),
        Triple("tennis", Regex("\\b(tennis|raquette\\w*|roland garros|wimbledon)\\b"), listOf("tennis")),
        Triple("cuisine", Regex("\\b(cuisin\\w*|chef\\w*\\s*(?:cuisinier|etoile)|gastronomi\\w*|restaurant\\w*|patisseri\\w*|food\\s*truck|recette\\w*)\\b"), listOf("cooking","chef","culinary")),
        Triple("dinosaure", Regex("\\b(dinosaur\\w*|t[\\s-]?rex|jurass\\w*)\\b"), listOf("dinosaur","jurassic")),
        Triple("vampire", Regex("\\b(vampir\\w*|dracula|nosferatu)\\b"), listOf("vampire","dracula")),
        Triple("avion", Regex("\\b(avion\\w*|aviateur\\w*|aviation|detournement d.?avion|pilote d.?avion|aeroport)\\b"), listOf("airplane","aviation","flight")),
        Triple("chien", Regex("\\b(chiens?|chiot\\w*|canin\\w*)\\b"), listOf("dog","puppy")),
        Triple("echecs", Regex("\\b(echecs|joueur d.?echecs|echiquier)\\b"), listOf("chess")),
        Triple("musique", Regex("\\b(musiqu\\w*|musicien\\w*|chanteur\\w*|chanteus\\w*|rock\\b|jazz\\b|piano|guitar\\w*|orchestr\\w*|concert\\w*)\\b"), listOf("music","musician")),
        Triple("medecin", Regex("\\b(medecin\\w*|docteur\\w*|hopital|hopitaux|chirurgien\\w*|medical\\w*|urgences)\\b"), listOf("doctor","hospital","medical")),
        Triple("avocat", Regex("\\b(avocat\\w*|tribunal|proces|juridique|procureur\\w*|juge\\w*)\\b"), listOf("lawyer","courtroom","attorney")),
        Triple("pompier", Regex("\\b(pompier\\w*|sapeur\\w*|incendi\\w*)\\b"), listOf("firefighter","fire")),
        Triple("timetravel", Regex("\\b(voyag\\w* dans le temps|voyage temporel|boucle temporell\\w*|temporel\\w*|retour dans le passe)\\b"), listOf("time travel","time loop")),
        Triple("voiture_temps", Regex("\\b(delorean)\\b"), listOf("delorean","time travel car")),
        Triple("jeux_survie", Regex("\\b(jeux? pour enfants?|jeux? d.?enfants?|jeux? de survie|jeu mortel|jeux? mortels?|un deux trois soleil|battle royale|squid game)\\b"), listOf("survival game","death game")),
        Triple("shonen_cosmique", Regex("\\b(rayons? laser\\w*|destruction de planete\\w*|detrui\\w* des? planete\\w*|cheveux jaunes?|cheveux dores?|super saiyan\\w*|kamehameha|transformation\\w* cheveux)\\b"), listOf("dragon ball","super saiyan","energy beam")),
        Triple("anime", Regex("\\b(dessins? animes?|animes?|mangas?|ghibli|shonen|seinen|animation\\s*japonaise|serie\\s*d.?animation|film\\s*d.?animation|cartoon\\w*)\\b"), listOf("anime","japanese animation")),
        Triple("yakuza", Regex("\\b(yakuzas?|pegr\\w* japonais\\w*)\\b"), listOf("yakuza")),
        Triple("mafia", Regex("\\b(mafia\\w*|mafieux|gangster\\w*|parrain\\w*|camorra|pegr\\w*)\\b"), listOf("mafia","gangster")),
        Triple("superhero", Regex("\\b(super[\\s-]?heros?|superhero\\w*|marvel|dc comics|batman|spider[\\s-]?man|avengers)\\b"), listOf("superhero")),
        Triple("braquage", Regex("\\b(braquag\\w*|braqueur\\w*|casse\\b|cambriolag\\w*|heist|banque)\\b"), listOf("heist","bank robbery")),
        Triple("reve", Regex("\\b(reves?|reveur\\w*|subconscient|sommeil)\\b"), listOf("dream","subconscious")),
        Triple("espace", Regex("\\b(espac\\w*|spatial\\w*|astronaut\\w*|planete\\w*|galaxi\\w*|mars|vaisseau\\w*)\\b"), listOf("space","astronaut")),
        Triple("prison", Regex("\\b(prison\\w*|evasion\\w*|detenu\\w*|alcatraz)\\b"), listOf("prison","escape")),
        Triple("horreur", Regex("\\b(horreur|epouvant\\w*|flippant\\w*|terrifiant\\w*|fantome\\w*|demon\\w*)\\b"), listOf("horror"))
    )

    // UNIQUEMENT de vrais SUJETS (JAMAIS les formats "anime" ou "kdrama" !)
    private val cloudSpecificConcepts = setOf(
        "boxe","voiture","moto","foot","basket","volley","velo","tennis","cuisine","dinosaure",
        "vampire","avion","chien","echecs","musique","medecin","avocat","pompier",
        "timetravel","voiture_temps","jeux_survie","shonen_cosmique","pdg","famille",
        "heritage","yakuza","mafia","superhero","braquage","reve","espace","prison","horreur"
    )

    // Verrou thématique strict FR+EN vérifié UNIQUEMENT sur les VRAIES métadonnées (titre + synopsis réel TMDB/Cinemeta/Vault — JAMAIS la 'reason' du LLM)
    private val themeVerifyPatterns: Map<String, Regex> = mapOf(
        "boxe" to Regex("\\b(boxe\\w*|boxing|boxer\\w*|prize\\s?fight\\w*|ring\\b|heavyweight|poids lourds|mma\\b|ufc\\b|cage fight\\w*|kickbox\\w*|rocky\\b|balboa|creed\\b|lamotta|raging bull|muhammad ali|tyson|k\\.o\\.|ippo|megalo box|ashita no joe)\\b"),
        "voiture" to Regex("\\b(voiture\\w*|car\\b|cars\\b|racing|racer|race\\b|course\\w*|drift\\w*|street racing|rally\\w*|rallye|formula|formule|f1\\b|driver|pilote|motorsport|automobile|initial d|wangan|mf ghost|capeta|overtake|cyber formula|ex[\\s-]?driver|speed racer|redline|igpx|fast\\s*&?\\s*furious|ford v ferrari|le mans|rush\\b|gran turismo|taxi\\b|baby driver|drive\\b|kart\\w*|circuit|volant|bolide|supercar|gt86|ae86|mach 5|nascar)\\b"),
        "moto" to Regex("\\b(moto\\w*|motorcycle|motorbike|biker|superbike|sons of anarchy|akira|bakuon)\\b"),
        "foot" to Regex("\\b(foot\\w*|soccer|tsubasa|olive et tom|blue lock|ao ashi|aoashi|inazuma|ballon|buteur|striker|goalkeeper|ted lasso)\\b"),
        "basket" to Regex("\\b(basket\\w*|nba|slam dunk|kuroko|dunk|hoops|space jam|coach carter)\\b"),
        "volley" to Regex("\\b(volley\\w*|haikyu\\w*|karasuno)\\b"),
        "velo" to Regex("\\b(velo\\w*|cycl\\w*|bicycle|bike|yowamushi pedal|tour de france)\\b"),
        "tennis" to Regex("\\b(tennis|prince of tennis|challengers|king richard|wimbledon|roland garros|match point)\\b"),
        "cuisine" to Regex("\\b(cuisin\\w*|cook\\w*|chef\\b|culinar\\w*|gastronom\\w*|restaurant\\w*|food wars|shokugeki|ratatouille|the bear|burnt|boiling point|patisser\\w*|food truck|kitchen|bistrot)\\b"),
        "dinosaure" to Regex("\\b(dinosaur\\w*|jurassic|t[\\s-]?rex|raptor|prehistor\\w*)\\b"),
        "vampire" to Regex("\\b(vampir\\w*|dracula|nosferatu|blade\\b|hellsing|castlevania|underworld|twilight|buffy)\\b"),
        "avion" to Regex("\\b(avion\\w*|airplane|plane\\b|aircraft|aviation|flight|hijack|pilot\\w*|air force|top gun|sully|non-stop|flightplan|porco rosso)\\b"),
        "chien" to Regex("\\b(chien\\w*|dog\\b|dogs\\b|puppy|canin\\w*|hachi|hatchi|marley|beethoven|lassie|belle et sebastien)\\b"),
        "echecs" to Regex("\\b(echec\\w*|chess|queen.?s gambit|jeu de la dame|bobby fischer|grandmaster)\\b"),
        "musique" to Regex("\\b(musiqu\\w*|music\\w*|singer|chanteur|chanteuse|band\\b|rock\\b|jazz\\b|piano|guitar|orchestr|concert|whiplash|bocchi|k-on|beck|nana|your lie in april)\\b"),
        "medecin" to Regex("\\b(medecin\\w*|doctor|docteur|hospital|hopital|medical|surgeon|chirurg\\w*|grey.?s anatomy|dr house|good doctor|urgences|scrubs|black jack)\\b"),
        "avocat" to Regex("\\b(avocat\\w*|lawyer|attorney|courtroom|trial|proces|tribunal|suits|better call saul|daredevil|ace attorney|lincoln lawyer|juridique)\\b"),
        "pompier" to Regex("\\b(pompier\\w*|firefighter|fireman|firemen|backdraft|fire force|chicago fire|incendie)\\b"),
        "timetravel" to Regex("\\b(time travel\\w*|voyag\\w* dans le temps|voyage temporel|time machine|time loop|boucle temporell\\w*|delorean|paradox\\w*|back to the future|retour vers le futur|terminator|steins;gate|erased|sent back in time|renvoye dans le passe)\\b"),
        "voiture_temps" to Regex("\\b(delorean|back to the future|retour vers le futur|voiture\\w*|car\\b|time machine)\\b"),
        "jeux_survie" to Regex("\\b(squid game|battle royale|hunger games|alice in borderland|liar game|pyramid game|the 8 show|night has come|survival game|death game|jeux? mortels?|jeux? de survie|jeux? d.?enfants?|children.?s games?)\\b"),
        "shonen_cosmique" to Regex("\\b(dragon ball|saiyan|goku|vegeta|saint seiya|zodiaque|yu yu hakusho|hunter x hunter|one punch man|naruto|bleach|sonic x|kamehameha|cosmos|ki\\b|nen\\b|shinigami|super pouvoir\\w*|energy beam|planete)\\b"),
        "anime" to Regex("\\b(anime|animat\\w*|dessin anime|manga|shonen|seinen|ghibli|cartoon|dragon ball|naruto|bleach|one piece|hunter x hunter|cowboy bebop|satoshi kon|initial d|wangan|mf ghost|capeta|overtake|cyber formula|ex[\\s-]?driver|speed racer|redline|igpx|slam dunk|kuroko|tsubasa|blue lock|aoashi|haikyu|ippo|megalo box|shokugeki|food wars|yowamushi)\\b"),
        "pdg" to Regex("\\b(pdg|ceo\\b|chaebol|milliardair\\w*|billionaire|conglomerat\\w*|tycoon|empire familial|patron\\w*|heritier\\w*|heir\\b|executive|corporation|entreprise|boss\\b|hotelier|riche\\w*|wealthy)\\b"),
        "famille" to Regex("\\b(famill\\w*|family|pere|mere|father|mother|frere\\w*|soeur\\w*|brother|sister|fils\\b|fille\\b|son\\b|daughter|dynasti\\w*|parents?|mariage|heritier\\w*|heir)\\b"),
        "heritage" to Regex("\\b(heritag\\w*|heritier\\w*|heir\\b|inheritance|succession|testament|dynasti\\w*|fortune)\\b"),
        "yakuza" to Regex("\\b(yakuza|gokudo|triade?\\w*|mafia japonaise|japanese mob|clan\\b|tokyo|osaka|shinjuku|okinawa|kitano|miike)\\b"),
        "mafia" to Regex("\\b(mafia|mafieux|mob\\b|mobster|gangster|cosa nostra|camorra|parrain|godfather|corleone|cartel|syndicat du crime|crime family|pegre|soprano|peaky blinders|scarface|affranchis|goodfellas|casino|donnie brasco)\\b"),
        "superhero" to Regex("\\b(super[\\s-]?heros?|superhero|batman|joker|gotham|spider[\\s-]?man|marvel|dc comics|avengers|wolverine|logan|x-men|watchmen|daredevil|invincible|the boys|superman|iron man|justicier|vigilante|mutant|superpouvoir|one punch)\\b"),
        "braquage" to Regex("\\b(heist|braquag\\w*|braqueur\\w*|bank rob\\w*|robbery|casse\\b|cambriolag\\w*|voleur\\w*|thief|thieves|ocean.?s|casa de papel|lupin|vault|coffre-fort|inception)\\b"),
        "reve" to Regex("\\b(dream\\w*|reve\\w*|subconscient|subconscious|inception|sommeil|sleep|nightmare|cauchemar|paprika)\\b"),
        "espace" to Regex("\\b(space\\b|espace|spatial\\w*|astronaut\\w*|spaceship|vaisseau|planete?\\w*|planet\\w*|galax\\w*|mars\\b|moon\\b|lune|interstellar|alien|nostromo|cosmos|orbit\\w*)\\b"),
        "prison" to Regex("\\b(prison\\w*|jail|inmate|detenu\\w*|penitentiar\\w*|alcatraz|shawshank|evasion|escape from|cellule|barreau\\w*|carceral)\\b"),
        "horreur" to Regex("\\b(horror|horreur|epouvant\\w*|terror|terreur|ghost|fantome|demon|haunted|hant\\w*|slasher|vampire|zombie|possession|exorcis\\w*|monster|monstre|evil|malefique|cauchemar|nightmare|surnaturel|supernatural)\\b")
    )

    private data class CloudResolvedCandidate(
        val alt: CinephileAlternative,
        val origTitle: String,
        val realOverview: String,
        val fromVault: Boolean,
        val vaultThemes: Set<String> = emptySet(),
        val rank: Int = 20
    )

    private fun titlesStrictlyMatch(candName: String, origTitle: String, titleFr: String): Boolean {
        val cn = normTitle(candName)
        if (cn.length < 2) return false
        val targets = listOf(normTitle(origTitle), normTitle(titleFr)).filter { it.length >= 2 }
        if (targets.isEmpty()) return false
        for (t in targets) {
            if (cn == t) return true
            if (minOf(cn.length, t.length) >= 5 && (cn.startsWith(t) || t.startsWith(cn))) return true
        }
        return false
    }

    private fun passesStrictThemeGate(
        cand: CloudResolvedCandidate,
        subjectConcepts: List<String>,
        wantsAnime: Boolean,
        unmatchedClues: List<String>,
        actors: List<String>
    ): Boolean {
        if (cand.fromVault) {
            if (wantsAnime && "anime" !in cand.vaultThemes) return false
            if (subjectConcepts.isNotEmpty()) {
                val req = if (subjectConcepts.size <= 2) subjectConcepts.size else 2
                if (subjectConcepts.count { it in cand.vaultThemes } < req) return false
            }
            return true
        }
        val blob = foldText(
            "${cand.alt.preview.name} ${cand.origTitle} ${cand.realOverview} ${cand.alt.preview.genres.joinToString(" ")}"
        )
        if (blob.length < 3) return false
        if (wantsAnime) {
            val gLow = foldText(cand.alt.preview.genres.joinToString(" "))
            val isAnim = gLow.contains("animat") || gLow.contains("anime") || themeVerifyPatterns["anime"]?.containsMatchIn(blob) == true
            if (!isAnim) return false
        }
        if (subjectConcepts.isNotEmpty()) {
            val req = if (subjectConcepts.size <= 2) subjectConcepts.size else 2
            val matchedCount = subjectConcepts.count { tag ->
                themeVerifyPatterns[tag]?.containsMatchIn(blob) == true
            }
            if (matchedCount < req) return false
        }
        if (subjectConcepts.isEmpty() && actors.isEmpty() && unmatchedClues.isNotEmpty()) {
            if (unmatchedClues.none { w -> w.length >= 3 && blob.contains(w) }) return false
        }
        return true
    }

    private fun isFollowUpNextQuery(q: String): Boolean {
        val f = foldText(q)
        return f.length < 48 && Regex("^(un autre|une autre|autre|suivant|prochain|encore un|autre proposition|autre chose|pas celui|pas celle|deja vu|change)$").containsMatchIn(f)
    }

    private data class LlmPoolProvider(
        val id: String,
        val url: String,
        val model: String,
        val jsonMode: Boolean = false,
        @Volatile var cooldownUntilMs: Long = 0L
    )

    private val cloudLlmPool = listOf(
        LlmPoolProvider("mistral32", "https://mistral-small-3-2-24b-instruct-2506.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", "Mistral-Small-3.2-24B-Instruct-2506"),
        LlmPoolProvider("llama70b", "https://llama-3-3-70b-instruct.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", "Meta-Llama-3_3-70B-Instruct"),
        LlmPoolProvider("gpt120b", "https://gpt-oss-120b.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", "gpt-oss-120b"),
        LlmPoolProvider("deepseek", "https://oai.endpoints.kepler.ai.cloud.ovh.net/v1/chat/completions", "DeepSeek-V4.1-Flash-1017"),
        LlmPoolProvider("nemotron30b", "https://nemotron3-omni-30b.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", "nemotron3-omni-30b"),
        LlmPoolProvider("gpt20b", "https://gpt-oss-20b.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", "gpt-oss-20b"),
        LlmPoolProvider("gemma4", "https://gemma-4-26b-a4b.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", "gemma-4-26b-a4b"),
        LlmPoolProvider("pollinations", "https://text.pollinations.ai/openai", "openai", jsonMode = true)
    )
    @Volatile private var cloudLlmRrIdx: Int = 0
    private val cloudLlmQueryCache = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, JSONObject>>()

    private fun extractJsonObjectFromText(raw: String): JSONObject? {
        var s = raw.trim()
        if (s.isEmpty()) return null
        s = s.replace(Regex("^```(?:json)?\\s*", RegexOption.IGNORE_CASE), "").replace(Regex("\\s*```$"), "").trim()
        runCatching { return JSONObject(s) }
        val a = s.indexOf('{')
        val b = s.lastIndexOf('}')
        if (a >= 0 && b > a) {
            runCatching { return JSONObject(s.substring(a, b + 1)) }
        }
        return null
    }

    private fun postJsonString(urlStr: String, bodyJson: String, timeoutMs: Int = 15000): Pair<Int, String> = runCatching {
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 5000
            readTimeout = timeoutMs
            doOutput = true
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
            setRequestProperty("User-Agent", "PirateFlix-Android/7.2")
        }
        conn.outputStream.use { it.write(bodyJson.toByteArray(Charsets.UTF_8)) }
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val txt = stream?.bufferedReader()?.readText().orEmpty()
        code to txt
    }.getOrDefault(0 to "")

    private suspend fun callFrontierLlmPool(rawQuery: String, excludedTitles: Set<String>): JSONObject? = withContext(Dispatchers.IO) {
        val cleanQ = rawQuery.trim()
        if (cleanQ.isBlank()) return@withContext null
        val exclList = excludedTitles.take(12).toList()
        val ck = "${foldText(cleanQ)}|${exclList.take(6).joinToString(",")}"
        cloudLlmQueryCache[ck]?.let { (ts, cached) ->
            if (System.currentTimeMillis() - ts < 1_200_000L) return@withContext cached
        }
        val userPrompt = if (exclList.isNotEmpty()) {
            "$cleanQ\n(Ne propose PAS ces titres déjà vus/proposés : ${exclList.joinToString(", ")})"
        } else cleanQ

        suspend fun tryPoolOnce(): JSONObject? {
            val n = cloudLlmPool.size
            val startIdx = cloudLlmRrIdx
            for (step in 0 until n) {
                val idx = (startIdx + step) % n
                val prov = cloudLlmPool[idx]
                if (System.currentTimeMillis() < prov.cooldownUntilMs) continue
                val body = JSONObject().apply {
                    put("model", prov.model)
                    put("temperature", 0.15)
                    put("max_tokens", 1300)
                    if (prov.jsonMode) put("response_format", JSONObject().put("type", "json_object"))
                    put("messages", JSONArray().apply {
                        put(JSONObject().put("role", "system").put("content", CINECHAT_SYSTEM_PROMPT))
                        put(JSONObject().put("role", "user").put("content", userPrompt))
                    })
                }.toString()
                val (code, txt) = postJsonString(prov.url, body, 15000)
                if (code == 401 || code == 402 || code == 429 || code >= 500) {
                    val retrySec = Regex("retry\\s+after\\s+(\\d+)s", RegexOption.IGNORE_CASE).find(txt)?.groupValues?.getOrNull(1)?.toLongOrNull()
                    val waitMs = when {
                        retrySec != null -> (retrySec + 2L) * 1000L
                        code == 429 -> 65_000L
                        else -> 25_000L
                    }
                    prov.cooldownUntilMs = System.currentTimeMillis() + waitMs
                    continue
                }
                if (code in 200..299 && txt.isNotBlank()) {
                    val parsed = runCatching {
                        val msg = JSONObject(txt).optJSONArray("choices")?.optJSONObject(0)?.optJSONObject("message")
                        val content = msg?.optString("content").orEmpty().ifBlank { msg?.optString("reasoning_content").orEmpty() }
                        extractJsonObjectFromText(content)
                    }.getOrNull()
                    val arr = parsed?.optJSONArray("results")
                    if (parsed != null && arr != null && arr.length() > 0) {
                        cloudLlmRrIdx = (idx + 1) % n
                        if (cloudLlmQueryCache.size > 40) cloudLlmQueryCache.clear()
                        cloudLlmQueryCache[ck] = System.currentTimeMillis() to parsed
                        return parsed
                    }
                }
                prov.cooldownUntilMs = System.currentTimeMillis() + 20_000L
            }
            return null
        }

        tryPoolOnce()?.let { return@withContext it }
        val soonestWait = cloudLlmPool.minOfOrNull { (it.cooldownUntilMs - System.currentTimeMillis()).coerceAtLeast(0L) } ?: Long.MAX_VALUE
        if (soonestWait in 1L..46_000L) {
            kotlinx.coroutines.delay(soonestWait + 300L)
            return@withContext tryPoolOnce()
        }
        null
    }

    private suspend fun cloudTranslate(text: String, sl: String, tl: String): String = withContext(Dispatchers.IO) {
        val clean = text.replace(Regex("\\s+"), " ").trim().take(420)
        if (clean.length < 3) return@withContext clean
        runCatching {
            val u = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=$sl&tl=$tl&dt=t&q=${URLEncoder.encode(clean, "UTF-8")}"
            val raw = StremioClient.getString(u) ?: return@runCatching ""
            val arr = JSONArray(raw).optJSONArray(0) ?: return@runCatching ""
            val sb = StringBuilder()
            for (i in 0 until arr.length()) arr.optJSONArray(i)?.optString(0)?.let(sb::append)
            sb.toString().trim()
        }.getOrDefault("")
    }

    private fun looksEnglishText(txt: String): Boolean {
        val low = " ${foldText(txt)} "
        val en = listOf(" is a "," was a "," directed by "," starring "," about a "," who "," with "," their "," from "," the ").count { low.contains(it) }
        val fr = listOf(" est un "," est une "," realise par "," avec "," dans "," pour "," une "," des "," qui "," son ").count { low.contains(it) }
        return en >= 2 && en > fr
    }

    private fun extractCloudYearWindow(qf: String): Triple<Int?, Int?, Int?> {
        Regex("annees?\\s*(50|60|70|80|90)\\s*(?:[-–/]|et|ou|a)\\s*(50|60|70|80|90)").find(qf)?.let { m ->
            val y1 = 1900 + (m.groupValues[1].toIntOrNull() ?: 70)
            val y2 = 1900 + (m.groupValues[2].toIntOrNull() ?: 80)
            return Triple(minOf(y1, y2), maxOf(y1, y2) + 9, null)
        }
        Regex("entre\\s*(19\\d{2}|20\\d{2})\\s*et\\s*(19\\d{2}|20\\d{2})").find(qf)?.let { m ->
            val y1 = m.groupValues[1].toIntOrNull() ?: 2000
            val y2 = m.groupValues[2].toIntOrNull() ?: 2010
            return Triple(minOf(y1, y2), maxOf(y1, y2), (y1 + y2) / 2)
        }
        Regex("annees?\\s*(50|60|70|80|90|2000|2010|2020)").find(qf)?.let { m ->
            val v = m.groupValues[1].toIntOrNull() ?: 80
            val base = if (v < 100) 1900 + v else v
            return Triple(base, base + 9, null)
        }
        Regex("(?:vers|autour de|environ|en|de)\\s*(19\\d{2}|20\\d{2})\\b").find(qf)?.let { m ->
            val ty = m.groupValues[1].toIntOrNull() ?: return@let
            return Triple(ty - 2, ty + 2, ty)
        }
        Regex("\\b(19[3-9]\\d|20[0-2]\\d)\\b").find(qf)?.let { m ->
            val ty = m.groupValues[1].toIntOrNull() ?: return@let
            return Triple(ty - 1, ty + 1, ty)
        }
        return Triple(null, null, null)
    }

    private suspend fun resolveCloudLlmItem(obj: JSONObject, apiKey: String?, rank: Int): CloudResolvedCandidate? {
        val titleFr = obj.optString("title_fr").ifBlank { obj.optString("original_title") }.trim()
        val orig = obj.optString("original_title").ifBlank { titleFr }.trim()
        if (titleFr.isBlank() && orig.isBlank()) return null
        val mtype = if (obj.optString("media_type").equals("tv", ignoreCase = true)) "series" else "movie"
        val targetY = obj.optInt("year", 0)
        val reason = obj.optString("reason").trim()
        val ntFr = normTitle(titleFr)
        val ntOrig = normTitle(orig)
        cloudEncyclopedicVault.firstOrNull { v ->
            (normTitle(v.name) == ntFr || normTitle(v.orig) == ntOrig) && (targetY == 0 || kotlin.math.abs(v.year - targetY) <= 2)
        }?.let { v ->
            val meta = MetaPreview(
                id = v.id, type = v.type, name = titleFr.ifBlank { v.name },
                poster = "https://images.metahub.space/poster/medium/${v.id}/img",
                background = "https://images.metahub.space/background/medium/${v.id}/img",
                description = reason.ifBlank { v.pitch }, releaseInfo = v.year.toString(), imdbRating = v.rating
            )
            return CloudResolvedCandidate(
                alt = CinephileAlternative(meta, v.runtime, reason.ifBlank { v.pitch }),
                origTitle = v.orig,
                realOverview = v.pitch,
                fromVault = true,
                vaultThemes = v.themes,
                rank = rank
            )
        }
        val tryTypes = if (mtype == "series") listOf("series", "movie") else listOf("movie", "series")
        val key = apiKey?.trim().orEmpty()
        if (key.isNotEmpty()) {
            for (tTry in tryTypes) {
                val ep = if (tTry == "series") "tv" else "movie"
                val yrP = if (targetY > 0) "&${if (ep == "tv") "first_air_date_year" else "year"}=$targetY" else ""
                for (qTry in listOf(orig, titleFr).distinct().filter(String::isNotBlank)) {
                    val txt = StremioClient.getString("https://api.themoviedb.org/3/search/$ep?api_key=$key&language=fr-FR&query=${URLEncoder.encode(qTry, "UTF-8")}$yrP")
                    val match = parseTmdbSimple(txt, tTry).firstOrNull { m ->
                        val ry = Regex("\\d{4}").find(m.releaseInfo.orEmpty())?.value?.toIntOrNull() ?: 0
                        val yOk = targetY == 0 || ry == 0 || kotlin.math.abs(ry - targetY) <= 3
                        yOk && titlesStrictlyMatch(m.name, orig, titleFr)
                    }
                    if (match != null) {
                        val realOv = match.description.orEmpty()
                        return CloudResolvedCandidate(
                            alt = CinephileAlternative(match.copy(description = reason.ifBlank { realOv }), 0, reason.ifBlank { realOv }),
                            origTitle = orig,
                            realOverview = realOv,
                            fromVault = false,
                            rank = rank
                        )
                    }
                }
            }
        }
        for (tTry in tryTypes) {
            for (qTry in listOf(orig, titleFr).distinct().filter(String::isNotBlank)) {
                val cm = StremioClient.getString("https://v3-cinemeta.strem.io/catalog/$tTry/top/search=${URLEncoder.encode(qTry, "UTF-8")}.json")
                val metas = if (!cm.isNullOrBlank()) parseCinemetaMetas(cm, tTry).take(10) else emptyList()
                val best = metas.firstOrNull { m ->
                    val ry = Regex("\\d{4}").find(m.releaseInfo.orEmpty())?.value?.toIntOrNull() ?: 0
                    val yOk = targetY == 0 || ry == 0 || kotlin.math.abs(ry - targetY) <= 3
                    yOk && titlesStrictlyMatch(m.name, orig, titleFr)
                }
                if (best != null && best.id.startsWith("tt")) {
                    val realOv = best.description.orEmpty()
                    val merged = best.copy(
                        name = titleFr.ifBlank { best.name },
                        description = reason.ifBlank { realOv }
                    )
                    return CloudResolvedCandidate(
                        alt = CinephileAlternative(merged, 0, reason.ifBlank { realOv }),
                        origTitle = orig,
                        realOverview = realOv,
                        fromVault = false,
                        rank = rank
                    )
                }
            }
        }
        return null
    }

    private suspend fun callCloudDirectCinechatBrain(
        ctx: CinephileQueryContext,
        apiKey: String?,
        excludedIds: Set<String>,
        excludedTitles: Set<String>,
        summary: String,
        isExcl: (String, String, String) -> Boolean
    ): CinephileRecommendationResult? = coroutineScope {
        // TOUJOURS prioriser ctx.topicQuery quand ctx.lastQuery est "Un autre" / "Suivant" !
        val rawQ = (if (isFollowUpNextQuery(ctx.lastQuery)) ctx.topicQuery else ctx.topicQuery.ifBlank { ctx.lastQuery }).trim()
        if (rawQ.isBlank()) return@coroutineScope null
        val qf = foldText(rawQ)

        // 1) Analyse sémantique AVANT tout appel LLM : séparation stricte FORMAT vs SUJET !
        val wantsMovieW = Regex("\\b(film|films|long[- ]metrage)\\b").containsMatchIn(qf)
        val wantsSeriesW = Regex("\\b(serie|series|mini[- ]serie|episodes?|saisons?|dramas?|dessins? animes?|animes?|shonen|animation)\\b").containsMatchIn(qf)
        val mentionsKdrama = Regex("\\b(k[\\s-]?dramas?|drama\\w* coreen\\w*)\\b").containsMatchIn(qf)
        val hybridBoth = (wantsMovieW && mentionsKdrama) || (!wantsMovieW && !wantsSeriesW && !ctx.explicitType)
        val mediaType = when {
            wantsSeriesW && !wantsMovieW -> "series"
            wantsMovieW && !wantsSeriesW && !mentionsKdrama -> "movie"
            mentionsKdrama -> "series"
            else -> ctx.type
        }
        val concepts = cloudConceptRules.filter { (_, pat, _) -> pat.containsMatchIn(qf) }.map { it.first }
        val wantsAnime = "anime" in concepts || Regex("\\b(animation|anime|animes|manga|dessin anime)\\b").containsMatchIn(qf)
        val subjectConcepts = concepts.filter { it in cloudSpecificConcepts }.toMutableList()
        if ("voiture" in subjectConcepts && "timetravel" in subjectConcepts) {
            subjectConcepts.remove("voiture")
            if ("voiture_temps" !in subjectConcepts) subjectConcepts.add("voiture_temps")
        }
        val requiredSubjects = if (subjectConcepts.size <= 2) subjectConcepts.size else 2
        val originLang = when {
            Regex("\\b(k[\\s-]?dramas?|coreen\\w*|coree|chaebols?)\\b").containsMatchIn(qf) -> "ko"
            Regex("\\b(japonais\\w*|japon|animes?|mangas?|yakuzas?|samourais?|ghibli)\\b").containsMatchIn(qf) -> "ja"
            Regex("\\b(francais\\w*|france)\\b").containsMatchIn(qf) -> "fr"
            Regex("\\b(americain\\w*|etats[\\s-]?unis|hollywood|britannique\\w*)\\b").containsMatchIn(qf) -> "en"
            else -> ""
        }
        val (minYr, maxYr, targetYr) = extractCloudYearWindow(qf)
        val actors = cloudEncyclopedicVault.flatMap { it.actors }.distinct().filter { it.length >= 5 && qf.contains(it) }.take(2)
        val formatIgnoreWords = setOf("animation","anime","animes","dessin","dessins","japonais","japonaise","japon","coreen","coreenne","coree","francais","francaise","americain","americaine","serie","series","film","films","drama","dramas","kdrama","manga","mangas","classique","classiques","recent","recente","niche","acteur","actrice","annees","annee","histoire","genre","style","truc","chose","quelque","cherche","voudrais","regarder","propose","trouve")
        val unmatchedFr = ctx.freeKeywords.map { foldText(it) }.filter { w ->
            w.length >= 4 && w !in formatIgnoreWords && actors.none { it.contains(w) } && cloudConceptRules.none { (_, pat, _) -> pat.containsMatchIn(w) }
        }
        val unmatchedEn = if (unmatchedFr.isNotEmpty()) {
            val tr = cloudTranslate(unmatchedFr.joinToString(" "), "fr", "en")
            Regex("[a-z]{3,}").findAll(foldText(tr)).map { it.value }.filter { it !in setOf("the","and","with","about","that","from","movie","film","series","show","story","anime","japanese") }.toList()
        } else emptyList()
        val unmatchedClues = (unmatchedFr + unmatchedEn).distinct()

        fun yearBonus(yr: Int, strongTheme: Boolean): Double {
            if (yr <= 0 || (targetYr == null && minYr == null)) return 0.0
            if (targetYr != null && yr == targetYr) return 135.0
            if (targetYr != null && kotlin.math.abs(yr - targetYr) == 1) return 100.0
            if (minYr != null && maxYr != null && yr in minYr..maxYr) return 85.0
            if (minYr != null && maxYr != null && yr in (minYr - 6)..(maxYr + 6)) return if (strongTheme) 25.0 else -20.0
            if (targetYr != null && kotlin.math.abs(yr - targetYr) <= 6) return if (strongTheme) 35.0 else 10.0
            return if (strongTheme) -25.0 else -95.0
        }

        val scored = mutableListOf<Pair<Double, CinephileAlternative>>()
        var llmInterp = ""
        var llmHitCount = 0

        // A) PRIORITÉ ABSOLUE : POOL MULTI-LLM FRONTIÈRE (8 modèles 24B–120B gratuits, 100 % Cloud 24h/24) !
        if (rawQ.length >= 4) {
            val llmRes = callFrontierLlmPool(rawQ, excludedTitles)
            val arr = llmRes?.optJSONArray("results")
            if (arr != null && arr.length() > 0) {
                llmInterp = llmRes.optString("interpretation").trim()
                val resolved = (0 until minOf(14, arr.length())).mapNotNull { idx ->
                    arr.optJSONObject(idx)?.let { obj -> async { resolveCloudLlmItem(obj, apiKey, idx + 1) } }
                }.mapNotNull { it.await() }
                    .filter { !isExcl(it.alt.preview.id, it.alt.preview.type, it.alt.preview.name) }
                for (cand in resolved) {
                    var sc = 460.0 - minOf(180.0, (cand.rank - 1) * 14.0)
                    if (!hybridBoth) sc += if (cand.alt.preview.type == mediaType) 45.0 else -25.0
                    if (wantsAnime) {
                        val gLow = foldText("${cand.alt.preview.genres.joinToString(" ")} ${cand.alt.pitch}")
                        if (gLow.contains("anim") || gLow.contains("manga") || gLow.contains("shonen")) sc += 30.0
                    }
                    scored.add(sc to cand.alt)
                    llmHitCount++
                }
            }
        }

        // B) Coffre encyclopédique vérifié (uniquement en complément ou si les 8 LLM Cloud sont tous indisponibles)
        if (llmHitCount < 4) {
            for (v in cloudEncyclopedicVault) {
                if (isExcl(v.id, v.type, v.name)) continue
                val actorHits = if (actors.isNotEmpty()) actors.count { a -> v.actors.any { it.contains(a) } || foldText(v.director).contains(a) } else 0
                if (actors.isNotEmpty() && actorHits < actors.size) continue
                val originOk = originLang.isEmpty() || v.lang == originLang
                val allowAsia = originLang == "ko" && "jeux_survie" in subjectConcepts && "jeux_survie" in v.themes
                if (originLang in listOf("ko","ja","fr") && !originOk && !allowAsia) continue
                if (wantsAnime && "anime" !in v.themes) continue
                val ovAll = concepts.count { it in v.themes }
                val ovSpec = subjectConcepts.count { it in v.themes }
                val vBlob = foldText("${v.name} ${v.orig} ${v.pitch}")
                val vWords = vBlob.split(Regex("[^a-z0-9]+")).filter { it.length >= 4 }.toSet()
                val unmHits = unmatchedClues.count { w -> w.length >= 4 && w in vWords }
                if (actors.isEmpty()) {
                    if (subjectConcepts.isNotEmpty() && ovSpec < requiredSubjects) continue
                    if (subjectConcepts.isEmpty() && unmatchedFr.isNotEmpty() && unmHits == 0) continue
                    if (subjectConcepts.isEmpty() && unmatchedFr.isEmpty() && ovAll == 0 && !(originLang.isNotEmpty() && originOk)) continue
                }
                var sc = 110.0 + actorHits * 190.0 + ovSpec * 115.0 + ovAll * 35.0 + unmHits * 120.0 + yearBonus(v.year, ovSpec > 0 || unmHits > 0)
                if (subjectConcepts.isNotEmpty() && ovSpec == subjectConcepts.size) sc += 140.0
                if (originLang.isNotEmpty() && originOk) sc += 65.0
                else if (originLang.isEmpty() && ("kdrama" in v.themes || v.lang in listOf("ko","zh")) && "jeux_survie" !in v.themes) sc -= 75.0
                if (!hybridBoth) sc += if (v.type == mediaType) 45.0 else -35.0
                if (ctx.maxRuntime != null && v.runtime > 0) sc += if (v.runtime <= ctx.maxRuntime) 20.0 else -40.0
                sc += (v.rating.toDoubleOrNull() ?: 7.0) * 3.0
                val meta = MetaPreview(
                    id = v.id, type = v.type, name = v.name,
                    poster = "https://images.metahub.space/poster/medium/${v.id}/img",
                    background = "https://images.metahub.space/background/medium/${v.id}/img",
                    description = v.pitch, releaseInfo = v.year.toString(), imdbRating = v.rating,
                    originalLanguage = v.lang
                )
                scored.add(sc to CinephileAlternative(meta, v.runtime, v.pitch))
            }
        }

        // C) Complément Wikipédia FR Cloud si 0 résultat LLM et < 4 résultats
        if (llmHitCount == 0 && scored.size < 4 && (unmatchedFr.isNotEmpty() || subjectConcepts.isNotEmpty())) {
            val wQuery = buildString {
                if (wantsAnime) append("anime ")
                append((unmatchedFr + subjectConcepts).take(4).joinToString(" "))
            }.trim()
            val wikiItems = if (wQuery.isNotBlank()) searchWikipediaFrImdb(wQuery, mediaType) else emptyList()
            for (w in wikiItems) {
                if (isExcl(w.id, w.type, w.name)) continue
                val descFr = if (!w.description.isNullOrBlank() && looksEnglishText(w.description)) cloudTranslate(w.description, "en", "fr").ifBlank { w.description } else w.description
                val fixed = w.copy(description = descFr)
                val cand = CloudResolvedCandidate(
                    alt = CinephileAlternative(fixed, 0, buildPitch(fixed, 0, ctx)),
                    origTitle = w.name,
                    realOverview = "${w.description.orEmpty()} ${descFr.orEmpty()}",
                    fromVault = false
                )
                if (!passesStrictThemeGate(cand, subjectConcepts, wantsAnime, unmatchedClues, actors)) continue
                scored.add(95.0 to cand.alt)
            }
        }

        if (scored.isEmpty()) return@coroutineScope null
        val sorted = scored.sortedByDescending { it.first }
        val topSc = sorted.first().first
        val minKeep = maxOf(85.0, topSc * 0.45)
        val seenIds = HashSet<String>()
        val seenNt = HashSet<String>()
        val unique = mutableListOf<CinephileAlternative>()
        for ((scVal, alt) in sorted) {
            if (unique.size >= 6 && scVal < minKeep) break
            val nt = normTitle(alt.preview.name)
            if (!seenIds.add(alt.preview.id) || (nt.isNotBlank() && !seenNt.add(nt))) continue
            unique.add(alt)
            if (unique.size >= 20) break
        }
        if (unique.isEmpty()) return@coroutineScope null
        val interp = llmInterp.ifBlank { "Sélection CinéChat Cloud pour « ${rawQ.take(65)} »." }
        CinephileRecommendationResult(unique.first().preview, unique.first().runtimeMinutes, unique.first().pitch, interp, unique.drop(1).take(19))
    }

    suspend fun findRecommendation(
        ctx: CinephileQueryContext,
        apiKey: String?,
        baseUrl: String?,
        excludedIds: Set<String>,
        excludedTitles: Set<String>,
        kidsMode: Boolean
    ): CinephileRecommendationResult? = coroutineScope {
        fun isExcl(id: String, type: String, name: String): Boolean {
            val k = "$type:$id"
            val nt = normTitle(name)
            return excludedIds.contains(k) || excludedIds.contains(id) || (nt.isNotBlank() && excludedTitles.contains(nt))
        }

        val topicLabels = ctx.topics.mapNotNull { k -> topicLibraries.firstOrNull { it.key == k }?.label }
        val summary = buildList {
            add(if (ctx.type == "series") "Série" else "Film")
            if (topicLabels.isNotEmpty()) add(topicLabels.first())
            else ctx.styleKey?.let { add(styleByKey(it).label) }
            ctx.maxRuntime?.let { add("≤ ${formatDuration(it)}") }
            if (ctx.classic) add("Classique") else if (ctx.recent) add("Récent")
            if (ctx.niche) add("De niche")
        }.joinToString(" • ")

        val key = apiKey?.trim()

        // 0) Moteur IA CinéChat 100 % Cloud (ZERO dépendance PC — fonctionne 24h/24)
        if (!kidsMode) {
            val cloudRes = callCloudDirectCinechatBrain(ctx, apiKey, excludedIds, excludedTitles, summary, ::isExcl)
            if (cloudRes != null) {
                val enrichedMain = StremioClient.resolveMetaPreview(baseUrl, cloudRes.preview.type, cloudRes.preview.id, apiKey) ?: cloudRes.preview
                return@coroutineScope cloudRes.copy(preview = enrichedMain)
            }
        }

        // 1) Bibliothèques thématiques universelles (K-Drama PDG/Famille, Yakuza, Mafia, Super-héros, Braquage, Sous-marin, Échecs, etc.)
        if (ctx.topics.isNotEmpty()) {
            val isHybridKdrama = Regex("\\b(k[\\s-]?dramas?)\\b", RegexOption.IGNORE_CASE).containsMatchIn(ctx.lastQuery) &&
                Regex("\\bfilms?\\b", RegexOption.IGNORE_CASE).containsMatchIn(ctx.lastQuery)
            val scored = mutableListOf<Pair<Double, Pair<TopicEntry, String>>>()
            for ((tIdx, tKey) in ctx.topics.withIndex()) {
                val lib = topicLibraries.firstOrNull { it.key == tKey } ?: continue
                for (entry in lib.items) {
                    if (ctx.explicitType && !isHybridKdrama && entry.type != ctx.type) continue
                    if (isExcl(entry.id, entry.type, entry.name)) continue
                    if (ctx.maxRuntime != null && entry.runtime > ctx.maxRuntime) continue
                    if (ctx.classic && entry.year > 2005) continue
                    if (ctx.recent && entry.year < 2015) continue
                    val sc = (if (tIdx == 0) 25.0 else 5.0) + (if (entry.type == ctx.type) 20.0 else if (isHybridKdrama) 16.0 else 5.0) + (entry.rating.toDoubleOrNull() ?: 7.0) * 2.0 + Math.random() * 5.0
                    scored.add(sc to (entry to lib.label))
                }
            }
            if (scored.isNotEmpty()) {
                val sorted = scored.sortedByDescending { it.first }
                val (chosen, label) = sorted.first().second
                fun toMeta(e: TopicEntry, l: String) = MetaPreview(
                    id = e.id, type = e.type, name = e.name,
                    poster = "https://images.metahub.space/poster/medium/${e.id}/img",
                    background = "https://images.metahub.space/background/medium/${e.id}/img",
                    description = e.pitch, releaseInfo = e.year.toString(),
                    imdbRating = e.rating, genres = listOf(l)
                )
                val raw = toMeta(chosen, label)
                val enriched = StremioClient.resolveMetaPreview(baseUrl, raw.type, raw.id, apiKey) ?: raw
                val merged = enriched.copy(
                    description = enriched.description?.takeIf { it.isNotBlank() } ?: chosen.pitch,
                    releaseInfo = enriched.releaseInfo ?: chosen.year.toString(),
                    imdbRating = enriched.imdbRating ?: chosen.rating
                )
                val alts = sorted.drop(1).take(6).map { (_, pair) ->
                    val am = toMeta(pair.first, pair.second)
                    CinephileAlternative(am, pair.first.runtime, buildPitch(am, pair.first.runtime, ctx, pair.first.director, pair.first.pitch))
                }
                return@coroutineScope CinephileRecommendationResult(merged, chosen.runtime, buildPitch(merged, chosen.runtime, ctx, chosen.director, chosen.pitch), summary, alts)
            }
        }

        // 2) Recherche universelle « comme X », « avec/de Personne » ou mots-clés libres (TMDB + Wikipédia FR/Wikidata + Cinemeta)
        val specificCandidates = mutableListOf<MetaPreview>()
        val ep = if (ctx.type == "movie") "movie" else "tv"
        if (!key.isNullOrEmpty() && ctx.referenceTitle.isNotBlank()) {
            val sr = StremioClient.getString("https://api.themoviedb.org/3/search/multi?api_key=$key&language=fr-FR&query=${URLEncoder.encode(ctx.referenceTitle, "UTF-8")}")
            if (!sr.isNullOrBlank()) {
                runCatching {
                    val arr = JSONObject(sr).optJSONArray("results")
                    if (arr != null) {
                        for (i in 0 until arr.length()) {
                            val o = arr.optJSONObject(i) ?: continue
                            val mt = o.optString("media_type")
                            if (mt == "movie" || mt == "tv") {
                                val rec = StremioClient.getString("https://api.themoviedb.org/3/$mt/${o.optInt("id")}/recommendations?api_key=$key&language=fr-FR")
                                specificCandidates.addAll(parseTmdbSimple(rec, if (mt == "tv") "series" else "movie").filter { !isExcl(it.id, it.type, it.name) })
                                break
                            }
                        }
                    }
                }
            }
        }
        if (!key.isNullOrEmpty() && ctx.personName.isNotBlank() && specificCandidates.isEmpty()) {
            val pr = StremioClient.getString("https://api.themoviedb.org/3/search/person?api_key=$key&language=fr-FR&query=${URLEncoder.encode(ctx.personName, "UTF-8")}")
            if (!pr.isNullOrBlank()) {
                runCatching {
                    val pid = JSONObject(pr).optJSONArray("results")?.optJSONObject(0)?.optInt("id", 0) ?: 0
                    if (pid > 0) {
                        val cr = StremioClient.getString("https://api.themoviedb.org/3/person/$pid/combined_credits?api_key=$key&language=fr-FR")
                        if (!cr.isNullOrBlank()) {
                            val root = JSONObject(cr)
                            val works = mutableListOf<Pair<Int, JSONObject>>()
                            root.optJSONArray("crew")?.let { a -> for (i in 0 until a.length()) { val o = a.optJSONObject(i) ?: continue; if (o.optString("job") == "Director") works.add((o.optInt("vote_count", 0) + 500) to o) } }
                            root.optJSONArray("cast")?.let { a -> for (i in 0 until a.length()) { val o = a.optJSONObject(i) ?: continue; works.add(o.optInt("vote_count", 0) to o) } }
                            for ((_, o) in works.sortedByDescending { it.first }.take(20)) {
                                val mt = if (o.optString("media_type") == "tv") "series" else "movie"
                                if (ctx.explicitType && mt != ctx.type) continue
                                val id = o.optInt("id", 0)
                                val title = o.optString(if (mt == "movie") "title" else "name").trim()
                                if (id > 0 && title.isNotBlank() && !isExcl("tmdb:$id", mt, title)) {
                                    specificCandidates.add(MetaPreview(
                                        id = "tmdb:$id", type = mt, name = title,
                                        poster = o.optString("poster_path").takeIf(String::isNotBlank)?.let { "https://image.tmdb.org/t/p/w500$it" },
                                        background = o.optString("backdrop_path").takeIf(String::isNotBlank)?.let { "https://image.tmdb.org/t/p/w1280$it" },
                                        description = o.optString("overview").takeIf(String::isNotBlank),
                                        releaseInfo = o.optString(if (mt == "movie") "release_date" else "first_air_date").take(4).takeIf { it.length == 4 }
                                    ))
                                }
                            }
                        }
                    }
                }
            }
        }
        val freeTerm = ctx.freeKeywords.joinToString(" ").trim()
        val hasSpecificTopic = ctx.topics.isNotEmpty() || ctx.referenceTitle.isNotBlank() || ctx.personName.isNotBlank() || (freeTerm.isNotBlank() && ctx.styleKey == null)
        if (freeTerm.isNotBlank() && specificCandidates.isEmpty()) {
            if (!key.isNullOrEmpty()) {
                val kwRes = StremioClient.getString("https://api.themoviedb.org/3/search/keyword?api_key=$key&query=${URLEncoder.encode(freeTerm, "UTF-8")}")
                val kwIds = runCatching {
                    val a = JSONObject(kwRes ?: "").optJSONArray("results") ?: return@runCatching ""
                    (0 until minOf(3, a.length())).mapNotNull { a.optJSONObject(it)?.optInt("id", 0)?.takeIf { id -> id > 0 } }.joinToString("|")
                }.getOrDefault("")
                if (kwIds.isNotBlank()) {
                    val disc = StremioClient.getString("https://api.themoviedb.org/3/discover/$ep?api_key=$key&language=fr-FR&with_keywords=${URLEncoder.encode(kwIds, "UTF-8")}&sort_by=vote_count.desc&vote_average.gte=6.0")
                    specificCandidates.addAll(parseTmdbSimple(disc, ctx.type).filter { !isExcl(it.id, it.type, it.name) })
                }
            }
            if (specificCandidates.isEmpty()) {
                specificCandidates.addAll(searchWikipediaFrImdb(freeTerm, ctx.type).filter { !isExcl(it.id, it.type, it.name) })
            }
            if (specificCandidates.isEmpty()) {
                val cmS = StremioClient.getString("https://v3-cinemeta.strem.io/catalog/${ctx.type}/top/search=${URLEncoder.encode(freeTerm, "UTF-8")}.json")
                if (!cmS.isNullOrBlank()) specificCandidates.addAll(parseCinemetaMetas(cmS, ctx.type).filter { !isExcl(it.id, it.type, it.name) }.take(10))
            }
        }
        if (specificCandidates.isNotEmpty()) {
            val chosen = specificCandidates.take(6).shuffled().first()
            val enriched = StremioClient.resolveMetaPreview(baseUrl, chosen.type, chosen.id, apiKey) ?: chosen
            return@coroutineScope CinephileRecommendationResult(enriched, 0, buildPitch(enriched, 0, ctx), summary)
        }
        val rawTopicFold = foldText(ctx.topicQuery.ifBlank { ctx.lastQuery })
        val rawHasSpecificConcept = cloudConceptRules.any { (tag, pat, _) -> tag in cloudSpecificConcepts && pat.containsMatchIn(rawTopicFold) }
        if (hasSpecificTopic || rawHasSpecificConcept) {
            return@coroutineScope null
        }

        val vaultMatches = curatedVault.filter { v ->
            v.type == ctx.type &&
                !isExcl(v.id, v.type, v.name) &&
                (ctx.styleKey == null || v.styles.contains(ctx.styleKey)) &&
                (ctx.maxRuntime == null || v.runtime <= ctx.maxRuntime) &&
                (ctx.minRuntime == null || v.runtime >= ctx.minRuntime) &&
                (ctx.decadeStart == null || (v.year in ctx.decadeStart..(ctx.decadeEnd ?: 2099))) &&
                (!ctx.classic || v.year <= 2002) &&
                (!ctx.recent || v.year >= 2015) &&
                (ctx.lang == null || v.lang == ctx.lang)
        }.sortedByDescending { v ->
            (if (ctx.niche && v.niche) 25 else 0) + (if (ctx.classic && v.classic) 20 else 0) + (if (ctx.maxRuntime != null) 15 else 0) + (0..7).random()
        }

        if (vaultMatches.isNotEmpty() && (ctx.niche || ctx.classic || key.isNullOrEmpty())) {
            val chosen = vaultMatches.first()
            val raw = MetaPreview(
                id = chosen.id,
                type = chosen.type,
                name = chosen.name,
                poster = "https://images.metahub.space/poster/medium/${chosen.id}/img",
                background = "https://images.metahub.space/background/medium/${chosen.id}/img",
                description = chosen.pitch,
                releaseInfo = chosen.year.toString(),
                imdbRating = chosen.rating,
                genres = chosen.styles.map { styleByKey(it).label }
            )
            val enriched = StremioClient.resolveMetaPreview(baseUrl, raw.type, raw.id, apiKey) ?: raw
            val merged = enriched.copy(
                description = enriched.description?.takeIf { it.isNotBlank() } ?: chosen.pitch,
                releaseInfo = enriched.releaseInfo ?: chosen.year.toString(),
                imdbRating = enriched.imdbRating ?: chosen.rating
            )
            val pitch = buildPitch(merged, chosen.runtime, ctx, chosen.director, chosen.pitch)
            return@coroutineScope CinephileRecommendationResult(merged, chosen.runtime, pitch, summary)
        }

        val candidates = mutableListOf<MetaPreview>()
        val opt = ctx.styleKey?.let { styleByKey(it) }
        if (!key.isNullOrEmpty()) {
            val ep = if (ctx.type == "movie") "movie" else "tv"
            val dKey = if (ctx.type == "movie") "primary_release_date" else "first_air_date"
            val sb = StringBuilder("https://api.themoviedb.org/3/discover/$ep?api_key=$key&language=fr-FR&include_adult=false")
            sb.append("&sort_by=").append(if (ctx.niche) "vote_average.desc" else "popularity.desc")
            opt?.let {
                val g = if (ctx.type == "movie") it.tmdbMovieGenre else it.tmdbTvGenre
                if (!g.isNullOrBlank()) sb.append("&with_genres=$g")
                if (!it.origLang.isNullOrBlank()) sb.append("&with_original_language=${it.origLang}")
            }
            ctx.lang?.let { sb.append("&with_original_language=$it") }
            ctx.maxRuntime?.let { sb.append("&with_runtime.lte=$it") }
            ctx.minRuntime?.let { sb.append("&with_runtime.gte=$it") }
            if (ctx.decadeStart != null) {
                sb.append("&$dKey.gte=${ctx.decadeStart}-01-01&$dKey.lte=${ctx.decadeEnd ?: (ctx.decadeStart + 9)}-12-31")
            } else if (ctx.classic) {
                sb.append("&$dKey.lte=1999-12-31")
            } else if (ctx.recent) {
                sb.append("&$dKey.gte=2018-01-01")
            }
            if (ctx.niche) sb.append("&vote_average.gte=6.8&vote_count.gte=60&vote_count.lte=2200")
            else sb.append("&vote_average.gte=6.4&vote_count.gte=120")

            val page = (1..6).random()
            var list = parseTmdbSimple(StremioClient.getString("$sb&page=$page"), ctx.type)
            if (list.isEmpty() && page > 1) list = parseTmdbSimple(StremioClient.getString("$sb&page=1"), ctx.type)
            candidates.addAll(list.filter { !isExcl(it.id, it.type, it.name) && (!kidsMode || StremioClient.isAllowedInKidsMode(it)) })
        }

        if (candidates.isEmpty()) {
            val pool = fetchDeepRandomPool(ctx.type, ctx.styleKey ?: "all", apiKey)
            candidates.addAll(pool.filter { m ->
                if (isExcl(m.id, m.type, m.name)) return@filter false
                val yr = Regex("\\d{4}").find(m.releaseInfo ?: "")?.value?.toIntOrNull() ?: 0
                if (ctx.classic && yr > 2002) return@filter false
                if (ctx.recent && yr in 1..2015) return@filter false
                if (ctx.decadeStart != null && yr > 0 && yr !in ctx.decadeStart..(ctx.decadeEnd ?: 2099)) return@filter false
                !kidsMode || StremioClient.isAllowedInKidsMode(m)
            })
        }

        if (candidates.isEmpty() && vaultMatches.isNotEmpty()) {
            val v = vaultMatches.first()
            val raw = MetaPreview(
                id = v.id, type = v.type, name = v.name,
                poster = "https://images.metahub.space/poster/medium/${v.id}/img",
                background = "https://images.metahub.space/background/medium/${v.id}/img",
                description = v.pitch, releaseInfo = v.year.toString(), imdbRating = v.rating,
                genres = v.styles.map { styleByKey(it).label }
            )
            return@coroutineScope CinephileRecommendationResult(raw, v.runtime, buildPitch(raw, v.runtime, ctx, v.director, v.pitch), summary)
        }

        val chosen = candidates.shuffled().firstOrNull() ?: return@coroutineScope null
        val enriched = StremioClient.resolveMetaPreview(baseUrl, chosen.type, chosen.id, apiKey) ?: chosen
        var rt = 0
        if (!key.isNullOrEmpty() && enriched.id.startsWith("tmdb:")) {
            val tid = enriched.id.removePrefix("tmdb:")
            val ep = if (enriched.type == "movie") "movie" else "tv"
            val dTxt = StremioClient.getString("https://api.themoviedb.org/3/$ep/$tid?api_key=$key&language=fr-FR")
            if (!dTxt.isNullOrBlank()) {
                runCatching {
                    val o = JSONObject(dTxt)
                    rt = o.optInt("runtime", 0)
                    if (rt <= 0) rt = o.optJSONArray("episode_run_time")?.optInt(0, 0) ?: 0
                }
            }
        }
        val pitch = buildPitch(enriched, rt, ctx)
        CinephileRecommendationResult(enriched, rt, pitch, summary)
    }

    private fun parseCinemetaMetas(jsonText: String, type: String): List<MetaPreview> = runCatching {
        val arr = JSONObject(jsonText).optJSONArray("metas") ?: return emptyList()
        val out = ArrayList<MetaPreview>(arr.length())
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val id = o.optString("id").trim()
            val name = o.optString("name").trim()
            if (id.isBlank() || name.isBlank()) continue
            val gs = mutableListOf<String>()
            o.optJSONArray("genres")?.let { ga ->
                for (j in 0 until ga.length()) ga.optString(j).takeIf { it.isNotBlank() }?.let { gs.add(it) }
            }
            out.add(
                MetaPreview(
                    id = id,
                    type = type,
                    name = name,
                    poster = o.optString("poster").takeIf { it.startsWith("http") },
                    background = o.optString("background").takeIf { it.startsWith("http") },
                    description = o.optString("description").takeIf { it.isNotBlank() },
                    releaseInfo = o.optString("releaseInfo").takeIf { it.isNotBlank() },
                    imdbRating = o.optString("imdbRating").takeIf { it.isNotBlank() },
                    genres = StremioClient.translateGenres(gs)
                )
            )
        }
        out
    }.getOrDefault(emptyList())

    private fun parseTmdbSimple(jsonText: String?, type: String): List<MetaPreview> {
        if (jsonText.isNullOrBlank()) return emptyList()
        return runCatching {
            val arr = JSONObject(jsonText).optJSONArray("results") ?: return emptyList()
            val out = ArrayList<MetaPreview>(arr.length())
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val id = o.optInt("id", 0)
                if (id <= 0) continue
                val name = o.optString(if (type == "movie") "title" else "name").trim()
                if (name.isBlank()) continue
                val poster = o.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                val bg = o.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                val rel = o.optString(if (type == "movie") "release_date" else "first_air_date").trim()
                val vote = o.optDouble("vote_average", 0.0)
                out.add(
                    MetaPreview(
                        id = "tmdb:$id",
                        type = type,
                        name = name,
                        poster = poster,
                        background = bg,
                        description = o.optString("overview").takeIf { it.isNotBlank() },
                        releaseInfo = rel.take(4).takeIf { it.length == 4 },
                        imdbRating = if (vote > 0) "%.1f".format(vote) else null,
                        originalLanguage = o.optString("original_language").takeIf { it.isNotBlank() }
                    )
                )
            }
            out
        }.getOrDefault(emptyList())
    }
}
