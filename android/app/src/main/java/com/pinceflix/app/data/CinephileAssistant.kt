package com.pinceflix.app.data

import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import org.json.JSONObject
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
    val styleKey: String? = null,
    val maxRuntime: Int? = null,
    val minRuntime: Int? = null,
    val classic: Boolean = false,
    val recent: Boolean = false,
    val niche: Boolean = false,
    val decadeStart: Int? = null,
    val decadeEnd: Int? = null,
    val lang: String? = null,
    val lastQuery: String = ""
)

data class CinephileRecommendationResult(
    val preview: MetaPreview,
    val runtimeMinutes: Int,
    val pitch: String,
    val criteriaSummary: String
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
        RandomStyleOption("music", "Musique", "Music", "10402", "10402", keywords = listOf("musique", "musical", "concert", "chanson", "rock", "jazz"))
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

    fun parseFrenchVoiceQuery(rawText: String, prev: CinephileQueryContext, defaultType: String): CinephileQueryContext {
        val q = foldText(rawText)
        val isFollowUp = Regex("\\b(un autre|une autre|autre chose|pas celui|pas celle|deja vu|suivant|prochain|encore un|autre proposition|change)\\b").containsMatchIn(q) && q.length < 48
        val isRefine = Regex("\\b(plutot|plus court|plus long|plus recent|plus vieux|plus ancien|moins connu|plus niche|en serie|en film|a la place|sinon|un peu plus)\\b").containsMatchIn(q)
        var ctx = if (isFollowUp || isRefine) prev.copy(lastQuery = rawText) else CinephileQueryContext(type = defaultType, lastQuery = rawText)

        if (Regex("\\b(serie|series|mini-serie|mini serie|episodes?|saisons?)\\b").containsMatchIn(q)) ctx = ctx.copy(type = "series")
        else if (Regex("\\b(film|films|long metrage|long-metrage|cinema)\\b").containsMatchIn(q)) ctx = ctx.copy(type = "movie")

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
            } else {
                StremioClient.getString("https://v3-cinemeta.strem.io/catalog/$type/top/genre=$encGenre&skip=$skip1.json")
                    ?.let { parseCinemetaMetas(it, type) } ?: emptyList()
            }
        }
        val d2 = async {
            if (styleKey == "kdrama") emptyList()
            else StremioClient.getString("https://v3-cinemeta.strem.io/catalog/$type/top/genre=$encGenre&skip=$skip2.json")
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
                val gParam = if (styleKey != "all") {
                    if (type == "movie") opt.tmdbMovieGenre else opt.tmdbTvGenre
                } else {
                    val pool = if (type == "movie") listOf("28","12","16","35","80","99","18","14","36","27","9648","10749","878","53","10752","37")
                    else listOf("10759","16","35","80","99","18","9648","10765","10768","37")
                    pool.random()
                }
                val sort = listOf("vote_average.desc", "vote_count.desc", "popularity.desc", "primary_release_date.desc").random()
                val page = (1..35).random()
                val minY = (1965..2022).random()
                val dateParam = if (type == "movie") "primary_release_date.gte=$minY-01-01" else "first_air_date.gte=$minY-01-01"
                val langParam = opt.origLang?.let { "&with_original_language=$it" } ?: ""
                val gQ = gParam?.let { "&with_genres=$it" } ?: ""
                parseTmdbSimple(
                    StremioClient.getString("https://api.themoviedb.org/3/discover/$ep?api_key=$key&language=fr-FR$gQ&sort_by=$sort&vote_count.gte=25&$dateParam$langParam&page=$page"),
                    type
                )
            } else emptyList()
        }

        (d1.await() + d2.await() + d3.await() + d4.await())
            .filter { !it.poster.isNullOrBlank() || !it.background.isNullOrBlank() }
            .shuffled()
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

        val summary = buildList {
            add(if (ctx.type == "series") "Série" else "Film")
            ctx.styleKey?.let { add(styleByKey(it).label) }
            ctx.maxRuntime?.let { add("≤ ${formatDuration(it)}") }
            if (ctx.classic) add("Classique") else if (ctx.recent) add("Récent")
            if (ctx.niche) add("De niche")
        }.joinToString(" • ")

        val key = apiKey?.trim()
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
