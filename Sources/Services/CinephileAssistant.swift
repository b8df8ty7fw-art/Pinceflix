import Foundation
import AVFoundation
#if os(iOS)
import Speech
#endif

struct RandomStyleOption: Identifiable, Hashable {
    var id: String { key }
    let key: String
    let label: String
    let cinemetaGenre: String?
    let tmdbMovieGenre: String?
    let tmdbTvGenre: String?
    let origLang: String?
    let keywords: [String]
}

struct CinephileVaultItem {
    let id: String
    let type: String
    let name: String
    let year: Int
    let runtime: Int
    let styles: [String]
    let rating: String
    let classic: Bool
    let niche: Bool
    let lang: String
    let director: String
    let pitch: String
}

struct CinephileQueryContext {
    var type: String = "movie"
    var explicitType: Bool = false
    var styleKey: String? = nil
    var maxRuntime: Int? = nil
    var minRuntime: Int? = nil
    var classic: Bool = false
    var recent: Bool = false
    var niche: Bool = false
    var decadeStart: Int? = nil
    var decadeEnd: Int? = nil
    var lang: String? = nil
    var topics: [String] = []
    var referenceTitle: String = ""
    var personName: String = ""
    var freeKeywords: [String] = []
    var topicQuery: String = ""
    var lastQuery: String = ""
}

struct CinephileAlternative: Identifiable {
    var id: String { preview.uniqueKey }
    let preview: MetaPreview
    let runtimeMinutes: Int
    let pitch: String
}

struct CinephileRecommendationResult {
    let preview: MetaPreview
    let runtimeMinutes: Int
    let pitch: String
    let criteriaSummary: String
    var alternatives: [CinephileAlternative] = []
}

enum CinephileAssistant {
    static let styles: [RandomStyleOption] = [
        RandomStyleOption(key: "all", label: "Tous les styles", cinemetaGenre: nil, tmdbMovieGenre: nil, tmdbTvGenre: nil, origLang: nil, keywords: []),
        RandomStyleOption(key: "horror", label: "Horreur", cinemetaGenre: "Horror", tmdbMovieGenre: "27", tmdbTvGenre: "9648,10765", origLang: nil, keywords: ["horreur", "epouvante", "peur", "flippant", "terrifiant", "slasher", "gore", "fantome", "demon", "zombie", "giallo", "vampire", "surnaturel"]),
        RandomStyleOption(key: "action", label: "Action", cinemetaGenre: "Action", tmdbMovieGenre: "28", tmdbTvGenre: "10759", origLang: nil, keywords: ["action", "baston", "combat", "explosif", "arts martiaux", "espionnage", "super-heros"]),
        RandomStyleOption(key: "thriller", label: "Thriller / Suspense", cinemetaGenre: "Thriller", tmdbMovieGenre: "53", tmdbTvGenre: "9648", origLang: nil, keywords: ["thriller", "suspense", "angoisse", "tension", "psychologique", "parano", "haletant", "twist"]),
        RandomStyleOption(key: "scifi", label: "Science-Fiction", cinemetaGenre: "Sci-Fi", tmdbMovieGenre: "878", tmdbTvGenre: "10765", origLang: nil, keywords: ["science-fiction", "science fiction", "sf", "espace", "spatial", "futur", "cyberpunk", "dystopie", "alien", "extraterrestre", "robot"]),
        RandomStyleOption(key: "comedy", label: "Comédie", cinemetaGenre: "Comedy", tmdbMovieGenre: "35", tmdbTvGenre: "35", origLang: nil, keywords: ["comedie", "drole", "marrant", "humour", "rire", "rigolo", "satire", "parodie"]),
        RandomStyleOption(key: "drama", label: "Drame", cinemetaGenre: "Drama", tmdbMovieGenre: "18", tmdbTvGenre: "18", origLang: nil, keywords: ["drame", "dramatique", "emouvant", "poignant", "triste", "social", "intime", "auteur"]),
        RandomStyleOption(key: "crime", label: "Policier / Crime", cinemetaGenre: "Crime", tmdbMovieGenre: "80", tmdbTvGenre: "80", origLang: nil, keywords: ["policier", "polar", "crime", "enquete", "mafia", "gangster", "braquage", "detective", "noir", "meurtre"]),
        RandomStyleOption(key: "western", label: "Western", cinemetaGenre: "Western", tmdbMovieGenre: "37", tmdbTvGenre: "37", origLang: nil, keywords: ["western", "cowboy", "cow-boy", "far west", "spaghetti", "sherif"]),
        RandomStyleOption(key: "adventure", label: "Aventure", cinemetaGenre: "Adventure", tmdbMovieGenre: "12", tmdbTvGenre: "10759", origLang: nil, keywords: ["aventure", "expedition", "quete", "tresor", "voyage", "pirate", "exploration"]),
        RandomStyleOption(key: "fantasy", label: "Fantastique", cinemetaGenre: "Fantasy", tmdbMovieGenre: "14", tmdbTvGenre: "10765", origLang: nil, keywords: ["fantastique", "fantasy", "magie", "sorcier", "dragon", "medieval", "conte"]),
        RandomStyleOption(key: "animation", label: "Animation", cinemetaGenre: "Animation", tmdbMovieGenre: "16", tmdbTvGenre: "16", origLang: nil, keywords: ["animation", "dessin anime", "pixar", "stop motion"]),
        RandomStyleOption(key: "anime", label: "Anime japonais", cinemetaGenre: "Animation", tmdbMovieGenre: "16", tmdbTvGenre: "16", origLang: "ja", keywords: ["anime", "manga", "ghibli", "shonen", "seinen", "otaku"]),
        RandomStyleOption(key: "kdrama", label: "K-Drama", cinemetaGenre: "Drama", tmdbMovieGenre: "18", tmdbTvGenre: "18", origLang: "ko", keywords: ["kdrama", "k-drama", "k drama", "coreen", "coreenne", "coree", "drama coreen", "seoul"]),
        RandomStyleOption(key: "romance", label: "Romance", cinemetaGenre: "Romance", tmdbMovieGenre: "10749", tmdbTvGenre: "10749", origLang: nil, keywords: ["romance", "amour", "romantique", "couple", "passion"]),
        RandomStyleOption(key: "war", label: "Guerre", cinemetaGenre: "War", tmdbMovieGenre: "10752", tmdbTvGenre: "10768", origLang: nil, keywords: ["guerre", "militaire", "soldat", "bataille", "vietnam"]),
        RandomStyleOption(key: "history", label: "Histoire", cinemetaGenre: "History", tmdbMovieGenre: "36", tmdbTvGenre: "36", origLang: nil, keywords: ["histoire", "historique", "epoque", "biopic", "antiquite"]),
        RandomStyleOption(key: "documentary", label: "Documentaire", cinemetaGenre: "Documentary", tmdbMovieGenre: "99", tmdbTvGenre: "99", origLang: nil, keywords: ["documentaire", "docu", "reportage"]),
        RandomStyleOption(key: "mystery", label: "Mystère", cinemetaGenre: "Mystery", tmdbMovieGenre: "9648", tmdbTvGenre: "9648", origLang: nil, keywords: ["mystere", "enigme", "secret", "disparition", "etrange"]),
        RandomStyleOption(key: "family", label: "Famille / Jeunesse", cinemetaGenre: "Family", tmdbMovieGenre: "10751", tmdbTvGenre: "10751", origLang: nil, keywords: ["famille", "familial", "enfant", "enfants", "jeunesse"]),
        RandomStyleOption(key: "music", label: "Musique", cinemetaGenre: "Music", tmdbMovieGenre: "10402", tmdbTvGenre: "10402", origLang: nil, keywords: ["musique", "musical", "concert", "chanson", "rock", "jazz"]),
        RandomStyleOption(key: "arabic", label: "🌙 Arabe & Ramadan", cinemetaGenre: "Drama", tmdbMovieGenre: nil, tmdbTvGenre: nil, origLang: "ar", keywords: ["arabe", "arabes", "arabic", "ramadan", "egyptien", "egyptienne", "egypte", "liban", "syrie", "maroc", "tunisie", "algerie", "maghreb", "oriental", "shahid", "mbc"])
    ]

    static func style(for key: String?) -> RandomStyleOption {
        styles.first { $0.key == key } ?? styles[0]
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normTitle(_ s: String) -> String {
        fold(s).replacingOccurrences(of: #"[^a-z0-9]"#, with: "", options: .regularExpression)
    }

    static func formatDuration(_ mins: Int) -> String {
        guard mins > 0 else { return "" }
        if mins < 60 { return "\(mins) min" }
        let h = mins / 60
        let r = mins % 60
        return r > 0 ? String(format: "%dh %02d", h, r) : "\(h)h"
    }

    static func matchesStyle(_ item: MetaPreview, styleKey: String) -> Bool {
        guard styleKey != "all" else { return true }
        let opt = style(for: styleKey)
        let blob = (item.genres ?? []).map { fold($0) }.joined(separator: " ")
        if blob.isEmpty { return true }
        if styleKey == "anime" { return blob.contains("anim") }
        if styleKey == "kdrama" { return blob.contains("kdrama") || blob.contains("coree") || blob.contains("drame") || blob.contains("drama") }
        if styleKey == "arabic" { return blob.contains("arabe") || blob.contains("arabic") || blob.contains("ramadan") || blob.contains("drame") || blob.contains("drama") }
        let fr = fold(opt.label)
        let en = fold(opt.cinemetaGenre ?? "")
        return blob.contains(fr) || (!en.isEmpty && blob.contains(en)) || opt.keywords.prefix(3).contains { blob.contains($0) }
    }

    static let curatedVault: [CinephileVaultItem] = [
        CinephileVaultItem(id: "tt0053459", type: "movie", name: "Les Yeux sans visage", year: 1960, runtime: 88, styles: ["horror", "drama", "mystery"], rating: "7.6", classic: true, niche: true, lang: "fr", director: "Georges Franju", pitch: "Chef-d'œuvre poétique et glaçant du fantastique français : un chirurgien obsédé tente l'impossible pour rendre son visage à sa fille. En moins d'1h30, Franju marie grâce onirique et effroi chirurgical."),
        CinephileVaultItem(id: "tt0082933", type: "movie", name: "Possession", year: 1981, runtime: 124, styles: ["horror", "drama", "thriller"], rating: "7.3", classic: true, niche: true, lang: "fr", director: "Andrzej Żuławski", pitch: "Un vertige viscéral et culte dans un Berlin divisé, porté par une Isabelle Adjani habitée. Une rupture amoureuse bascule peu à peu dans l'étrange le plus magnétique."),
        CinephileVaultItem(id: "tt0055018", type: "movie", name: "Les Innocents", year: 1961, runtime: 100, styles: ["horror", "mystery", "thriller"], rating: "7.8", classic: true, niche: true, lang: "en", director: "Jack Clayton", pitch: "L'un des plus beaux films de maison hantée jamais tournés : un noir et blanc somptueux, une gouvernante gagnée par le doute et une tension psychologique d'une élégance rare, en 1h40."),
        CinephileVaultItem(id: "tt0055830", type: "movie", name: "Le Carnaval des âmes", year: 1962, runtime: 78, styles: ["horror", "mystery"], rating: "7.1", classic: true, niche: true, lang: "en", director: "Herk Harvey", pitch: "Véritable pépite indépendante tournée en 1h18 : après un accident, une jeune organiste est attirée par un pavillon abandonné. Une atmosphère spectrale qui a inspiré David Lynch et George Romero."),
        CinephileVaultItem(id: "tt0076786", type: "movie", name: "Suspiria", year: 1977, runtime: 98, styles: ["horror", "fantasy", "mystery"], rating: "7.3", classic: true, niche: true, lang: "it", director: "Dario Argento", pitch: "Un cauchemar baroque en Technicolor rouge sang dans une académie de danse allemande, porté par la bande-son hypnotique des Goblin. En 1h38, un classique absolu du cinéma de genre."),
        CinephileVaultItem(id: "tt0069995", type: "movie", name: "Ne vous retournez pas", year: 1973, runtime: 110, styles: ["horror", "thriller", "mystery"], rating: "7.1", classic: true, niche: true, lang: "en", director: "Nicolas Roeg", pitch: "Une Venise hivernale et labyrinthique, un montage brillant et une mélancolie qui serre la gorge. Un thriller surnaturel d'une finesse rare qui dure 1h50."),
        CinephileVaultItem(id: "tt0076162", type: "movie", name: "Hausu", year: 1977, runtime: 88, styles: ["horror", "comedy", "fantasy"], rating: "7.2", classic: true, niche: true, lang: "ja", director: "Nobuhiko Ōbayashi", pitch: "OVNI psychédélique japonais de 1h28 totalement inclassable : sept lycéennes rendent visite à une tante dans une demeure où chaque pièce obéit à une logique de rêve fou."),
        CinephileVaultItem(id: "tt0096163", type: "movie", name: "L'Homme qui voulait savoir", year: 1988, runtime: 107, styles: ["thriller", "horror", "mystery"], rating: "7.7", classic: true, niche: true, lang: "fr", director: "George Sluizer", pitch: "Disparition éclair sur une aire d'autoroute et obsession méthodique : Kubrick lui-même disait n'avoir jamais vu de film aussi terrifiant. Froid, précis et inoubliable en 1h47."),
        CinephileVaultItem(id: "tt0099871", type: "movie", name: "L'Échelle de Jacob", year: 1990, runtime: 113, styles: ["horror", "thriller", "mystery", "drama"], rating: "7.4", classic: true, niche: true, lang: "en", director: "Adrian Lyne", pitch: "Hallucinations urbaines, paranoïa et émotion brute dans le New York des années 70 : un classique de l'horreur psychologique qui a directement inspiré Silent Hill, en 1h53."),
        CinephileVaultItem(id: "tt0123948", type: "movie", name: "Cure", year: 1997, runtime: 111, styles: ["horror", "thriller", "crime", "mystery"], rating: "7.5", classic: true, niche: true, lang: "ja", director: "Kiyoshi Kurosawa", pitch: "Un polar hypnotique japonais où des citoyens ordinaires commettent l'impensable sans savoir pourquoi. Minimaliste, obsédant et d'une maîtrise glaciale en 1h51."),
        CinephileVaultItem(id: "tt0235198", type: "movie", name: "Audition", year: 1999, runtime: 115, styles: ["horror", "drama", "mystery", "thriller"], rating: "7.1", classic: true, niche: true, lang: "ja", director: "Takashi Miike", pitch: "Un mélodrame délicat qui glisse insensiblement vers le malaise pur. Une montée en puissance redoutable de précision, en 1h55."),
        CinephileVaultItem(id: "tt0261983", type: "movie", name: "Session 9", year: 2001, runtime: 97, styles: ["horror", "mystery", "thriller"], rating: "6.4", classic: false, niche: true, lang: "en", director: "Brad Anderson", pitch: "Une équipe de désamiantage dans un ancien hôpital psychiatrique abandonné et des bandes audio troublantes : un huis clos nerveux et oppressant de 1h37 sans effets gratuits."),
        CinephileVaultItem(id: "tt0046911", type: "movie", name: "Les Diaboliques", year: 1955, runtime: 117, styles: ["thriller", "crime", "horror", "mystery"], rating: "8.1", classic: true, niche: false, lang: "fr", director: "Henri-Georges Clouzot", pitch: "Deux femmes unies contre un directeur tyrannique dans un pensionnat austère : une mécanique de suspense implacable signée Clouzot, en 1h57."),
        CinephileVaultItem(id: "tt0048424", type: "movie", name: "La Nuit du chasseur", year: 1955, runtime: 92, styles: ["thriller", "crime", "drama"], rating: "8.0", classic: true, niche: true, lang: "en", director: "Charles Laughton", pitch: "L'unique film réalisé par Charles Laughton : un conte expressionniste fascinant avec Robert Mitchum en faux prédicateur, d'une beauté visuelle sidérante en 1h32."),
        CinephileVaultItem(id: "tt0063032", type: "movie", name: "Le Grand Silence", year: 1968, runtime: 105, styles: ["western", "drama", "action"], rating: "7.6", classic: true, niche: true, lang: "it", director: "Sergio Corbucci", pitch: "Un western spaghetti enneigé, crépusculaire et radical avec Jean-Louis Trintignant et Klaus Kinski, sublimé par Ennio Morricone, en 1h45."),
        CinephileVaultItem(id: "tt0067411", type: "movie", name: "John McCabe", year: 1971, runtime: 120, styles: ["western", "drama"], rating: "7.6", classic: true, niche: true, lang: "en", director: "Robert Altman", pitch: "Anti-western mélancolique et hivernal baigné par les chansons de Leonard Cohen : un regard profondément humain sur la naissance d'une ville frontière, en 2h pile."),
        CinephileVaultItem(id: "tt0062229", type: "movie", name: "Le Samouraï", year: 1967, runtime: 105, styles: ["crime", "thriller", "drama"], rating: "8.0", classic: true, niche: false, lang: "fr", director: "Jean-Pierre Melville", pitch: "Alain Delon en tueur méthodique dans un Paris bleu acier : un polar minimaliste d'une élégance légendaire qui a redéfini tout le cinéma criminel moderne, en 1h45."),
        CinephileVaultItem(id: "tt0118929", type: "movie", name: "Dark City", year: 1998, runtime: 100, styles: ["scifi", "mystery", "thriller"], rating: "7.6", classic: true, niche: true, lang: "en", director: "Alex Proyas", pitch: "Un homme se réveille amnésique dans une métropole sans soleil dont l'architecture se transforme à minuit. Un bijou néo-noir de science-fiction de 1h40."),
        CinephileVaultItem(id: "tt2866360", type: "movie", name: "Coherence", year: 2013, runtime: 89, styles: ["scifi", "thriller", "mystery"], rating: "7.2", classic: false, niche: true, lang: "en", director: "James Ward Byrkit", pitch: "Un dîner entre amis le soir du passage d'une comète qui vire au casse-tête vertigineux. Tourné presque sans budget mais brillamment écrit, en 1h29."),
        CinephileVaultItem(id: "tt1182345", type: "movie", name: "Moon", year: 2009, runtime: 97, styles: ["scifi", "drama", "mystery"], rating: "7.8", classic: false, niche: true, lang: "en", director: "Duncan Jones", pitch: "Sam Rockwell seul sur une base lunaire à la fin d'un contrat de trois ans : une science-fiction intime, intelligente et émouvante de 1h37."),
        CinephileVaultItem(id: "tt0156887", type: "movie", name: "Perfect Blue", year: 1997, runtime: 81, styles: ["anime", "animation", "thriller", "horror", "mystery"], rating: "8.0", classic: true, niche: true, lang: "ja", director: "Satoshi Kon", pitch: "Une idole japonaise qui se tourne vers le cinéma voit la frontière entre réalité et fantasme se fissurer. Un thriller animé virtuose de 1h21."),
        CinephileVaultItem(id: "tt0851578", type: "movie", name: "Paprika", year: 2006, runtime: 90, styles: ["anime", "animation", "scifi", "fantasy", "mystery"], rating: "7.7", classic: false, niche: true, lang: "ja", director: "Satoshi Kon", pitch: "Une machine permettant d'entrer dans les rêves est dérobée et fait déborder l'inconscient dans la ville. Un feu d'artifice visuel de 1h30."),
        CinephileVaultItem(id: "tt0110413", type: "movie", name: "Léon", year: 1994, runtime: 110, styles: ["action", "crime", "drama", "thriller"], rating: "8.5", classic: true, niche: false, lang: "fr", director: "Luc Besson", pitch: "Un tueur solitaire et une jeune voisine en quête de protection dans un New York fiévreux : rythme nerveux, émotion et mise en scène redoutable en 1h50."),
        CinephileVaultItem(id: "tt0353969", type: "movie", name: "Memories of Murder", year: 2003, runtime: 131, styles: ["crime", "thriller", "drama", "mystery"], rating: "8.1", classic: false, niche: false, lang: "ko", director: "Bong Joon-ho", pitch: "L'enquête obstinée de deux détectives dans la Corée rurale des années 80 : à la fois tendu, ironique et profondément humain."),
        CinephileVaultItem(id: "tt0118694", type: "movie", name: "In the Mood for Love", year: 2000, runtime: 98, styles: ["romance", "drama"], rating: "8.1", classic: true, niche: true, lang: "zh", director: "Wong Kar-wai", pitch: "Dans le Hong Kong de 1962, deux voisins découvrent la trahison de leurs conjoints et tissent une retenue bouleversante. Un poème visuel et musical de 1h38."),
        CinephileVaultItem(id: "tt0053198", type: "movie", name: "Les Quatre Cents Coups", year: 1959, runtime: 99, styles: ["drama"], rating: "8.1", classic: true, niche: false, lang: "fr", director: "François Truffaut", pitch: "L'échappée libre et tendre d'Antoine Doinel dans le Paris des années 50 : l'acte de naissance de la Nouvelle Vague, vif et intemporel en 1h39."),
        CinephileVaultItem(id: "tt0062136", type: "movie", name: "PlayTime", year: 1967, runtime: 115, styles: ["comedy"], rating: "7.8", classic: true, niche: true, lang: "fr", director: "Jacques Tati", pitch: "Monsieur Hulot égaré dans un Paris ultramoderne en verre et acier : une chorégraphie comique géniale où chaque coin de l'écran cache un gag."),
        CinephileVaultItem(id: "tt0057012", type: "movie", name: "Docteur Folamour", year: 1964, runtime: 95, styles: ["comedy", "war"], rating: "8.3", classic: true, niche: false, lang: "en", director: "Stanley Kubrick", pitch: "Une satire au vitriol de la guerre froide où l'absurdité militaire frôle l'apocalypse, avec un Peter Sellers génial dans trois rôles, en 1h35."),
        CinephileVaultItem(id: "tt0098936", type: "series", name: "Twin Peaks", year: 1990, runtime: 47, styles: ["mystery", "drama", "thriller", "horror"], rating: "8.7", classic: true, niche: false, lang: "en", director: "David Lynch", pitch: "L'agent Dale Cooper enquête dans une petite ville forestière où café noir, secrets feutrés et étrangeté onirique ont révolutionné la télévision moderne."),
        CinephileVaultItem(id: "tt0108906", type: "series", name: "L'Hôpital et ses fantômes", year: 1994, runtime: 60, styles: ["horror", "comedy", "mystery", "drama"], rating: "8.2", classic: true, niche: true, lang: "da", director: "Lars von Trier", pitch: "Dans le plus grand hôpital de Copenhague, la science se heurte à des phénomènes étranges sur un ton à la fois glaçant et délicieusement absurde."),
        CinephileVaultItem(id: "tt7366338", type: "series", name: "Chernobyl", year: 2019, runtime: 60, styles: ["drama", "history", "thriller"], rating: "9.3", classic: false, niche: false, lang: "en", director: "Johan Renck", pitch: "Cinq épisodes d'une intensité stupéfiante qui retracent la catastrophe de 1986 au plus près de ceux qui ont tout risqué pour limiter l'irréparable."),
        CinephileVaultItem(id: "tt5753856", type: "series", name: "Dark", year: 2017, runtime: 55, styles: ["scifi", "mystery", "thriller", "drama"], rating: "8.7", classic: false, niche: false, lang: "de", director: "Baran bo Odar", pitch: "Dans une petite ville allemande bordée par une centrale, la disparition d'un enfant révèle un labyrinthe familial sur plusieurs générations d'une rigueur fascinante."),
        CinephileVaultItem(id: "tt0213338", type: "series", name: "Cowboy Bebop", year: 1998, runtime: 25, styles: ["anime", "animation", "scifi", "action", "western"], rating: "8.9", classic: true, niche: false, lang: "ja", director: "Shin'ichirō Watanabe", pitch: "Chasseurs de primes désabusés, jazz incandescent et mélancolie spatiale : un classique indémodable de l'animation japonaise en 26 épisodes nerveux."),
        CinephileVaultItem(id: "tt0436992", type: "series", name: "Les Contes de la crypte", year: 1989, runtime: 28, styles: ["horror", "comedy", "mystery"], rating: "8.0", classic: true, niche: true, lang: "en", director: "Walter Hill", pitch: "Des histoires d'épouvante courtes, malicieuses et délicieusement rétro de moins de 30 minutes, réalisées par de grands noms du cinéma de genre."),
        CinephileVaultItem(id: "tt0052520", type: "series", name: "La Quatrième Dimension", year: 1959, runtime: 25, styles: ["scifi", "horror", "mystery", "fantasy"], rating: "9.1", classic: true, niche: false, lang: "en", director: "Rod Serling", pitch: "Des récits courts de 25 minutes à la chute inoubliable, entre fantastique, science-fiction et satire humaine : la matrice de toute la fiction étrange moderne."),
        CinephileVaultItem(id: "tt10850932", type: "series", name: "Crash Landing on You", year: 2019, runtime: 70, styles: ["kdrama", "romance", "comedy", "drama"], rating: "8.7", classic: false, niche: false, lang: "ko", director: "Lee Jeong-hyo", pitch: "Une héritière sud-coréenne atterrit en parapente au-delà de la frontière nord-coréenne et croise un officier intègre : l'un des K-Dramas les plus drôles, tendres et addictifs jamais écrits."),
        CinephileVaultItem(id: "tt5994364", type: "series", name: "Goblin", year: 2016, runtime: 75, styles: ["kdrama", "fantasy", "romance", "drama"], rating: "8.6", classic: false, niche: false, lang: "ko", director: "Lee Eung-bok", pitch: "Un général immortel cherche celle qui pourra briser sa malédiction dans un Séoul hivernal magnifique : réalisation cinématographique, humour complice et émotion intense."),
        CinephileVaultItem(id: "tt5332206", type: "series", name: "Signal", year: 2016, runtime: 65, styles: ["kdrama", "crime", "thriller", "mystery", "scifi"], rating: "8.5", classic: false, niche: true, lang: "ko", director: "Kim Won-seok", pitch: "Un talkie-walkie relie un profileur d'aujourd'hui à un inspecteur de 1989 pour résoudre ensemble des affaires oubliées : un thriller coréen d'une maîtrise absolue."),
        CinephileVaultItem(id: "tt6461346", type: "series", name: "Stranger", year: 2017, runtime: 65, styles: ["kdrama", "crime", "thriller", "mystery", "drama"], rating: "8.5", classic: false, niche: true, lang: "ko", director: "Ahn Gil-ho", pitch: "Un procureur dépourvu d'émotions et une inspectrice chaleureuse démontent une corruption tentaculaire : un polar coréen ciselé sans temps mort."),
        CinephileVaultItem(id: "tt7923710", type: "series", name: "My Mister", year: 2018, runtime: 70, styles: ["kdrama", "drama"], rating: "9.1", classic: false, niche: true, lang: "ko", director: "Kim Won-seok", pitch: "Deux âmes cabossées par la vie se soutiennent en silence dans les rues nocturnes de Séoul : un chef-d'œuvre humaniste bouleversant."),
        CinephileVaultItem(id: "tt6611916", type: "series", name: "Kingdom", year: 2019, runtime: 50, styles: ["kdrama", "horror", "action", "history", "thriller"], rating: "8.3", classic: false, niche: false, lang: "ko", director: "Kim Seong-hun", pitch: "Intrigues de cour dans la Corée médiévale Joseon et épidémie foudroyante : visuellement somptueux, tendu et en épisodes nerveux de 50 minutes."),
        CinephileVaultItem(id: "tt11691684", type: "series", name: "Flower of Evil", year: 2020, runtime: 65, styles: ["kdrama", "thriller", "crime", "romance", "mystery"], rating: "8.6", classic: false, niche: true, lang: "ko", director: "Kim Cheol-kyu", pitch: "Une inspectrice enquête sur une vieille affaire de meurtre et découvre que son mari modèle cache un passé trouble : un suspense haletant à chaque épisode.")
    ]

    private static let kdramaSeriesPool: [(String, String, String, String)] = [
        ("tt10919420", "Squid Game", "2021", "8.0"),
        ("tt10850932", "Crash Landing on You", "2019", "8.7"),
        ("tt5994364", "Goblin", "2016", "8.6"),
        ("tt13433812", "Vincenzo", "2021", "8.4"),
        ("tt6611916", "Kingdom", "2019", "8.3"),
        ("tt14169960", "All of Us Are Dead", "2022", "7.5"),
        ("tt21344706", "The Glory", "2022", "8.1"),
        ("tt24640580", "Moving", "2023", "8.4"),
        ("tt11239552", "Itaewon Class", "2020", "8.2"),
        ("tt5332206", "Signal", "2016", "8.5"),
        ("tt6461346", "Stranger", "2017", "8.5"),
        ("tt11691684", "Flower of Evil", "2020", "8.6"),
        ("tt11612120", "Sweet Home", "2020", "7.3"),
        ("tt7923710", "My Mister", "2018", "9.1"),
        ("tt5182866", "Reply 1988", "2015", "9.1"),
        ("tt4925000", "Descendants of the Sun", "2016", "8.2"),
        ("tt10220588", "Hotel Del Luna", "2019", "8.2"),
        ("tt17513352", "Twenty-Five Twenty-One", "2022", "8.6"),
        ("tt20869502", "Extraordinary Attorney Woo", "2022", "8.7"),
        ("tt20859920", "Alchemy of Souls", "2022", "8.7"),
        ("tt20234568", "Weak Hero Class 1", "2022", "8.5"),
        ("tt7094780", "Mr. Sunshine", "2018", "8.7"),
        ("tt13016388", "My Name", "2021", "7.8"),
        ("tt12451520", "It's Okay to Not Be Okay", "2020", "8.6")
    ]

    private static let kdramaMoviesPool: [(String, String, String, String)] = [
        ("tt6751668", "Parasite", "2019", "8.5"),
        ("tt0364569", "Oldboy", "2003", "8.3"),
        ("tt5700672", "Dernier Train pour Busan", "2016", "7.6"),
        ("tt0353969", "Memories of Murder", "2003", "8.1"),
        ("tt4016934", "Mademoiselle", "2016", "8.1"),
        ("tt12477480", "Decision to Leave", "2022", "7.3"),
        ("tt7282468", "Burning", "2018", "7.5"),
        ("tt5215952", "The Strangers (The Wailing)", "2016", "7.4"),
        ("tt1588170", "J'ai rencontré le Diable", "2010", "7.8"),
        ("tt6878038", "A Taxi Driver", "2017", "7.9"),
        ("tt1190539", "The Chaser", "2008", "7.8"),
        ("tt1216496", "Mother", "2009", "7.8"),
        ("tt13238346", "Past Lives", "2023", "7.8"),
        ("tt1527788", "The Man from Nowhere", "2010", "7.7"),
        ("tt0468492", "The Host", "2006", "7.1"),
        ("tt0386064", "Frères de sang", "2004", "8.0")
    ]

    static let arabicSeriesPool: [(String, String, String, String)] = [
        ("tt7008074", "Al Hayba", "2017", "7.4"),
        ("tt1497510", "Bab Al-Hara", "2006", "7.6"),
        ("tt28182734", "Al-Hashashin (The Assassins)", "2024", "8.0"),
        ("tt27196846", "Gaafar El Omda", "2023", "7.5"),
        ("tt12214694", "El Ekhteyar (The Choice)", "2020", "8.3"),
        ("tt5817184", "Grand Hotel", "2016", "8.5"),
        ("tt12411074", "Paranormal (Ma Waraa Al Tabiaa)", "2020", "8.0"),
        ("tt14609510", "AlRawabi School for Girls", "2021", "7.3"),
        ("tt15452432", "Finding Ola", "2022", "7.6"),
        ("tt10655640", "Dollar", "2019", "7.1"),
        ("tt2063241", "Omar", "2012", "9.1"),
        ("tt2364042", "El Kebeer Awy", "2010", "8.3"),
        ("tt3180758", "Al-Zir Salim", "2000", "8.9"),
        ("tt12197074", "El-Nehaya (The End)", "2020", "6.8"),
        ("tt14466246", "Le'bet Newton (Newton's Cradle)", "2021", "7.9"),
        ("tt12198220", "B 100 Wesh", "2020", "8.1"),
        ("tt27219129", "Taht El Wesaya", "2023", "8.1"),
        ("tt27203122", "Kamel El Adad", "2023", "7.7"),
        ("tt14502080", "El Maddah", "2021", "7.4"),
        ("tt1706678", "Choufli Hal", "2005", "8.7"),
        ("tt14474352", "2020", "2021", "7.5"),
        ("tt15255924", "Salon Zahra", "2021", "7.0"),
        ("tt26345258", "Al Thaman", "2023", "7.2"),
        ("tt0439398", "Tash Ma Tash", "1993", "8.2")
    ]

    static let arabicMoviesPool: [(String, String, String, String)] = [
        ("tt8267604", "Capharnaüm", "2018", "8.4"),
        ("tt1255953", "Incendies", "2010", "8.3"),
        ("tt3461252", "The Blue Elephant (Al-Feel Al-Azraq)", "2014", "8.0"),
        ("tt9809300", "The Blue Elephant 2", "2019", "7.9"),
        ("tt0425326", "L'Immeuble Yacoubian", "2006", "7.4"),
        ("tt2258858", "Wadjda", "2012", "7.5"),
        ("tt0825236", "Caramel", "2007", "7.1"),
        ("tt1772424", "Et maintenant, on va où ?", "2011", "7.4"),
        ("tt3170902", "Theeb", "2014", "7.5"),
        ("tt5540188", "Le Caire confidentiel", "2017", "7.0"),
        ("tt15452062", "La Conspiration du Caire", "2022", "7.1"),
        ("tt9052870", "Papicha", "2019", "7.1"),
        ("tt17679584", "Le Bleu du caftan", "2022", "7.7"),
        ("tt10199664", "Adam", "2019", "7.4"),
        ("tt10360862", "L'Homme qui a vendu sa peau", "2020", "7.0"),
        ("tt10715148", "Kira & El Gin", "2022", "7.6"),
        ("tt4851630", "Welad Rizk", "2015", "7.3"),
        ("tt1671453", "Asal Eswed", "2010", "8.1")
    ]

    private struct TopicEntry {
        let id: String
        let type: String
        let name: String
        let year: Int
        let runtime: Int
        let rating: String
        let director: String
        let pitch: String
    }

    private struct TopicLibrary {
        let key: String
        let label: String
        let triggers: [String]
        let items: [TopicEntry]
    }

    private static let topicLibraries: [TopicLibrary] = [
        TopicLibrary(key: "kdrama_ceo_family", label: "K-Drama • PDG & Famille", triggers: ["chaebol", "chaebols", "kdrama", "k-drama", "drama coreen", "film coreen", "serie coreenne"], items: [
            TopicEntry(id: "tt6751668", type: "movie", name: "Parasite", year: 2019, runtime: 132, rating: "8.5", director: "Bong Joon-ho", pitch: "Palme d'Or et Oscar : une famille modeste de Séoul s'infiltre au service d'un riche PDG de la tech et de sa famille dans une villa d'architecte."),
            TopicEntry(id: "tt4016934", type: "movie", name: "Mademoiselle", year: 2016, runtime: 145, rating: "8.1", director: "Park Chan-wook", pitch: "Dans la Corée des années 30, une jeune servante est engagée auprès d'une riche héritière cloîtrée dans un manoir familial pour détourner sa fortune."),
            TopicEntry(id: "tt4768764", type: "movie", name: "Veteran", year: 2015, runtime: 124, rating: "7.0", director: "Ryoo Seung-wan", pitch: "Un inspecteur incorruptible affronte le jeune héritier PDG tout-puissant d'un immense conglomérat familial (chaebol)."),
            TopicEntry(id: "tt14819828", type: "series", name: "Business Proposal", year: 2022, runtime: 60, rating: "8.1", director: "Park Seon-ho", pitch: "Une employée remplace sa riche amie à un rendez-vous arrangé et tombe face au PDG de sa propre entreprise, qui lui propose un faux mariage pour calmer son grand-père !"),
            TopicEntry(id: "tt27668559", type: "series", name: "Queen of Tears", year: 2024, runtime: 78, rating: "8.2", director: "Jang Young-woo", pitch: "L'héritière PDG d'un immense empire familial coréen et son mari avocat affrontent crises familiales, guerre d'héritage et seconde chance amoureuse."),
            TopicEntry(id: "tt8242904", type: "series", name: "What's Wrong with Secretary Kim", year: 2018, runtime: 65, rating: "8.0", director: "Park Joon-hwa", pitch: "Un vice-PDG narcissique d'un grand groupe familial panique quand sa secrétaire démissionne, sur fond de rivalité fraternelle et de secret de famille."),
            TopicEntry(id: "tt26693803", type: "series", name: "King the Land", year: 2023, runtime: 65, rating: "7.9", director: "Im Hyun-wook", pitch: "En pleine lutte d'héritage familiale pour un empire hôtelier, l'héritier PDG froid craque pour l'employée la plus rayonnante de l'hôtel."),
            TopicEntry(id: "tt10850932", type: "series", name: "Crash Landing on You", year: 2019, runtime: 70, rating: "8.7", director: "Lee Jeong-hyo", pitch: "Une PDG héritière prise dans une rivalité familiale pour l'empire de son père échoue en parapente en Corée du Nord face à un officier intègre."),
            TopicEntry(id: "tt18352538", type: "series", name: "Reborn Rich", year: 2022, runtime: 65, rating: "8.1", director: "Jung Dae-yoon", pitch: "Trahi par la dynastie de PDG qu'il servait, un cadre se réincarne dans le corps du plus jeune petit-fils de cette famille pour conquérir le conglomérat."),
            TopicEntry(id: "tt3243098", type: "series", name: "The Heirs", year: 2013, runtime: 60, rating: "7.5", director: "Kang Shin-hyo", pitch: "Le grand classique des héritiers de PDG coréens : guerres de familles milliardaires, mariages arrangés et amour impossible."),
            TopicEntry(id: "tt29569035", type: "series", name: "My Demon", year: 2023, runtime: 65, rating: "7.7", director: "Kim Jang-han", pitch: "Une jeune PDG entourée d'une famille prête à tout pour l'héritage conclut un mariage arrangé avec un démon charismatique."),
            TopicEntry(id: "tt15553956", type: "movie", name: "Love and Leashes", year: 2022, runtime: 118, rating: "6.3", director: "Park Hyun-jin", pitch: "Dans une grande entreprise de Séoul, une employée ambitieuse et son nouveau chef d'équipe concluent un contrat secret plein d'alchimie."),
            TopicEntry(id: "tt14023192", type: "series", name: "Mine", year: 2021, runtime: 65, rating: "7.6", director: "Lee Na-jung", pitch: "Deux femmes fortes mariées aux héritiers d'un puissant conglomérat familial (chaebol) affrontent secrets de manoir et luttes d'héritage."),
            TopicEntry(id: "tt21828868", type: "series", name: "Little Women", year: 2022, runtime: 70, rating: "7.8", director: "Kim Hee-won", pitch: "Trois sœurs d'une famille modeste découvrent une fortune colossale et se retrouvent face à la dynastie la plus riche de Corée.")
        ]),
        TopicLibrary(key: "yakuza", label: "Yakuza", triggers: ["yakuza", "yakusa", "yakuzas", "triade", "triades", "mafia japonaise", "gokudo", "pegre japonaise"], items: [
            TopicEntry(id: "tt1462667", type: "movie", name: "Outrage", year: 2010, runtime: 109, rating: "6.8", director: "Takeshi Kitano", pitch: "Guerre impitoyable de trahisons au sein d'un clan yakuza à Tokyo, orchestrée avec une froideur chirurgicale par Takeshi Kitano."),
            TopicEntry(id: "tt0108188", type: "movie", name: "Sonatine, mélodie mortelle", year: 1993, runtime: 94, rating: "7.5", director: "Takeshi Kitano", pitch: "Un yakuza désabusé envoyé à Okinawa comprend qu'il a été piégé par son propre clan : un joyau culte, mélancolique et fulgurant."),
            TopicEntry(id: "tt0070246", type: "movie", name: "Combat sans code d'honneur", year: 1973, runtime: 99, rating: "7.4", director: "Kinji Fukasaku", pitch: "Le Parrain japonais : l'ascension sanglante des clans yakuzas dans l'Hiroshima d'après-guerre."),
            TopicEntry(id: "tt0119250", type: "movie", name: "Hana-bi", year: 1997, runtime: 103, rating: "7.7", director: "Takeshi Kitano", pitch: "Lion d'Or à Venise : un ex-flic poursuivi par les yakuzas offre un dernier voyage silencieux à son épouse."),
            TopicEntry(id: "tt0096933", type: "movie", name: "Black Rain", year: 1989, runtime: 125, rating: "6.7", director: "Ridley Scott", pitch: "Deux policiers new-yorkais plongés dans les bas-fonds yakuzas d'Osaka sous néons et pluie battante."),
            TopicEntry(id: "tt0296042", type: "movie", name: "Ichi the Killer", year: 2001, runtime: 129, rating: "6.9", director: "Takashi Miike", pitch: "Un chef yakuza disparaît et déclenche un jeu de piste extrême dans les rues de Shinjuku."),
            TopicEntry(id: "tt2887954", type: "series", name: "Tokyo Vice", year: 2022, runtime: 55, rating: "8.1", director: "Michael Mann", pitch: "Un journaliste américain infiltre le milieu secret des yakuzas dans le Tokyo de la fin des années 90."),
            TopicEntry(id: "tt7908628", type: "series", name: "Giri/Haji", year: 2019, runtime: 58, rating: "7.8", director: "Julian Farino", pitch: "Un détective tokyoïte enquête à Londres sur son frère mêlé aux yakuzas.")
        ]),
        TopicLibrary(key: "mafia", label: "Mafia & Gangsters", triggers: ["mafia", "mafieux", "gangster", "gangsters", "parrain", "cosa nostra", "mob", "pegre", "truand", "bandit", "caid"], items: [
            TopicEntry(id: "tt0099685", type: "movie", name: "Les Affranchis", year: 1990, runtime: 146, rating: "8.7", director: "Martin Scorsese", pitch: "L'ascension euphorique puis la chute vertigineuse d'un petit truand au cœur de la mafia new-yorkaise."),
            TopicEntry(id: "tt0068646", type: "movie", name: "Le Parrain", year: 1972, runtime: 175, rating: "9.2", director: "Francis Ford Coppola", pitch: "La fresque absolue sur le pouvoir, la famille et la tragédie d'un héritier rattrapé par l'empire Corleone."),
            TopicEntry(id: "tt0112641", type: "movie", name: "Casino", year: 1995, runtime: 178, rating: "8.2", director: "Martin Scorsese", pitch: "Argent, trahisons et démesure dans le Las Vegas contrôlé par la pègre des années 70."),
            TopicEntry(id: "tt0119008", type: "movie", name: "Donnie Brasco", year: 1997, runtime: 127, rating: "7.7", director: "Mike Newell", pitch: "Un agent du FBI infiltre la mafia si profondément qu'il se lie d'amitié avec le vétéran qui l'a parrainé."),
            TopicEntry(id: "tt0086250", type: "movie", name: "Scarface", year: 1983, runtime: 170, rating: "8.3", director: "Brian De Palma", pitch: "L'ascension furieuse de Tony Montana dans le Miami des années 80 : culte et incandescent."),
            TopicEntry(id: "tt1235166", type: "movie", name: "Un prophète", year: 2009, runtime: 155, rating: "7.8", director: "Jacques Audiard", pitch: "En prison, un jeune homme solitaire apprend les codes du milieu corse et bâtit son propre empire."),
            TopicEntry(id: "tt0141842", type: "series", name: "Les Soprano", year: 1999, runtime: 55, rating: "9.2", director: "David Chase", pitch: "Un parrain du New Jersey jongle entre sa famille criminelle et ses séances de psy."),
            TopicEntry(id: "tt2049116", type: "series", name: "Gomorra", year: 2014, runtime: 50, rating: "8.6", director: "Stefano Sollima", pitch: "Immersion glaçante et ultra-réaliste dans la guerre des clans de la Camorra à Naples."),
            TopicEntry(id: "tt2442560", type: "series", name: "Peaky Blinders", year: 2013, runtime: 58, rating: "8.8", director: "Steven Knight", pitch: "Dans le Birmingham d'après-guerre, Tommy Shelby hisse son gang de rue au sommet.")
        ]),
        TopicLibrary(key: "superhero", label: "Super-héros", triggers: ["super-heros", "super heros", "superheros", "super-hero", "superhero", "marvel", "dc comics", "batman", "spider-man", "spiderman", "avengers", "x-men", "justicier"], items: [
            TopicEntry(id: "tt0468569", type: "movie", name: "The Dark Knight : Le Chevalier noir", year: 2008, runtime: 152, rating: "9.0", director: "Christopher Nolan", pitch: "Un polar monumental où Batman affronte le chaos absolu incarné par un Joker inoubliable."),
            TopicEntry(id: "tt1877830", type: "movie", name: "The Batman", year: 2022, runtime: 176, rating: "7.8", director: "Matt Reeves", pitch: "Un polar noir pluvieux où un jeune Batman enquête sur un tueur à énigmes dans une Gotham crépusculaire."),
            TopicEntry(id: "tt4633694", type: "movie", name: "Spider-Man : New Generation", year: 2018, runtime: 117, rating: "8.4", director: "Bob Persichetti", pitch: "Une révolution visuelle et émotionnelle où Miles Morales découvre le multivers des Spider-Man."),
            TopicEntry(id: "tt3315342", type: "movie", name: "Logan", year: 2017, runtime: 137, rating: "8.1", director: "James Mangold", pitch: "Un western crépusculaire bouleversant où un Wolverine vieillissant escorte une jeune mutante."),
            TopicEntry(id: "tt0409459", type: "movie", name: "Watchmen : Les Gardiens", year: 2009, runtime: 162, rating: "7.6", director: "Zack Snyder", pitch: "Dans une Amérique alternative des années 80, un ancien justicier enquête sur l'assassinat d'un héros."),
            TopicEntry(id: "tt2015381", type: "movie", name: "Les Gardiens de la Galaxie", year: 2014, runtime: 121, rating: "8.0", director: "James Gunn", pitch: "Une bande de hors-la-loi cosmiques improbables portée par un humour irrésistible."),
            TopicEntry(id: "tt1190634", type: "series", name: "The Boys", year: 2019, runtime: 60, rating: "8.7", director: "Eric Kripke", pitch: "Et si les super-héros étaient corrompus et gérés par une multinationale ? Satire mordante et explosive."),
            TopicEntry(id: "tt3322312", type: "series", name: "Daredevil", year: 2015, runtime: 54, rating: "8.6", director: "Drew Goddard", pitch: "Avocat aveugle le jour, justicier implacable la nuit dans Hell's Kitchen."),
            TopicEntry(id: "tt6741278", type: "series", name: "Invincible", year: 2021, runtime: 48, rating: "8.7", director: "Robert Kirkman", pitch: "Un ado hérite des pouvoirs du plus grand héros de la Terre… mais découvre un secret terrifiant."),
            TopicEntry(id: "tt15435876", type: "series", name: "The Penguin", year: 2024, runtime: 58, rating: "8.7", director: "Lauren LeFranc", pitch: "L'ascension impitoyable d'Oz Cobb dans les bas-fonds mafieux de Gotham.")
        ]),
        TopicLibrary(key: "heist", label: "Braquage & Casse", triggers: ["braquage", "casse", "cambriolage", "voleur", "voleurs", "banque", "heist", "arnaque", "escroc"], items: [
            TopicEntry(id: "tt0113277", type: "movie", name: "Heat", year: 1995, runtime: 170, rating: "8.3", director: "Michael Mann", pitch: "Le face-à-face légendaire entre un braqueur méthodique et un inspecteur aussi obsessionnel que lui."),
            TopicEntry(id: "tt0454848", type: "movie", name: "Inside Man : L'Homme de l'intérieur", year: 2006, runtime: 129, rating: "7.6", director: "Spike Lee", pitch: "Un braquage de banque d'une intelligence redoutable qui vire au duel psychologique."),
            TopicEntry(id: "tt0240772", type: "movie", name: "Ocean's Eleven", year: 2001, runtime: 116, rating: "7.7", director: "Steven Soderbergh", pitch: "Onze virtuoses de l'arnaque planifient le casse le plus élégant de l'histoire à Las Vegas."),
            TopicEntry(id: "tt0840361", type: "movie", name: "The Town", year: 2010, runtime: 125, rating: "7.5", director: "Ben Affleck", pitch: "À Boston, un chef de gang de braqueurs tombe amoureux de l'otage de son dernier casse."),
            TopicEntry(id: "tt6468322", type: "series", name: "La Casa de Papel", year: 2017, runtime: 50, rating: "8.2", director: "Álex Pina", pitch: "Un stratège recrute huit spécialistes pour braquer la Fabrique nationale de la monnaie."),
            TopicEntry(id: "tt2531336", type: "series", name: "Lupin", year: 2021, runtime: 48, rating: "7.5", director: "George Kay", pitch: "Inspiré par Arsène Lupin, Assane Diop multiplie les coups de maître élégants dans Paris.")
        ]),
        TopicLibrary(key: "boxing", label: "Boxe & Ring", triggers: ["boxe", "boxeur", "boxeurs", "ring", "poids lourds", "combat de boxe", "mma"], items: [
            TopicEntry(id: "tt0075148", type: "movie", name: "Rocky", year: 1976, runtime: 120, rating: "8.1", director: "John G. Avildsen", pitch: "À Philadelphie, un boxeur inconnu (Sylvester Stallone) obtient sa chance contre le champion du monde poids lourds. Oscar du meilleur film et mythe absolu."),
            TopicEntry(id: "tt0081398", type: "movie", name: "Raging Bull", year: 1980, runtime: 129, rating: "8.1", director: "Martin Scorsese", pitch: "L'ascension et la chute du boxeur Jake LaMotta incarné magistralement par Robert De Niro sous la direction de Martin Scorsese."),
            TopicEntry(id: "tt0089927", type: "movie", name: "Rocky IV", year: 1985, runtime: 91, rating: "6.9", director: "Sylvester Stallone", pitch: "Dans les années 80, Rocky Balboa affronte le colosse soviétique Ivan Drago sur le ring. Un classique survolté."),
            TopicEntry(id: "tt0405159", type: "movie", name: "Million Dollar Baby", year: 2004, runtime: 132, rating: "8.1", director: "Clint Eastwood", pitch: "Un vieux coach de boxe bourru entraîne une serveuse déterminée : quatre Oscars et une émotion immense."),
            TopicEntry(id: "tt3076658", type: "movie", name: "Creed : L'Héritage de Rocky Balboa", year: 2015, runtime: 133, rating: "7.6", director: "Ryan Coogler", pitch: "Le fils d'Apollo Creed demande à Rocky Balboa de devenir son entraîneur pour s'imposer sur le ring."),
            TopicEntry(id: "tt1291584", type: "movie", name: "Warrior", year: 2011, runtime: 140, rating: "8.1", director: "Gavin O'Connor", pitch: "Deux frères brisés se retrouvent dans le même tournoi de MMA : intense et émouvant."),
            TopicEntry(id: "tt0964517", type: "movie", name: "Fighter", year: 2010, runtime: 116, rating: "7.8", director: "David O. Russell", pitch: "L'ascension du boxeur Micky Ward (Mark Wahlberg) entraîné par son demi-frère brillant mais tourmenté (Christian Bale).")
        ]),
        TopicLibrary(key: "samurai", label: "Samouraï & Arts martiaux", triggers: ["samourai", "samourais", "sabre", "katana", "ninja", "ronin", "shogun", "arts martiaux", "kung fu", "kung-fu", "karate"], items: [
            TopicEntry(id: "tt0047478", type: "movie", name: "Les Sept Samouraïs", year: 1954, runtime: 207, rating: "8.6", director: "Akira Kurosawa", pitch: "Sept guerriers sans maître défendent un village paysan : le monument absolu du cinéma d'aventure."),
            TopicEntry(id: "tt0056058", type: "movie", name: "Harakiri", year: 1962, runtime: 133, rating: "8.6", director: "Masaki Kobayashi", pitch: "Un samouraï déchu demande à accomplir le rituel dans la cour d'un clan et dévoile un récit glaçant."),
            TopicEntry(id: "tt1436045", type: "movie", name: "13 Assassins", year: 2010, runtime: 141, rating: "7.5", director: "Takashi Miike", pitch: "Treize samouraïs préparent une embuscade héroïque contre un seigneur sadique."),
            TopicEntry(id: "tt1899353", type: "movie", name: "The Raid", year: 2011, runtime: 101, rating: "7.6", director: "Gareth Evans", pitch: "Une unité d'élite piégée dans une tour de Jakarta : le sommet mondial de la chorégraphie martiale."),
            TopicEntry(id: "tt1220719", type: "movie", name: "Ip Man", year: 2008, runtime: 106, rating: "8.0", director: "Wilson Yip", pitch: "La légende du maître de Wing Chun qui forma Bruce Lee."),
            TopicEntry(id: "tt1291584", type: "movie", name: "Warrior", year: 2011, runtime: 140, rating: "8.1", director: "Gavin O'Connor", pitch: "Deux frères brisés se retrouvent dans le même tournoi de MMA : intense et émouvant."),
            TopicEntry(id: "tt2788316", type: "series", name: "Shōgun", year: 2024, runtime: 60, rating: "8.6", director: "Rachel Kondo", pitch: "Dans le Japon féodal de 1600, jeux politiques impitoyables et honneur samouraï.")
        ]),
        TopicLibrary(key: "timetravel", label: "Voyage dans le temps", triggers: ["voyage dans le temps", "voyage temporel", "boucle temporelle", "remonter le temps", "paradoxe"], items: [
            TopicEntry(id: "tt0088763", type: "movie", name: "Retour vers le futur", year: 1985, runtime: 116, rating: "8.5", director: "Robert Zemeckis", pitch: "Un scénario d'horlogerie parfait où Marty McFly doit sauver sa propre existence en 1955."),
            TopicEntry(id: "tt0114746", type: "movie", name: "L'Armée des douze singes", year: 1995, runtime: 129, rating: "8.0", director: "Terry Gilliam", pitch: "Un prisonnier du futur est renvoyé dans le passé pour retrouver l'origine d'un virus dévastateur."),
            TopicEntry(id: "tt1276104", type: "movie", name: "Looper", year: 2012, runtime: 119, rating: "7.4", director: "Rian Johnson", pitch: "Un tueur à gages exécute des cibles envoyées du futur… jusqu'au jour où sa cible est lui-même."),
            TopicEntry(id: "tt2397535", type: "movie", name: "Predestination", year: 2014, runtime: 97, rating: "7.4", director: "Peter & Michael Spierig", pitch: "Un agent temporel traque un poseur de bombe dans un paradoxe vertigineux."),
            TopicEntry(id: "tt5753856", type: "series", name: "Dark", year: 2017, runtime: 55, rating: "8.7", director: "Baran bo Odar", pitch: "La disparition d'enfants révèle un labyrinthe temporel reliant quatre familles.")
        ]),
        TopicLibrary(key: "prison", label: "Prison & Évasion", triggers: ["prison", "evasion", "evader", "carceral", "alcatraz", "detenu"], items: [
            TopicEntry(id: "tt0111161", type: "movie", name: "Les Évadés", year: 1994, runtime: 142, rating: "9.3", director: "Frank Darabont", pitch: "Un banquier condamné à tort tisse une amitié lumineuse derrière les barreaux."),
            TopicEntry(id: "tt0054407", type: "movie", name: "Le Trou", year: 1960, runtime: 131, rating: "8.5", director: "Jacques Becker", pitch: "Quatre détenus creusent leur liberté à la Santé : chef-d'œuvre français d'un suspense insoutenable."),
            TopicEntry(id: "tt0079116", type: "movie", name: "L'Évadé d'Alcatraz", year: 1979, runtime: 112, rating: "7.6", director: "Don Siegel", pitch: "Clint Eastwood prépare minutieusement l'évasion impossible de la forteresse d'Alcatraz."),
            TopicEntry(id: "tt0455275", type: "series", name: "Prison Break", year: 2005, runtime: 44, rating: "8.3", director: "Paul Scheuring", pitch: "Un ingénieur se fait tatouer les plans de la prison pour faire évader son frère.")
        ]),
        TopicLibrary(key: "submarine", label: "Sous-marin", triggers: ["sous-marin", "sous marin", "sous-marins", "torpille", "sonar"], items: [
            TopicEntry(id: "tt0082096", type: "movie", name: "Das Boot (Le Bateau)", year: 1981, runtime: 149, rating: "8.4", director: "Wolfgang Petersen", pitch: "Huis clos suffocant dans les entrailles d'un sous-marin pendant la bataille de l'Atlantique."),
            TopicEntry(id: "tt0099810", type: "movie", name: "À la poursuite d'Octobre rouge", year: 1990, runtime: 135, rating: "7.5", director: "John McTiernan", pitch: "Duel stratégique haletant autour d'un sous-marin soviétique furtif."),
            TopicEntry(id: "tt7458762", type: "movie", name: "Le Chant du loup", year: 2019, runtime: 115, rating: "6.9", director: "Antonin Baudry", pitch: "Un analyste à l'oreille d'or tente d'éviter le pire à bord d'un sous-marin nucléaire français."),
            TopicEntry(id: "tt11846996", type: "series", name: "Vigil", year: 2021, runtime: 58, rating: "7.4", director: "Tom Edge", pitch: "Une policière enquête sur un meurtre à bord d'un sous-marin nucléaire en plongée.")
        ]),
        TopicLibrary(key: "shark", label: "Requins", triggers: ["requin", "requins", "dents de la mer", "shark"], items: [
            TopicEntry(id: "tt0073195", type: "movie", name: "Les Dents de la mer", year: 1975, runtime: 124, rating: "8.1", director: "Steven Spielberg", pitch: "Le maître-étalon du suspense marin : trois hommes partent traquer un grand requin blanc."),
            TopicEntry(id: "tt4052882", type: "movie", name: "Instinct de survie", year: 2016, runtime: 86, rating: "6.3", director: "Jaume Collet-Serra", pitch: "Une surfeuse blessée coincée sur un rocher à 200 mètres du rivage face à un prédateur tenace."),
            TopicEntry(id: "tt0149261", type: "movie", name: "Peur bleue", year: 1999, runtime: 105, rating: "5.9", director: "Renny Harlin", pitch: "Une station marine isolée envahie par des requins génétiquement modifiés.")
        ]),
        TopicLibrary(key: "pirate", label: "Pirates & Corsaires", triggers: ["pirate", "pirates", "corsaire", "galion", "flibustier"], items: [
            TopicEntry(id: "tt0325980", type: "movie", name: "Pirates des Caraïbes", year: 2003, runtime: 143, rating: "8.1", director: "Gore Verbinski", pitch: "Aventure virevoltante, humour et frissons fantastiques menés par Jack Sparrow."),
            TopicEntry(id: "tt0311113", type: "movie", name: "Master and Commander", year: 2003, runtime: 138, rating: "7.5", director: "Peter Weir", pitch: "Traque navale épique d'un corsaire fantôme au large du cap Horn."),
            TopicEntry(id: "tt2375692", type: "series", name: "Black Sails", year: 2014, runtime: 56, rating: "8.2", director: "Jonathan E. Steinberg", pitch: "Préquelle adulte et grandiose de L'Île au trésor autour du capitaine Flint.")
        ]),
        TopicLibrary(key: "space", label: "Espace & Cosmos", triggers: ["espace", "spatial", "astronaute", "vaisseau", "planete", "galaxie", "mars", "alien", "extraterrestre"], items: [
            TopicEntry(id: "tt0816692", type: "movie", name: "Interstellar", year: 2014, runtime: 169, rating: "8.7", director: "Christopher Nolan", pitch: "Une odyssée spatiale bouleversante à travers un trou de ver pour sauver l'humanité."),
            TopicEntry(id: "tt0078748", type: "movie", name: "Alien, le huitième passager", year: 1979, runtime: 117, rating: "8.5", director: "Ridley Scott", pitch: "Huis clos spatial et terreur organique absolue à bord du Nostromo."),
            TopicEntry(id: "tt3659388", type: "movie", name: "Seul sur Mars", year: 2015, runtime: 144, rating: "8.0", director: "Ridley Scott", pitch: "Laissé pour mort sur Mars, un botaniste improvise sa survie avec ingéniosité et humour."),
            TopicEntry(id: "tt2543164", type: "movie", name: "Premier Contact", year: 2016, runtime: 116, rating: "7.9", director: "Denis Villeneuve", pitch: "Une linguiste tente de déchiffrer la langue de vaisseaux venus d'ailleurs."),
            TopicEntry(id: "tt3230854", type: "series", name: "The Expanse", year: 2015, runtime: 48, rating: "8.5", director: "Mark Fergus", pitch: "La référence absolue de la science-fiction spatiale réaliste.")
        ]),
        TopicLibrary(key: "zombie", label: "Zombies & Post-apo", triggers: ["zombie", "zombies", "mort-vivant", "apocalypse", "post-apo", "post apo", "epidemie", "virus"], items: [
            TopicEntry(id: "tt5700672", type: "movie", name: "Dernier train pour Busan", year: 2016, runtime: 118, rating: "7.6", director: "Yeon Sang-ho", pitch: "Un train à grande vitesse envahi par une épidémie foudroyante : haletant et bouleversant."),
            TopicEntry(id: "tt0289043", type: "movie", name: "28 jours plus tard", year: 2002, runtime: 113, rating: "7.5", director: "Danny Boyle", pitch: "Un homme se réveille dans un Londres désert ravagé par un virus de fureur."),
            TopicEntry(id: "tt1392190", type: "movie", name: "Mad Max : Fury Road", year: 2015, runtime: 120, rating: "8.1", director: "George Miller", pitch: "Une poursuite furieuse dans un désert post-apocalyptique : un opéra d'action pur."),
            TopicEntry(id: "tt3581920", type: "series", name: "The Last of Us", year: 2023, runtime: 58, rating: "8.7", director: "Craig Mazin", pitch: "Un survivant endurci traverse une Amérique dévastée pour escorter une adolescente.")
        ]),
        TopicLibrary(key: "spy", label: "Espionnage", triggers: ["espion", "espions", "espionnage", "agent secret", "cia", "dgse", "mi6", "james bond", "infiltration"], items: [
            TopicEntry(id: "tt0258463", type: "movie", name: "La Mémoire dans la peau", year: 2002, runtime: 119, rating: "7.9", director: "Doug Liman", pitch: "Un homme amnésique repêché en mer découvre ses réflexes d'agent d'élite."),
            TopicEntry(id: "tt0381061", type: "movie", name: "Casino Royale", year: 2006, runtime: 144, rating: "8.0", director: "Martin Campbell", pitch: "La première mission de 007 : nerveuse, élégante et portée par un duel de poker mémorable."),
            TopicEntry(id: "tt0405094", type: "movie", name: "La Vie des autres", year: 2006, runtime: 137, rating: "8.4", director: "Florian Henckel von Donnersmarck", pitch: "À Berlin-Est, un agent de la Stasi chargé d'écouter un couple d'artistes bascule."),
            TopicEntry(id: "tt4063800", type: "series", name: "Le Bureau des légendes", year: 2015, runtime: 52, rating: "8.7", director: "Éric Rochant", pitch: "Le sommet mondial de la série d'espionnage réaliste au cœur de la DGSE."),
            TopicEntry(id: "tt5875444", type: "series", name: "Slow Horses", year: 2022, runtime: 48, rating: "8.3", director: "Will Smith", pitch: "Des espions britanniques mis au placard mènent malgré eux des enquêtes explosives.")
        ]),
        TopicLibrary(key: "racing", label: "Sport & Course Auto", triggers: ["formule 1", "f1", "course auto", "voiture", "racing", "sport", "football", "foot", "basket"], items: [
            TopicEntry(id: "tt1979320", type: "movie", name: "Rush", year: 2013, runtime: 123, rating: "8.1", director: "Ron Howard", pitch: "La rivalité électrisante entre Niki Lauda et James Hunt en Formule 1."),
            TopicEntry(id: "tt1950186", type: "movie", name: "Le Mans 66", year: 2019, runtime: 152, rating: "8.1", director: "James Mangold", pitch: "Un ingénieur visionnaire et un pilote rebelle défient Ferrari aux 24 Heures du Mans."),
            TopicEntry(id: "tt10986410", type: "series", name: "Ted Lasso", year: 2020, runtime: 35, rating: "8.8", director: "Bill Lawrence", pitch: "Un coach américain au cœur d'or reprend un club de football anglais.")
        ]),
        TopicLibrary(key: "investigation", label: "Enquête & Serial Killer", triggers: ["serial killer", "tueur en serie", "enquete", "detective", "inspecteur", "meurtre", "polar", "fbi"], items: [
            TopicEntry(id: "tt0114369", type: "movie", name: "Seven", year: 1995, runtime: 127, rating: "8.6", director: "David Fincher", pitch: "Deux détectives traquent un tueur méthodique inspiré par les sept péchés capitaux."),
            TopicEntry(id: "tt0443706", type: "movie", name: "Zodiac", year: 2007, runtime: 157, rating: "7.7", director: "David Fincher", pitch: "La traque obsessionnelle d'un tueur insaisissable dans le San Francisco des années 70."),
            TopicEntry(id: "tt1392214", type: "movie", name: "Prisoners", year: 2013, runtime: 153, rating: "8.2", director: "Denis Villeneuve", pitch: "Après la disparition de deux fillettes, un père désespéré et un détective mènent l'enquête."),
            TopicEntry(id: "tt8946378", type: "movie", name: "À couteaux tirés", year: 2019, runtime: 130, rating: "7.9", director: "Rian Johnson", pitch: "Un détective excentrique démêle les secrets d'une famille après la mort de son patriarche."),
            TopicEntry(id: "tt2356777", type: "series", name: "True Detective", year: 2014, runtime: 58, rating: "8.9", director: "Nic Pizzolatto", pitch: "Deux détectives hantés revisitent sur dix-sept ans une enquête occulte en Louisiane."),
            TopicEntry(id: "tt5290382", type: "series", name: "Mindhunter", year: 2017, runtime: 54, rating: "8.6", director: "Joe Penhall", pitch: "Deux agents du FBI inventent le profilage criminel en interviewant des tueurs.")
        ]),
        TopicLibrary(key: "chess", label: "Échecs & Génie", triggers: ["echecs", "echec", "chess", "mathematiques", "genie", "hacker", "hackers", "informatique"], items: [
            TopicEntry(id: "tt1596345", type: "movie", name: "Le Prodige", year: 2014, runtime: 115, rating: "7.0", director: "Edward Zwick", pitch: "Le duel mythique de Bobby Fischer contre le champion soviétique en pleine guerre froide."),
            TopicEntry(id: "tt0108065", type: "movie", name: "À la recherche de Bobby Fischer", year: 1993, runtime: 109, rating: "7.4", director: "Steven Zaillian", pitch: "Un jeune garçon doté d'un don stupéfiant pour les échecs découvre la pression du haut niveau."),
            TopicEntry(id: "tt2084970", type: "movie", name: "Imitation Game", year: 2014, runtime: 114, rating: "8.0", director: "Morten Tyldum", pitch: "Alan Turing et son équipe tentent de casser le code secret Enigma."),
            TopicEntry(id: "tt10048342", type: "series", name: "Le Jeu de la dame", year: 2020, runtime: 56, rating: "8.5", director: "Scott Frank", pitch: "L'ascension fulgurante d'une orpheline prodige des échecs dans les années 60."),
            TopicEntry(id: "tt4158110", type: "series", name: "Mr. Robot", year: 2015, runtime: 48, rating: "8.5", director: "Sam Esmail", pitch: "Un ingénieur en cybersécurité solitaire est recruté par un collectif de hackers.")
        ]),
        TopicLibrary(key: "cooking", label: "Cuisine & Gastronomie", triggers: ["cuisine", "cuisinier", "chef", "restaurant", "gastronomie"], items: [
            TopicEntry(id: "tt2883512", type: "movie", name: "Chef", year: 2014, runtime: 114, rating: "7.3", director: "Jon Favreau", pitch: "Un grand chef plaque tout pour sillonner l'Amérique en food truck avec son fils."),
            TopicEntry(id: "tt9764362", type: "movie", name: "Le Menu", year: 2022, runtime: 107, rating: "7.2", director: "Mark Mylod", pitch: "Un dîner gastronomique sur une île isolée qui réserve des plats très inattendus."),
            TopicEntry(id: "tt14452776", type: "series", name: "The Bear", year: 2022, runtime: 35, rating: "8.6", director: "Christopher Storer", pitch: "Un prodige de la haute gastronomie reprend la sandwicherie familiale à Chicago.")
        ]),
        TopicLibrary(key: "cartel", label: "Cartel & Narcos", triggers: ["cartel", "cartels", "narco", "narcos", "drogue", "colombie", "mexique", "trafic"], items: [
            TopicEntry(id: "tt3397884", type: "movie", name: "Sicario", year: 2015, runtime: 121, rating: "7.7", director: "Denis Villeneuve", pitch: "Une agente du FBI découvre la brutalité grise de la guerre secrète contre les cartels."),
            TopicEntry(id: "tt2707408", type: "series", name: "Narcos", year: 2015, runtime: 50, rating: "8.8", director: "Chris Brancato", pitch: "La traque haletante de Pablo Escobar et du cartel de Medellín par la DEA."),
            TopicEntry(id: "tt0903747", type: "series", name: "Breaking Bad", year: 2008, runtime: 48, rating: "9.5", director: "Vince Gilligan", pitch: "La métamorphose vertigineuse d'un professeur de chimie en baron du Nouveau-Mexique."),
            TopicEntry(id: "tt5071412", type: "series", name: "Ozark", year: 2017, runtime: 58, rating: "8.5", director: "Bill Dubuque", pitch: "Un conseiller financier déplace sa famille pour blanchir l'argent d'un cartel.")
        ]),
        TopicLibrary(key: "mindbend", label: "Twist & Psychologique", triggers: ["twist", "retournement", "retourne le cerveau", "mindfuck", "psychologique", "paranoia"], items: [
            TopicEntry(id: "tt1130884", type: "movie", name: "Shutter Island", year: 2010, runtime: 138, rating: "8.2", director: "Martin Scorsese", pitch: "Un marshal enquête dans un hôpital psychiatrique insulaire où rien n'est ce qu'il paraît."),
            TopicEntry(id: "tt0482571", type: "movie", name: "Le Prestige", year: 2006, runtime: 130, rating: "8.5", director: "Christopher Nolan", pitch: "Deux magiciens rivaux du Londres victorien basculent dans l'obsession pour créer l'illusion ultime."),
            TopicEntry(id: "tt0209144", type: "movie", name: "Memento", year: 2000, runtime: 113, rating: "8.4", director: "Christopher Nolan", pitch: "Un homme atteint d'amnésie immédiate traque un meurtrier grâce à ses Polaroïds."),
            TopicEntry(id: "tt4857264", type: "movie", name: "L'Accusé (Contratiempo)", year: 2016, runtime: 106, rating: "8.0", director: "Oriol Paulo", pitch: "Un entrepreneur prépare sa défense avec une avocate : chaque détail renverse le précédent.")
        ]),
        TopicLibrary(key: "medieval", label: "Médiéval & Vikings", triggers: ["medieval", "moyen age", "chevalier", "viking", "vikings", "gladiateur", "rome", "peplum"], items: [
            TopicEntry(id: "tt0172495", type: "movie", name: "Gladiator", year: 2000, runtime: 155, rating: "8.5", director: "Ridley Scott", pitch: "Un général romain trahi devient gladiateur pour affronter l'empereur."),
            TopicEntry(id: "tt11138512", type: "movie", name: "The Northman", year: 2022, runtime: 137, rating: "7.0", director: "Robert Eggers", pitch: "Une fresque viking viscérale portée par une quête de vengeance implacable."),
            TopicEntry(id: "tt2306299", type: "series", name: "Vikings", year: 2013, runtime: 45, rating: "8.5", director: "Michael Hirst", pitch: "L'épopée légendaire de Ragnar Lothbrok, explorateur et guerrier intrépide.")
        ]),
        TopicLibrary(key: "cyberpunk", label: "Cyberpunk & IA", triggers: ["cyberpunk", "intelligence artificielle", "robot", "robots", "androide", "dystopie", "matrice"], items: [
            TopicEntry(id: "tt0083658", type: "movie", name: "Blade Runner", year: 1982, runtime: 117, rating: "8.1", director: "Ridley Scott", pitch: "Dans un Los Angeles pluvieux et néon, un détective traque des androïdes."),
            TopicEntry(id: "tt1856101", type: "movie", name: "Blade Runner 2049", year: 2017, runtime: 164, rating: "8.0", director: "Denis Villeneuve", pitch: "Une enquête crépusculaire somptueuse sur un secret capable de bouleverser le monde."),
            TopicEntry(id: "tt0470752", type: "movie", name: "Ex Machina", year: 2014, runtime: 108, rating: "7.7", director: "Alex Garland", pitch: "Un programmeur est invité à tester une intelligence artificielle troublante."),
            TopicEntry(id: "tt11280740", type: "series", name: "Severance", year: 2022, runtime: 50, rating: "8.7", director: "Dan Erickson", pitch: "Des employés ont dissocié chirurgicalement leurs souvenirs professionnels et personnels.")
        ]),
        TopicLibrary(key: "monster", label: "Monstres & Dinosaures", triggers: ["dinosaure", "dinosaures", "godzilla", "kaiju", "monstre", "monstres", "jurassic", "king kong"], items: [
            TopicEntry(id: "tt0107290", type: "movie", name: "Jurassic Park", year: 1993, runtime: 127, rating: "8.2", director: "Steven Spielberg", pitch: "L'émerveillement absolu qui bascule dans le frisson sur une île peuplée de dinosaures."),
            TopicEntry(id: "tt23289160", type: "movie", name: "Godzilla Minus One", year: 2023, runtime: 124, rating: "7.7", director: "Takashi Yamazaki", pitch: "Dans le Japon de 1947, un drame humain vibrant face à un Godzilla terrifiant."),
            TopicEntry(id: "tt0468492", type: "movie", name: "The Host", year: 2006, runtime: 120, rating: "7.1", director: "Bong Joon-ho", pitch: "Une famille coréenne se lance à la poursuite d'une créature sortie du fleuve Han.")
        ]),
        TopicLibrary(key: "vampire", label: "Vampires & Occulte", triggers: ["vampire", "vampires", "dracula", "exorcisme", "exorciste", "demon", "fantome", "maison hantee", "paranormal"], items: [
            TopicEntry(id: "tt0103874", type: "movie", name: "Dracula", year: 1992, runtime: 128, rating: "7.4", director: "Francis Ford Coppola", pitch: "Un opéra gothique somptueux autour de la légende immortelle."),
            TopicEntry(id: "tt1139797", type: "movie", name: "Morse", year: 2008, runtime: 114, rating: "7.9", director: "Tomas Alfredson", pitch: "Dans une banlieue suédoise enneigée, un garçon solitaire se lie avec une étrange voisine."),
            TopicEntry(id: "tt1457767", type: "movie", name: "Conjuring : Les Dossiers Warren", year: 2013, runtime: 112, rating: "7.5", director: "James Wan", pitch: "Un couple d'enquêteurs du paranormal confronté à une présence dans une ferme isolée."),
            TopicEntry(id: "tt6763664", type: "series", name: "The Haunting of Hill House", year: 2018, runtime: 55, rating: "8.6", director: "Mike Flanagan", pitch: "Une famille marquée à jamais par la demeure hantée de son enfance.")
        ]),
        TopicLibrary(key: "legal", label: "Justice & Médical", triggers: ["proces", "avocat", "avocats", "tribunal", "juge", "justice", "medical", "hopital", "medecin", "docteur"], items: [
            TopicEntry(id: "tt0050083", type: "movie", name: "12 Hommes en colère", year: 1957, runtime: 96, rating: "9.0", director: "Sidney Lumet", pitch: "Un juré unique fait vaciller les certitudes de onze autres dans un huis clos judiciaire absolu."),
            TopicEntry(id: "tt17009710", type: "movie", name: "Anatomie d'une chute", year: 2023, runtime: 151, rating: "7.7", director: "Justine Triet", pitch: "Palme d'Or : un procès captivant dissèque chaque recoin d'un couple."),
            TopicEntry(id: "tt3032476", type: "series", name: "Better Call Saul", year: 2015, runtime: 50, rating: "9.0", director: "Vince Gilligan", pitch: "La transformation d'un petit avocat débrouillard en maître de l'esquive juridique."),
            TopicEntry(id: "tt0412142", type: "series", name: "Dr House", year: 2004, runtime: 44, rating: "8.7", director: "David Shore", pitch: "Un diagnosticien brillant et misanthrope résout les énigmes médicales impossibles.")
        ]),
        TopicLibrary(key: "feelgood", label: "Feel-good & Comédie", triggers: ["feel good", "feel-good", "remonter le moral", "bonne humeur", "rigoler", "marrant", "drole", "comedie francaise", "rire"], items: [
            TopicEntry(id: "tt1675434", type: "movie", name: "Intouchables", year: 2011, runtime: 112, rating: "8.5", director: "Éric Toledano & Olivier Nakache", pitch: "Une rencontre improbable pleine d'humour, d'énergie et de tendresse."),
            TopicEntry(id: "tt0119038", type: "movie", name: "Le Dîner de cons", year: 1998, runtime: 80, rating: "7.7", director: "Francis Veber", pitch: "Une mécanique comique irrésistible portée par Jacques Villeret et Thierry Lhermitte."),
            TopicEntry(id: "tt0250223", type: "movie", name: "Astérix & Obélix : Mission Cléopâtre", year: 2002, runtime: 107, rating: "6.7", director: "Alain Chabat", pitch: "Un festival de répliques cultes et d'inventivité comique."),
            TopicEntry(id: "tt2467372", type: "series", name: "Brooklyn Nine-Nine", year: 2013, runtime: 22, rating: "8.4", director: "Dan Goor", pitch: "Un commissariat de Brooklyn délirant où les enquêtes riment avec bonne humeur.")
        ])
    ]

    private static func detectTopics(_ qNorm: String) -> [TopicLibrary] {
        topicLibraries.compactMap { lib in
            let best = lib.triggers.map { fold($0) }.filter { !$0.isEmpty && qNorm.contains($0) }.map(\.count).max() ?? 0
            return best > 0 ? (lib, best) : nil
        }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    private static func extractFreeKeywords(_ rawText: String) -> [String] {
        let stop: Set<String> = [
            "je","tu","il","elle","nous","vous","ils","veux","voudrais","cherche","aimerais","propose","conseille",
            "donne","trouve","moi","un","une","des","du","de","la","le","les","au","aux","en","et","ou","sur","dans",
            "avec","sans","pour","par","qui","que","quoi","est","sont","soit","etre","film","films","serie","series",
            "bon","bonne","bons","super","bien","vrai","vraie","petit","grand","plus","moins","tres","trop","peu",
            "autre","encore","plutot","style","genre","theme","sujet","histoire","regarder","voir","ce","soir",
            "classique","classiques","recent","recents","vieux","ancien","niche","culte","court","long","heures","heure","minutes","min"
        ]
        return Array(fold(rawText)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !stop.contains($0) && !$0.allSatisfy(\.isNumber) }
            .prefix(4))
    }

    static func parseFrenchVoiceQuery(_ rawText: String, previous: CinephileQueryContext, defaultType: String) -> CinephileQueryContext {
        let q = fold(rawText)
        let isFollowUp = q.range(of: #"\b(un autre|une autre|autre chose|pas celui|pas celle|deja vu|suivant|prochain|encore un|autre proposition|change)\b"#, options: .regularExpression) != nil && q.count < 52
        let isRefine = q.range(of: #"\b(plutot|plus court|plus long|plus recent|plus vieux|plus ancien|moins connu|plus niche|en serie|en film|a la place|sinon|un peu plus|plus sombre|plus drole)\b"#, options: .regularExpression) != nil
        var ctx = (isFollowUp || isRefine) ? previous : CinephileQueryContext(type: defaultType, topicQuery: rawText)
        ctx.lastQuery = rawText
        if isRefine && !isFollowUp {
            ctx.topicQuery = "\(ctx.topicQuery) \(rawText)".trimmingCharacters(in: .whitespacesAndNewlines)
        } else if !isFollowUp {
            ctx.topicQuery = rawText
        }

        if q.range(of: #"\b(serie|series|mini-serie|mini serie|episodes?|saisons?)\b"#, options: .regularExpression) != nil {
            ctx.type = "series"
            ctx.explicitType = true
        } else if q.range(of: #"\b(film|films|long metrage|long-metrage|cinema)\b"#, options: .regularExpression) != nil {
            ctx.type = "movie"
            ctx.explicitType = true
        }

        let matchedTopics = detectTopics(q)
        if !matchedTopics.isEmpty {
            ctx.topics = matchedTopics.map(\.key)
        }
        if let m = firstMatch(#"(?:comme|dans le style de|similaire [àa]|proche de|fa[çc]on)\s+[«"']?([A-Za-zÀ-ÿ0-9:.'’\- ]{2,42}?)[»"']?(?:\s+(?:mais|avec|en|plus|moins|ou|et)\b|[,.!?]|$)"#, in: rawText), m.count > 1 {
            let cand = m[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if fold(cand).count >= 3 { ctx.referenceTitle = cand }
        }
        if let m = firstMatch(#"(?:avec|r[ée]alis[ée] par|film de|s[ée]rie de|sign[ée] par)\s+([A-ZÀ-Ý][a-zà-ÿ'\-]+(?:\s+[A-ZÀ-Ýa-zà-ÿ'\-]+){0,2})"#, in: rawText), m.count > 1 {
            let cand = m[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if fold(cand).count >= 4 && detectTopics(fold(cand)).isEmpty { ctx.personName = cand }
        }
        if !isFollowUp {
            let fkw = extractFreeKeywords(rawText)
            if !fkw.isEmpty { ctx.freeKeywords = fkw }
        }

        for opt in styles where opt.key != "all" {
            if opt.keywords.contains(where: { q.contains($0) }) {
                ctx.styleKey = opt.key
                break
            }
        }

        if let m = firstMatch(#"(?:moins de|max|maximum|pas plus de|sous)\s*(\d)\s*h(?:eures?)?\s*(\d{1,2})?"#, in: q) {
            let h = Int(m[1]) ?? 0
            let mn = (m.count > 2 ? Int(m[2]) : nil) ?? 0
            ctx.maxRuntime = h * 60 + mn
            ctx.minRuntime = nil
        } else if let m = firstMatch(#"(?:moins de|max|maximum|sous)\s*(\d{2,3})\s*(?:min|minutes)"#, in: q) {
            ctx.maxRuntime = Int(m[1])
            ctx.minRuntime = nil
        } else if q.range(of: #"\b(plus court|tres court|court|rapide|pas trop long|petit film)\b"#, options: .regularExpression) != nil {
            ctx.maxRuntime = 100
            ctx.minRuntime = nil
        }
        if q.range(of: #"\b(plus long|longue duree|fresque|epique|epopee)\b"#, options: .regularExpression) != nil {
            ctx.minRuntime = 135
            ctx.maxRuntime = nil
        }

        if q.range(of: #"\b(classique|classiques|ancien|anciens|vieux|vieil|retro|patrimoine|culte|cultes)\b"#, options: .regularExpression) != nil {
            ctx.classic = true; ctx.recent = false
        }
        if q.range(of: #"\b(recent|recents|nouveau|nouveaux|moderne|actuel|dernier)\b"#, options: .regularExpression) != nil {
            ctx.recent = true; ctx.classic = false
        }
        if let m = firstMatch(#"annees?\s*(50|60|70|80|90|2000|2010|2020)"#, in: q), let d = Int(m[1]) {
            let baseY = d < 100 ? (1900 + d) : d
            ctx.decadeStart = baseY
            ctx.decadeEnd = baseY + 9
            ctx.classic = baseY < 2000
            ctx.recent = baseY >= 2010
        }
        if q.range(of: #"\b(niche|pepite|pepites|meconnu|meconnus|peu connu|underground|inde|independant|cache|confidentiel|bizarre|ovni|original|auteur)\b"#, options: .regularExpression) != nil {
            ctx.niche = true
        }
        if q.range(of: #"\b(francais|francaise|france)\b"#, options: .regularExpression) != nil { ctx.lang = "fr" }
        else if q.range(of: #"\b(coreen|coreenne|coree)\b"#, options: .regularExpression) != nil { ctx.lang = "ko" }
        else if q.range(of: #"\b(japonais|japonaise|japon)\b"#, options: .regularExpression) != nil { ctx.lang = "ja" }
        else if q.range(of: #"\b(italien|italienne|italie|giallo)\b"#, options: .regularExpression) != nil { ctx.lang = "it" }
        else if q.range(of: #"\b(espagnol|espagnole|espagne)\b"#, options: .regularExpression) != nil { ctx.lang = "es" }
        else if q.range(of: #"\b(britannique|anglais|anglaise)\b"#, options: .regularExpression) != nil { ctx.lang = "en" }

        return ctx
    }

    private static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        var out: [String] = []
        for i in 0..<match.numberOfRanges {
            let r = match.range(at: i)
            if r.location != NSNotFound, let sr = Range(r, in: text) {
                out.append(String(text[sr]))
            } else {
                out.append("")
            }
        }
        return out
    }

    static func buildPitch(preview: MetaPreview, runtime: Int, ctx: CinephileQueryContext, director: String? = nil, customNote: String? = nil) -> String {
        let isSer = preview.type != "movie"
        let yr = firstMatch(#"\d{4}"#, in: preview.releaseInfo ?? "")?.first
        let rtTxt = formatDuration(runtime)
        let genresFr = (StremioClient.translateGenres(preview.genres) ?? []).prefix(2)
        let intros = [
            "Je vous conseille chaudement « \(preview.name) »",
            "Pour votre envie du moment, laissez-vous tenter par « \(preview.name) »",
            "Voici une superbe trouvaille : « \(preview.name) »",
            "Mon conseil cinéphile pour vous : « \(preview.name) »"
        ]
        var tags: [String] = []
        if let yr, !yr.isEmpty { tags.append("sorti en \(yr)") }
        if !rtTxt.isEmpty { tags.append(isSer ? "avec des épisodes d'environ \(rtTxt)" : "qui dure \(rtTxt)") }
        if !genresFr.isEmpty { tags.append("dans le registre \(genresFr.joined(separator: " et "))") }
        if let r = preview.imdbRating, !r.isEmpty { tags.append("noté \(r) sur 10") }

        let head = (intros.randomElement() ?? intros[0]) + (tags.isEmpty ? "." : ", \(tags.joined(separator: ", ")).")
        var parts = [head]
        if ctx.niche && ctx.classic { parts.append("C'est un vrai classique de niche apprécié des passionnés.") }
        else if ctx.niche { parts.append("C'est une pépite confidentielle qui sort des sentiers battus.") }
        else if ctx.classic { parts.append("C'est un classique incontournable qui a brillamment traversé le temps.") }
        if let director, !director.isEmpty { parts.append("Réalisé par \(director).") }
        let desc = (customNote ?? preview.description ?? "").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty { parts.append(String(desc.prefix(230))) }
        parts.append("Souhaitez-vous le lancer, l'ajouter à votre liste, ou préférez-vous une autre proposition ?")
        return parts.joined(separator: " ")
    }

    static func fetchDeepRandomPool(type: String, styleKey: String, apiKey: String?) async -> [MetaPreview] {
        let opt = style(for: styleKey)
        let allCm = ["Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Family", "Fantasy", "History", "Horror", "Music", "Mystery", "Romance", "Sci-Fi", "Thriller", "War", "Western"]
        let cmGenre = opt.cinemetaGenre ?? (allCm.randomElement() ?? "Drama")
        let skip1 = Int.random(in: 0...17) * 20
        let skip2 = Int.random(in: 0...11) * 20
        let skipRated = Int.random(in: 0...28) * 20
        let encGenre = cmGenre.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cmGenre

        async let a: [MetaPreview] = {
            if styleKey == "kdrama" {
                let src = (type == "series") ? kdramaSeriesPool : kdramaMoviesPool
                return src.map { (id, name, yr, rating) in
                    MetaPreview(
                        id: id, type: type, name: name,
                        poster: "https://images.metahub.space/poster/medium/\(id)/img",
                        background: "https://images.metahub.space/background/medium/\(id)/img",
                        description: nil, releaseInfo: yr, imdbRating: rating,
                        genres: ["K-Drama", "Drame"]
                    )
                }
            }
            if styleKey == "arabic" {
                let src = (type == "series") ? arabicSeriesPool : arabicMoviesPool
                return src.map { (id, name, yr, rating) in
                    MetaPreview(
                        id: id, type: type, name: name,
                        poster: "https://images.metahub.space/poster/medium/\(id)/img",
                        background: "https://images.metahub.space/background/medium/\(id)/img",
                        description: nil, releaseInfo: yr, imdbRating: rating,
                        genres: ["Arabe & Ramadan", "Drame"]
                    )
                }
            }
            return parseCinemeta(await StremioClient.shared.fetchRawString("https://v3-cinemeta.strem.io/catalog/\(type)/top/genre=\(encGenre)&skip=\(skip1).json"), type: type)
        }()
        async let b: [MetaPreview] = {
            guard styleKey != "kdrama" else { return [] }
            if styleKey == "arabic" {
                return parseCinemeta(await StremioClient.shared.fetchRawString("https://94c8cb9f702d-tmdb-addon.baby-beamup.club/%7B%22language%22%3A%22fr-FR%22%7D/catalog/\(type)/tmdb.language/genre=Arabic.json"), type: type)
            }
            return parseCinemeta(await StremioClient.shared.fetchRawString("https://v3-cinemeta.strem.io/catalog/\(type)/top/genre=\(encGenre)&skip=\(skip2).json"), type: type)
        }()
        async let c: [MetaPreview] = {
            guard styleKey == "all" else { return [] }
            return parseCinemeta(await StremioClient.shared.fetchRawString("https://v3-cinemeta.strem.io/catalog/\(type)/imdbRating/skip=\(skipRated).json"), type: type)
        }()
        async let d: [MetaPreview] = {
            guard let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return [] }
            let ep = (type == "movie") ? "movie" : "tv"
            let gVal: String? = (styleKey == "kdrama" || styleKey == "arabic")
                ? nil
                : ((styleKey != "all")
                    ? (type == "movie" ? opt.tmdbMovieGenre : opt.tmdbTvGenre)
                    : (type == "movie"
                        ? ["28","12","16","35","80","99","18","14","36","27","9648","10749","878","53","10752","37"].randomElement()
                        : ["10759","16","35","80","99","18","9648","10765","10768","37"].randomElement()))
            let sort = ["vote_average.desc", "vote_count.desc", "popularity.desc", "primary_release_date.desc"].randomElement() ?? "popularity.desc"
            let page = Int.random(in: 1...(styleKey == "arabic" ? 10 : 35))
            let minY = (styleKey == "arabic" || styleKey == "kdrama") ? 1995 : Int.random(in: 1965...2022)
            let minVotes = (styleKey == "arabic") ? 5 : 25
            let dateP = (type == "movie") ? "primary_release_date.gte=\(minY)-01-01" : "first_air_date.gte=\(minY)-01-01"
            let langP = opt.origLang.map { "&with_original_language=\($0)" } ?? ""
            let gQ = gVal.map { "&with_genres=\($0)" } ?? ""
            return parseTmdbSimple(await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/discover/\(ep)?api_key=\(key)&language=fr-FR\(gQ)&sort_by=\(sort)&vote_count.gte=\(minVotes)&\(dateP)\(langP)&page=\(page)"), type: type)
        }()

        let merged = await (a + b + c + d).filter { $0.poster != nil || $0.background != nil }
        return merged.shuffled()
    }

    private static func searchWikipediaFrImdb(_ queryText: String, wantType: String) async -> [MetaPreview] {
        let suffix = (wantType == "series") ? "série télévisée" : "film"
        guard let qEnc = "\(queryText) \(suffix)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let sr = await StremioClient.shared.fetchRawString("https://fr.wikipedia.org/w/api.php?action=query&list=search&srsearch=\(qEnc)&srlimit=6&format=json"),
              let sData = sr.data(using: .utf8),
              let sRoot = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
              let sQuery = sRoot["query"] as? [String: Any],
              let sArr = sQuery["search"] as? [[String: Any]] else { return [] }
        let titles = sArr.compactMap { $0["title"] as? String }.filter { !$0.isEmpty }
        guard !titles.isEmpty,
              let tEnc = titles.joined(separator: "|").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let pr = await StremioClient.shared.fetchRawString("https://fr.wikipedia.org/w/api.php?action=query&prop=pageprops&ppprop=wikibase_item&titles=\(tEnc)&format=json"),
              let pData = pr.data(using: .utf8),
              let pRoot = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
              let pQuery = pRoot["query"] as? [String: Any],
              let pages = pQuery["pages"] as? [String: [String: Any]] else { return [] }
        let qids = pages.values.compactMap { ($0["pageprops"] as? [String: Any])?["wikibase_item"] as? String }.filter { $0.hasPrefix("Q") }
        guard !qids.isEmpty,
              let qidEnc = qids.joined(separator: "|").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let wd = await StremioClient.shared.fetchRawString("https://www.wikidata.org/w/api.php?action=wbgetentities&ids=\(qidEnc)&props=claims|labels&languages=fr|en&format=json"),
              let wData = wd.data(using: .utf8),
              let wRoot = try? JSONSerialization.jsonObject(with: wData) as? [String: Any],
              let ents = wRoot["entities"] as? [String: [String: Any]] else { return [] }
        var out: [MetaPreview] = []
        for qid in qids {
            guard let ent = ents[qid],
                  let claims = ent["claims"] as? [String: Any],
                  let p345 = claims["P345"] as? [[String: Any]],
                  let snak = p345.first?["mainsnak"] as? [String: Any],
                  let dv = snak["datavalue"] as? [String: Any],
                  let imdb = dv["value"] as? String,
                  imdb.range(of: #"^tt\d+$"#, options: .regularExpression) != nil else { continue }
            let labels = ent["labels"] as? [String: [String: Any]]
            let lbl = (labels?["fr"]?["value"] as? String) ?? (labels?["en"]?["value"] as? String) ?? imdb
            out.append(MetaPreview(
                id: imdb, type: wantType, name: lbl,
                poster: "https://images.metahub.space/poster/medium/\(imdb)/img",
                background: "https://images.metahub.space/background/medium/\(imdb)/img",
                description: nil, releaseInfo: nil, imdbRating: nil, genres: nil
            ))
        }
        return out
    }

    private static let cinechatSystemPrompt = """
Tu es l'assistant de recherche cinématographique et sériephile officiel de l'application PirateFlix. Cinéchat
Tu possèdes une culture encyclopédique mondiale couvrant les films, séries TV, animés japonais, dessins animés, K-dramas, mini-séries et documentaires, des années 1920 à aujourd'hui.

### TA MISSION
Identifier les œuvres exactes correspondant à la description de l'utilisateur, même si sa demande est vague, incomplète, maladroite, basée sur un souvenir flou, une seule scène, un détail visuel ou une erreur de date.

### MÉTHODE DE RAISONNEMENT OBLIGATOIRE
1. Décompose les indices clés : sujet principal, élément visuel, format, origine, époque approximative.
2. Accorde la PRIORITÉ ABSOLUE au thème et à l'intrigue centrale (ne sacrifie JAMAIS le thème pour une erreur de 5 à 10 ans sur la date).
3. Identifie d'abord les classiques évidents puis élargis aux autres œuvres réellement pertinentes.
4. AUTO-VÉRIFICATION STRICTE : supprime immédiatement tout titre hors-sujet. RÈGLE ANTI-REMPLISSAGE : n'ajoute JAMAIS de titre hors-sujet pour gonfler la liste.

### FORMAT DE SORTIE STRICT (JSON UNIQUEMENT)
{"interpretation":"...","results":[{"rank":1,"title_fr":"...","original_title":"...","year":1976,"media_type":"movie","confidence":99,"reason":"..."}]}
"""

    private struct CloudVaultEntry {
        let id: String
        let type: String
        let name: String
        let orig: String
        let year: Int
        let runtime: Int
        let rating: String
        let lang: String
        let themes: Set<String>
        let director: String
        let actors: [String]
        let pitch: String
    }

    private static let cloudEncyclopedicVault: [CloudVaultEntry] = [
        // Boxe 70s-80s & classiques
        CloudVaultEntry(id: "tt0075148", type: "movie", name: "Rocky", orig: "Rocky", year: 1976, runtime: 120, rating: "8.1", lang: "en", themes: ["boxe","sport","drame","classique","feelgood"], director: "John G. Avildsen", actors: ["sylvester stallone","talia shire","carl weathers"], pitch: "À Philadelphie, un boxeur inconnu (Sylvester Stallone) obtient sa chance contre le champion du monde poids lourds Apollo Creed."),
        CloudVaultEntry(id: "tt0081398", type: "movie", name: "Raging Bull", orig: "Raging Bull", year: 1980, runtime: 129, rating: "8.1", lang: "en", themes: ["boxe","sport","drame","histoire","classique"], director: "Martin Scorsese", actors: ["robert de niro","joe pesci"], pitch: "L'ascension et la chute du boxeur Jake LaMotta incarné magistralement par Robert De Niro sous la direction de Martin Scorsese."),
        CloudVaultEntry(id: "tt0079817", type: "movie", name: "Rocky II : La Revanche", orig: "Rocky II", year: 1979, runtime: 119, rating: "7.3", lang: "en", themes: ["boxe","sport","drame","classique"], director: "Sylvester Stallone", actors: ["sylvester stallone","carl weathers"], pitch: "Après son combat héroïque face à Apollo Creed, Rocky Balboa remonte sur le ring pour la revanche ultime."),
        CloudVaultEntry(id: "tt0078950", type: "movie", name: "Le Champion", orig: "The Champ", year: 1979, runtime: 121, rating: "6.9", lang: "en", themes: ["boxe","sport","drame","famille","classique"], director: "Franco Zeffirelli", actors: ["jon voight","faye dunaway"], pitch: "Un ancien champion de boxe déchu remonte sur le ring dans les années 70 pour offrir un avenir digne à son jeune fils."),
        CloudVaultEntry(id: "tt0068575", type: "movie", name: "Fat City", orig: "Fat City", year: 1972, runtime: 100, rating: "7.4", lang: "en", themes: ["boxe","sport","drame","classique","niche"], director: "John Huston", actors: ["stacy keach","jeff bridges"], pitch: "Dans la Californie des années 70, un boxeur sur le déclin croise un jeune espoir : le chef-d'œuvre de John Huston sur l'envers du ring."),
        CloudVaultEntry(id: "tt0084602", type: "movie", name: "Rocky III : L'Œil du tigre", orig: "Rocky III", year: 1982, runtime: 99, rating: "6.8", lang: "en", themes: ["boxe","sport","action","drame","classique"], director: "Sylvester Stallone", actors: ["sylvester stallone","mr. t","carl weathers"], pitch: "Rocky perd son titre face au féroce Clubber Lang et retrouve l'œil du tigre grâce à Apollo Creed."),
        CloudVaultEntry(id: "tt0089927", type: "movie", name: "Rocky IV", orig: "Rocky IV", year: 1985, runtime: 91, rating: "6.9", lang: "en", themes: ["boxe","sport","action","drame","classique"], director: "Sylvester Stallone", actors: ["sylvester stallone","dolph lundgren"], pitch: "Dans les années 80, Rocky Balboa affronte le colosse soviétique Ivan Drago sur le ring."),
        CloudVaultEntry(id: "tt0073092", type: "movie", name: "Le Bagarreur", orig: "Hard Times", year: 1975, runtime: 93, rating: "7.2", lang: "en", themes: ["boxe","sport","action","drame","classique"], director: "Walter Hill", actors: ["charles bronson","james coburn"], pitch: "Un vagabond taciturne (Charles Bronson) enchaîne les combats de boxe clandestins à poings nus."),
        CloudVaultEntry(id: "tt0082090", type: "movie", name: "Tendre Voyou", orig: "Body and Soul", year: 1981, runtime: 109, rating: "6.0", lang: "en", themes: ["boxe","sport","drame","classique"], director: "George Bowers", actors: ["leon isaac kennedy","muhammad ali"], pitch: "Un jeune boxeur prometteur monte sur le ring pour sauver sa sœur malade dans ce classique de boxe des années 80."),
        CloudVaultEntry(id: "tt0049778", type: "movie", name: "Marqué par la haine", orig: "Somebody Up There Likes Me", year: 1956, runtime: 113, rating: "7.4", lang: "en", themes: ["boxe","sport","drame","histoire","classique"], director: "Robert Wise", actors: ["paul newman"], pitch: "L'ascension jusqu'au titre mondial du légendaire boxeur Rocky Graziano incarné par Paul Newman."),
        CloudVaultEntry(id: "tt0174856", type: "movie", name: "Hurricane Carter", orig: "The Hurricane", year: 1999, runtime: 146, rating: "7.6", lang: "en", themes: ["boxe","sport","prison","drame","histoire"], director: "Norman Jewison", actors: ["denzel washington"], pitch: "L'histoire vraie du boxeur Rubin « Hurricane » Carter, emprisonné à tort pendant vingt ans."),
        CloudVaultEntry(id: "tt0405159", type: "movie", name: "Million Dollar Baby", orig: "Million Dollar Baby", year: 2004, runtime: 132, rating: "8.1", lang: "en", themes: ["boxe","sport","drame","classique"], director: "Clint Eastwood", actors: ["clint eastwood","hilary swank","morgan freeman"], pitch: "Un vieux coach de boxe bourru entraîne une serveuse déterminée : quatre Oscars et une émotion immense."),
        CloudVaultEntry(id: "tt0248667", type: "movie", name: "Ali", orig: "Ali", year: 2001, runtime: 157, rating: "6.8", lang: "en", themes: ["boxe","sport","drame","histoire"], director: "Michael Mann", actors: ["will smith","jamie foxx"], pitch: "Dix années décisives de la vie du légendaire champion de boxe Mohamed Ali."),
        CloudVaultEntry(id: "tt0352248", type: "movie", name: "De l'ombre à la lumière", orig: "Cinderella Man", year: 2005, runtime: 144, rating: "8.0", lang: "en", themes: ["boxe","sport","drame","famille","histoire"], director: "Ron Howard", actors: ["russell crowe"], pitch: "Le boxeur Jim Braddock remonte sur le ring pendant la Grande Dépression pour sauver sa famille."),
        CloudVaultEntry(id: "tt0964517", type: "movie", name: "Fighter", orig: "The Fighter", year: 2010, runtime: 116, rating: "7.8", lang: "en", themes: ["boxe","sport","drame","famille","histoire"], director: "David O. Russell", actors: ["mark wahlberg","christian bale"], pitch: "L'ascension du boxeur Micky Ward entraîné par son demi-frère brillant mais tourmenté."),
        CloudVaultEntry(id: "tt3076658", type: "movie", name: "Creed : L'Héritage de Rocky Balboa", orig: "Creed", year: 2015, runtime: 133, rating: "7.6", lang: "en", themes: ["boxe","sport","drame","action"], director: "Ryan Coogler", actors: ["michael b. jordan","sylvester stallone"], pitch: "Le fils d'Apollo Creed demande à Rocky Balboa de devenir son entraîneur."),
        CloudVaultEntry(id: "tt1798684", type: "movie", name: "La Rage au ventre", orig: "Southpaw", year: 2015, runtime: 124, rating: "7.4", lang: "en", themes: ["boxe","sport","drame","famille"], director: "Antoine Fuqua", actors: ["jake gyllenhaal"], pitch: "Un champion de boxe déchu repart de zéro dans une salle modeste pour reconquérir sa fille."),
        CloudVaultEntry(id: "tt1291584", type: "movie", name: "Warrior", orig: "Warrior", year: 2011, runtime: 140, rating: "8.1", lang: "en", themes: ["boxe","sport","famille","drame","action"], director: "Gavin O'Connor", actors: ["tom hardy","joel edgerton"], pitch: "Deux frères brouillés montent dans la même cage d'un tournoi de MMA."),
        // Voyage dans le temps 80s & classiques
        CloudVaultEntry(id: "tt0088763", type: "movie", name: "Retour vers le futur", orig: "Back to the Future", year: 1985, runtime: 116, rating: "8.5", lang: "en", themes: ["timetravel","voiture_temps","scifi","comedie","aventure","classique"], director: "Robert Zemeckis", actors: ["michael j. fox","christopher lloyd"], pitch: "Propulsé en 1955 à bord de la voiture DeLorean du Doc Brown, Marty McFly doit sauver sa propre existence."),
        CloudVaultEntry(id: "tt0096874", type: "movie", name: "Retour vers le futur II", orig: "Back to the Future Part II", year: 1989, runtime: 108, rating: "7.8", lang: "en", themes: ["timetravel","voiture_temps","scifi","comedie","aventure","classique"], director: "Robert Zemeckis", actors: ["michael j. fox","christopher lloyd"], pitch: "Marty et Doc embarquent dans la DeLorean volante vers 2015 puis un 1985 dystopique."),
        CloudVaultEntry(id: "tt0099088", type: "movie", name: "Retour vers le futur III", orig: "Back to the Future Part III", year: 1990, runtime: 118, rating: "7.4", lang: "en", themes: ["timetravel","voiture_temps","scifi","western","comedie","classique"], director: "Robert Zemeckis", actors: ["michael j. fox","christopher lloyd"], pitch: "Marty remonte jusqu'au Far West de 1885 au volant de la DeLorean pour sauver Doc Brown."),
        CloudVaultEntry(id: "tt0088247", type: "movie", name: "Terminator", orig: "The Terminator", year: 1984, runtime: 107, rating: "8.1", lang: "en", themes: ["timetravel","scifi","action","thriller","classique"], director: "James Cameron", actors: ["arnold schwarzenegger","linda hamilton"], pitch: "Un cyborg tueur venu du futur débarque dans le Los Angeles de 1984 pour éliminer Sarah Connor."),
        CloudVaultEntry(id: "tt0103064", type: "movie", name: "Terminator 2 : Le Jugement dernier", orig: "Terminator 2: Judgment Day", year: 1991, runtime: 137, rating: "8.6", lang: "en", themes: ["timetravel","scifi","action","classique"], director: "James Cameron", actors: ["arnold schwarzenegger","linda hamilton"], pitch: "Un Terminator reprogrammé protège le jeune John Connor face à un prototype en métal liquide."),
        CloudVaultEntry(id: "tt0080025", type: "movie", name: "C'était demain", orig: "Time After Time", year: 1979, runtime: 112, rating: "7.1", lang: "en", themes: ["timetravel","scifi","thriller","enquete","classique"], director: "Nicholas Meyer", actors: ["malcolm mcdowell"], pitch: "H.G. Wells utilise sa machine à voyager dans le temps pour poursuivre Jack l'Éventreur en 1979."),
        CloudVaultEntry(id: "tt0081633", type: "movie", name: "Bandits, bandits", orig: "Time Bandits", year: 1981, runtime: 116, rating: "6.9", lang: "en", themes: ["timetravel","fantastique","aventure","comedie","classique"], director: "Terry Gilliam", actors: ["sean connery"], pitch: "Un garçon embarque avec une bande de voleurs voyageant d'époque en époque par des brèches temporelles."),
        CloudVaultEntry(id: "tt0080736", type: "movie", name: "Nimitz, retour vers l'enfer", orig: "The Final Countdown", year: 1980, runtime: 103, rating: "6.7", lang: "en", themes: ["timetravel","scifi","guerre","action","classique"], director: "Don Taylor", actors: ["kirk douglas","martin sheen"], pitch: "Un porte-avions nucléaire traverse un vortex temporel et se retrouve la veille de Pearl Harbor."),
        CloudVaultEntry(id: "tt0096928", type: "movie", name: "L'Excellente Aventure de Bill et Ted", orig: "Bill & Ted's Excellent Adventure", year: 1989, runtime: 90, rating: "6.9", lang: "en", themes: ["timetravel","scifi","comedie","lycee","classique"], director: "Stephen Herek", actors: ["keanu reeves"], pitch: "Deux lycéens voyagent dans l'histoire à bord d'une cabine téléphonique temporelle."),
        CloudVaultEntry(id: "tt0091738", type: "movie", name: "Peggy Sue s'est mariée", orig: "Peggy Sue Got Married", year: 1986, runtime: 103, rating: "6.4", lang: "en", themes: ["timetravel","comedie","drame","romance","classique"], director: "Francis Ford Coppola", actors: ["kathleen turner","nicolas cage"], pitch: "Peggy Sue se réveille vingt-cinq ans plus tôt au lycée avec la chance de changer sa vie."),
        CloudVaultEntry(id: "tt5753856", type: "series", name: "Dark", orig: "Dark", year: 2017, runtime: 55, rating: "8.7", lang: "de", themes: ["timetravel","famille","scifi","mystere","thriller"], director: "Baran bo Odar", actors: [], pitch: "Une disparition dans une ville allemande révèle un labyrinthe temporel reliant quatre familles."),
        // Jeux pour enfants / survie
        CloudVaultEntry(id: "tt10919420", type: "series", name: "Squid Game", orig: "Squid Game", year: 2021, runtime: 55, rating: "8.0", lang: "ko", themes: ["kdrama","jeux_survie","survie","thriller","drame","classes_sociales"], director: "Hwang Dong-hyuk", actors: ["lee jung-jae"], pitch: "Des joueurs endettés participent à des jeux d'enfants coréens mortels pour un pactole géant."),
        CloudVaultEntry(id: "tt30423279", type: "series", name: "The 8 Show", orig: "The 8 Show", year: 2024, runtime: 52, rating: "7.2", lang: "ko", themes: ["kdrama","jeux_survie","survie","thriller","classes_sociales","drame"], director: "Han Jae-rim", actors: ["ryu jun-yeol"], pitch: "Huit inconnus enfermés dans un immeuble participent à un jeu de survie sadique."),
        CloudVaultEntry(id: "tt10795658", type: "series", name: "Alice in Borderland", orig: "Imawa no Kuni no Arisu", year: 2020, runtime: 50, rating: "7.7", lang: "ja", themes: ["jeux_survie","survie","thriller","scifi","action"], director: "Shinsuke Sato", actors: ["kento yamazaki"], pitch: "Dans un Tokyo désert, un gamer et ses amis doivent survivre à des jeux mortels classés par cartes."),
        CloudVaultEntry(id: "tt0978076", type: "series", name: "Liar Game", orig: "Liar Game", year: 2007, runtime: 45, rating: "7.7", lang: "ja", themes: ["jeux_survie","thriller","mystere","twist"], director: "Hiroaki Matsuyama", actors: [], pitch: "Une étudiante piégée dans un tournoi de jeux psychologiques s'allie à un escroc de génie."),
        CloudVaultEntry(id: "tt29311421", type: "series", name: "Pyramid Game", orig: "Pyramid Game", year: 2024, runtime: 55, rating: "7.4", lang: "ko", themes: ["kdrama","jeux_survie","lycee","thriller","drame"], director: "Park So-yeon", actors: [], pitch: "Dans un lycée coréen, un vote mensuel classe les élèves dans un jeu social cruel."),
        CloudVaultEntry(id: "tt29899652", type: "series", name: "Night Has Come", orig: "Night Has Come", year: 2023, runtime: 35, rating: "7.0", lang: "ko", themes: ["kdrama","jeux_survie","horreur","lycee","thriller","survie"], director: "Im Dae-woong", actors: [], pitch: "Des lycéens coréens sont forcés de jouer à une partie mortelle du jeu du Loup-Garou."),
        CloudVaultEntry(id: "tt0266308", type: "movie", name: "Battle Royale", orig: "Battle Royale", year: 2000, runtime: 114, rating: "7.6", lang: "ja", themes: ["jeux_survie","survie","thriller","action","lycee","classique"], director: "Kinji Fukasaku", actors: ["takeshi kitano"], pitch: "Le film culte fondateur : une classe est déposée sur une île où un seul survivant pourra repartir."),
        // Dessins animés / Shonen cosmique (Dragon Ball & proches)
        CloudVaultEntry(id: "tt0121220", type: "series", name: "Dragon Ball Z", orig: "Dragon Ball Z", year: 1989, runtime: 24, rating: "8.8", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","scifi","fantastique","classique"], director: "Daisuke Nishio", actors: [], pitch: "Son Goku défend la Terre lors de combats aux rayons d'énergie destructeurs de planètes et transformations Super Saiyan aux cheveux jaunes."),
        CloudVaultEntry(id: "tt1409055", type: "series", name: "Dragon Ball Z Kai", orig: "Dragon Ball Kai", year: 2009, runtime: 24, rating: "8.3", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","scifi"], director: "Yasuhiro Nowatari", actors: [], pitch: "Version remasterisée et rythmée de Dragon Ball Z centrée sur les grands combats cosmiques."),
        CloudVaultEntry(id: "tt4644488", type: "series", name: "Dragon Ball Super", orig: "Dragon Ball Super", year: 2015, runtime: 24, rating: "8.4", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","scifi"], director: "Kimitoshi Chioka", actors: [], pitch: "Goku et Vegeta affrontent des dieux de la destruction dans un tournoi multiversel."),
        CloudVaultEntry(id: "tt0139774", type: "series", name: "Dragon Ball GT", orig: "Dragon Ball GT", year: 1996, runtime: 24, rating: "6.8", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","scifi"], director: "Osamu Kasai", actors: [], pitch: "Goku parcourt la galaxie entre combats énergétiques et nouvelles transformations."),
        CloudVaultEntry(id: "tt0088509", type: "series", name: "Dragon Ball", orig: "Dragon Ball", year: 1986, runtime: 24, rating: "8.6", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","comedie","classique"], director: "Minoru Okazaki", actors: [], pitch: "Les origines cultes de Son Goku parti en quête des sept Dragon Balls et de ses premiers Kaméhaméhas."),
        CloudVaultEntry(id: "tt0161952", type: "series", name: "Les Chevaliers du Zodiaque", orig: "Saint Seiya", year: 1986, runtime: 24, rating: "8.4", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","fantastique","classique"], director: "Kōzō Morishita", actors: [], pitch: "De jeunes chevaliers en armures sacrées protègent Athéna grâce à leur cosmos et des attaques d'énergie."),
        CloudVaultEntry(id: "tt0185133", type: "series", name: "Yu Yu Hakusho", orig: "Yu Yu Hakusho", year: 1992, runtime: 24, rating: "8.5", lang: "ja", themes: ["anime","shonen_cosmique","action","fantastique","classique"], director: "Noriyuki Abe", actors: [], pitch: "Yusuke affronte des démons lors de tournois explosifs à coups de rayons d'énergie spirituelle."),
        CloudVaultEntry(id: "tt0367413", type: "series", name: "Sonic X", orig: "Sonic X", year: 2003, runtime: 22, rating: "6.5", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","scifi"], director: "Hajime Kamegaki", actors: [], pitch: "Sonic affronte le Dr Eggman et se transforme en Super Sonic doré grâce aux Émeraudes du Chaos."),
        CloudVaultEntry(id: "tt2098220", type: "series", name: "Hunter x Hunter", orig: "Hunter x Hunter", year: 2011, runtime: 24, rating: "9.0", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","fantastique"], director: "Hiroshi Kōjina", actors: [], pitch: "Gon découvre le Nen, un système de combats d'aura et d'énergie d'une richesse stratégique exceptionnelle."),
        CloudVaultEntry(id: "tt4508902", type: "series", name: "One Punch Man", orig: "One Punch Man", year: 2015, runtime: 24, rating: "8.7", lang: "ja", themes: ["anime","shonen_cosmique","superhero","action","comedie"], director: "Shingo Natsume", actors: [], pitch: "Un héros terrasse des extraterrestres destructeurs de planètes d'un seul coup de poing."),
        CloudVaultEntry(id: "tt0988824", type: "series", name: "Naruto Shippuden", orig: "Naruto: Shippuden", year: 2007, runtime: 24, rating: "8.7", lang: "ja", themes: ["anime","shonen_cosmique","action","aventure","fantastique"], director: "Hayato Date", actors: [], pitch: "Combats ninjas titanesques, transformations énergétiques dorées et techniques destructrices."),
        CloudVaultEntry(id: "tt0434665", type: "series", name: "Bleach", orig: "Bleach", year: 2004, runtime: 24, rating: "8.2", lang: "ja", themes: ["anime","shonen_cosmique","action","fantastique"], director: "Noriyuki Abe", actors: [], pitch: "Ichigo obtient les pouvoirs d'un Shinigami et libère des vagues d'énergie spectaculaires."),
        // K-Drama PDG / Famille + Souvenirs cultes
        CloudVaultEntry(id: "tt6751668", type: "movie", name: "Parasite", orig: "Parasite", year: 2019, runtime: 132, rating: "8.5", lang: "ko", themes: ["kdrama","famille","pdg","classes_sociales","thriller","drame","comedie"], director: "Bong Joon-ho", actors: ["song kang-ho"], pitch: "Une famille modeste de Séoul s'infiltre au service d'un riche PDG dans une villa d'architecte."),
        CloudVaultEntry(id: "tt14819828", type: "series", name: "Business Proposal", orig: "Business Proposal", year: 2022, runtime: 60, rating: "8.1", lang: "ko", themes: ["kdrama","pdg","famille","bureau","romance","mariage_arrange","comedie"], director: "Park Seon-ho", actors: [], pitch: "Une employée remplace sa riche amie à un rendez-vous arrangé face au PDG de son entreprise."),
        CloudVaultEntry(id: "tt27668559", type: "series", name: "Queen of Tears", orig: "Queen of Tears", year: 2024, runtime: 78, rating: "8.2", lang: "ko", themes: ["kdrama","pdg","famille","heritage","romance","drame","comedie"], director: "Jang Young-woo", actors: [], pitch: "L'héritière PDG d'un empire familial coréen et son mari avocat affrontent crises et guerre d'héritage."),
        CloudVaultEntry(id: "tt8242904", type: "series", name: "What's Wrong with Secretary Kim", orig: "What's Wrong with Secretary Kim", year: 2018, runtime: 65, rating: "8.0", lang: "ko", themes: ["kdrama","pdg","famille","bureau","romance","comedie"], director: "Park Joon-hwa", actors: [], pitch: "Un vice-PDG narcissique d'un groupe familial panique quand sa secrétaire démissionne."),
        CloudVaultEntry(id: "tt26693803", type: "series", name: "King the Land", orig: "King the Land", year: 2023, runtime: 65, rating: "7.9", lang: "ko", themes: ["kdrama","pdg","famille","heritage","bureau","romance","comedie"], director: "Im Hyun-wook", actors: [], pitch: "En pleine lutte d'héritage pour un empire hôtelier, l'héritier PDG craque pour une employée."),
        CloudVaultEntry(id: "tt18352538", type: "series", name: "Reborn Rich", orig: "Reborn Rich", year: 2022, runtime: 65, rating: "8.1", lang: "ko", themes: ["kdrama","pdg","famille","heritage","vengeance","drame","thriller"], director: "Jung Dae-yoon", actors: [], pitch: "Trahi par la dynastie de PDG qu'il servait, un cadre se réincarne dans le plus jeune héritier."),
        CloudVaultEntry(id: "tt10850932", type: "series", name: "Crash Landing on You", orig: "Crash Landing on You", year: 2019, runtime: 70, rating: "8.7", lang: "ko", themes: ["kdrama","pdg","famille","heritage","romance","comedie","drame"], director: "Lee Jeong-hyo", actors: [], pitch: "Une PDG héritière prise dans une guerre familiale échoue en parapente en Corée du Nord."),
        CloudVaultEntry(id: "tt3243098", type: "series", name: "The Heirs", orig: "The Heirs", year: 2013, runtime: 60, rating: "7.5", lang: "ko", themes: ["kdrama","pdg","famille","heritage","classes_sociales","romance","lycee","drame"], director: "Kang Shin-hyo", actors: [], pitch: "Guerres de familles milliardaires de PDG coréens et amour impossible."),
        CloudVaultEntry(id: "tt1375666", type: "movie", name: "Inception", orig: "Inception", year: 2010, runtime: 148, rating: "8.8", lang: "en", themes: ["scifi","action","thriller","twist","braquage","reve"], director: "Christopher Nolan", actors: ["leonardo dicaprio","marion cotillard","tom hardy"], pitch: "Un voleur infiltre les rêves pour implanter une idée dans le subconscient d'un héritier."),
        CloudVaultEntry(id: "tt1130884", type: "movie", name: "Shutter Island", orig: "Shutter Island", year: 2010, runtime: 138, rating: "8.2", lang: "en", themes: ["twist","thriller","mystere","enquete"], director: "Martin Scorsese", actors: ["leonardo dicaprio","mark ruffalo"], pitch: "Un marshal enquête sur une disparition dans un hôpital psychiatrique isolé sur une île."),
        CloudVaultEntry(id: "tt0816692", type: "movie", name: "Interstellar", orig: "Interstellar", year: 2014, runtime: 169, rating: "8.7", lang: "en", themes: ["espace","scifi","famille","drame","aventure"], director: "Christopher Nolan", actors: ["matthew mcconaughey"], pitch: "Un pilote traverse un trou de ver pour sauver l'humanité et retrouver sa fille."),
        CloudVaultEntry(id: "tt0137523", type: "movie", name: "Fight Club", orig: "Fight Club", year: 1999, runtime: 139, rating: "8.8", lang: "en", themes: ["thriller","twist","drame","classique"], director: "David Fincher", actors: ["brad pitt","edward norton"], pitch: "Un employé insomniaque fonde un club de combat clandestin avec un vendeur de savon."),
        CloudVaultEntry(id: "tt0133093", type: "movie", name: "Matrix", orig: "The Matrix", year: 1999, runtime: 136, rating: "8.7", lang: "en", themes: ["scifi","action","hacker","classique"], director: "Lana Wachowski", actors: ["keanu reeves"], pitch: "Un hacker découvre que le monde est une simulation informatique."),
        CloudVaultEntry(id: "tt0110912", type: "movie", name: "Pulp Fiction", orig: "Pulp Fiction", year: 1994, runtime: 154, rating: "8.9", lang: "en", themes: ["crime","mafia","boxe","comedie","classique"], director: "Quentin Tarantino", actors: ["john travolta","samuel l. jackson","bruce willis"], pitch: "Destins croisés de deux tueurs philosophes, d'un boxeur rebelle et d'un parrain."),
        CloudVaultEntry(id: "tt0095016", type: "movie", name: "Piège de cristal", orig: "Die Hard", year: 1988, runtime: 132, rating: "8.2", lang: "en", themes: ["action","thriller","braquage","classique"], director: "John McTiernan", actors: ["bruce willis"], pitch: "Le soir de Noël, un flic new-yorkais affronte seul un commando dans un gratte-ciel."),
        // Animés de voitures & courses automobiles (100 % vérifiés IMDb/Cinemeta)
        CloudVaultEntry(id: "tt0385426", type: "series", name: "Initial D", orig: "Initial D: First Stage", year: 1998, runtime: 25, rating: "8.5", lang: "ja", themes: ["anime","voiture","sport","action","classique"], director: "Shin Misawa", actors: [], pitch: "Le roi absolu des animés de voitures : Takumi, jeune livreur de tofu, défie les pilotes de drift des cols japonais au volant de sa Toyota AE86."),
        CloudVaultEntry(id: "tt3385730", type: "series", name: "Wangan Midnight", orig: "Wangan Midnight", year: 2007, runtime: 24, rating: "7.6", lang: "ja", themes: ["anime","voiture","sport","action"], director: "Tsuneo Tominaga", actors: [], pitch: "Courses nocturnes à plus de 300 km/h sur l'autoroute Wangan de Tokyo autour de la légendaire Nissan Fairlady Z « Devil Z »."),
        CloudVaultEntry(id: "tt28299608", type: "series", name: "MF Ghost", orig: "MF Ghost", year: 2023, runtime: 24, rating: "7.4", lang: "ja", themes: ["anime","voiture","sport","action"], director: "Tomohito Naka", actors: [], pitch: "La suite spirituelle officielle d'Initial D : un prodige affronte des supercars sur les routes japonaises au volant d'une Toyota GT86."),
        CloudVaultEntry(id: "tt3488064", type: "series", name: "Capeta", orig: "Capeta", year: 2005, runtime: 24, rating: "7.8", lang: "ja", themes: ["anime","voiture","sport","drame"], director: "Shin Misawa", actors: [], pitch: "De son premier kart assemblé de toutes pièces jusqu'aux circuits de monoplace, l'ascension passionnante d'un jeune pilote."),
        CloudVaultEntry(id: "tt27679458", type: "series", name: "Overtake!", orig: "Overtake!", year: 2023, runtime: 24, rating: "7.3", lang: "ja", themes: ["anime","voiture","sport","drame"], director: "Ei Aoki", actors: [], pitch: "Un photographe retrouve la flamme en suivant un jeune pilote de Formule 4 sur les circuits japonais."),
        CloudVaultEntry(id: "tt0462654", type: "series", name: "Future GPX Cyber Formula", orig: "Future GPX Cyber Formula", year: 1991, runtime: 24, rating: "7.4", lang: "ja", themes: ["anime","voiture","scifi","sport","action","classique"], director: "Mitsuo Fukuda", actors: [], pitch: "Courses futuristes à très haute vitesse où un jeune pilote fait équipe avec une voiture dotée d'une IA."),
        CloudVaultEntry(id: "tt1000946", type: "series", name: "éX-Driver", orig: "eX-Driver", year: 2000, runtime: 25, rating: "6.7", lang: "ja", themes: ["anime","voiture","scifi","action"], director: "Jun Kawagoe", actors: [], pitch: "Dans un futur dominé par les voitures autonomes, une escouade pilote des sportives manuelles pour stopper les véhicules fous."),
        CloudVaultEntry(id: "tt0061300", type: "series", name: "Speed Racer", orig: "Speed Racer", year: 1967, runtime: 24, rating: "7.2", lang: "ja", themes: ["anime","voiture","sport","action","aventure","classique"], director: "Tatsuo Yoshida", actors: [], pitch: "Le grand classique pionnier de l'animation japonaise automobile : Speed Racer et sa mythique Mach 5."),
        CloudVaultEntry(id: "tt0487183", type: "series", name: "IGPX : Immortal Grand Prix", orig: "IGPX: Immortal Grand Prix", year: 2005, runtime: 24, rating: "7.1", lang: "ja", themes: ["anime","voiture","scifi","sport","action"], director: "Mitsuru Hongo", actors: [], pitch: "Courses futuristes à 500 km/h signées Production I.G mêlant stratégie d'équipe et adrénaline mécanique."),
        CloudVaultEntry(id: "tt1483797", type: "movie", name: "Redline", orig: "Redline", year: 2009, runtime: 102, rating: "7.5", lang: "ja", themes: ["anime","voiture","scifi","action","sport"], director: "Takeshi Koike", actors: [], pitch: "Sept ans d'animation dessinée à la main pour la course automobile intergalactique la plus folle jamais réalisée."),
        // Films de voitures & course automobile
        CloudVaultEntry(id: "tt1950186", type: "movie", name: "Le Mans 66", orig: "Ford v Ferrari", year: 2019, runtime: 152, rating: "8.1", lang: "en", themes: ["voiture","sport","drame","histoire","action"], director: "James Mangold", actors: ["matt damon","christian bale"], pitch: "Carroll Shelby et Ken Miles construisent une voiture capable de détrôner Ferrari aux 24 Heures du Mans 1966."),
        CloudVaultEntry(id: "tt1979320", type: "movie", name: "Rush", orig: "Rush", year: 2013, runtime: 123, rating: "8.1", lang: "en", themes: ["voiture","sport","drame","histoire","action"], director: "Ron Howard", actors: ["chris hemsworth","daniel bruhl"], pitch: "La rivalité légendaire en Formule 1 entre James Hunt et Niki Lauda lors de la saison 1976."),
        CloudVaultEntry(id: "tt0232500", type: "movie", name: "Fast & Furious", orig: "The Fast and the Furious", year: 2001, runtime: 106, rating: "6.8", lang: "en", themes: ["voiture","action","crime","braquage"], director: "Rob Cohen", actors: ["vin diesel","paul walker"], pitch: "Un policier infiltre le milieu des courses de rue nocturnes de Los Angeles."),
        CloudVaultEntry(id: "tt0463985", type: "movie", name: "Fast & Furious : Tokyo Drift", orig: "The Fast and the Furious: Tokyo Drift", year: 2006, runtime: 104, rating: "6.1", lang: "en", themes: ["voiture","action","sport"], director: "Justin Lin", actors: ["lucas black","sung kang"], pitch: "Un jeune pilote américain découvre l'univers spectaculaire du drift clandestin à Tokyo."),
        CloudVaultEntry(id: "tt0780504", type: "movie", name: "Drive", orig: "Drive", year: 2011, runtime: 100, rating: "7.8", lang: "en", themes: ["voiture","crime","thriller","action","braquage"], director: "Nicolas Winding Refn", actors: ["ryan gosling","carey mulligan"], pitch: "Cascadeur le jour, chauffeur de braquage la nuit : un thriller néon électrisant."),
        CloudVaultEntry(id: "tt3890160", type: "movie", name: "Baby Driver", orig: "Baby Driver", year: 2017, runtime: 113, rating: "7.5", lang: "en", themes: ["voiture","braquage","action","musique","crime"], director: "Edgar Wright", actors: ["ansel elgort","jamie foxx"], pitch: "Un jeune pilote de braquage synchronise chaque course-poursuite sur sa playlist."),
        CloudVaultEntry(id: "tt4495098", type: "movie", name: "Gran Turismo", orig: "Gran Turismo", year: 2023, runtime: 134, rating: "7.1", lang: "en", themes: ["voiture","sport","action","drame","histoire"], director: "Neill Blomkamp", actors: ["david harbour","orlando bloom"], pitch: "L'histoire vraie d'un joueur de Gran Turismo devenu pilote de course professionnel."),
        CloudVaultEntry(id: "tt0152930", type: "movie", name: "Taxi", orig: "Taxi", year: 1998, runtime: 89, rating: "7.0", lang: "fr", themes: ["voiture","comedie","action","classique"], director: "Gérard Pirès", actors: ["samy naceri","frederic diefenthal"], pitch: "Un chauffeur de taxi marseillais fou du volant aide un jeune inspecteur à traquer un gang de braqueurs."),
        CloudVaultEntry(id: "tt0317219", type: "movie", name: "Cars : Quatre Roues", orig: "Cars", year: 2006, runtime: 117, rating: "7.2", lang: "en", themes: ["voiture","comedie","famille","sport","aventure"], director: "John Lasseter", actors: [], pitch: "Flash McQueen, bolide de course, se perd sur la Route 66 et redécouvre l'esprit de la course."),
        // Animés de sport & cuisine & classiques thématiques
        CloudVaultEntry(id: "tt0481256", type: "series", name: "Hajime no Ippo", orig: "Fighting Spirit", year: 2000, runtime: 24, rating: "8.8", lang: "ja", themes: ["anime","boxe","sport","action","comedie"], director: "Satoshi Nishimura", actors: [], pitch: "L'animé de boxe culte : Ippo, lycéen timide, découvre la puissance de ses poings sur le ring."),
        CloudVaultEntry(id: "tt7965802", type: "series", name: "Megalo Box", orig: "Megalo Box", year: 2018, runtime: 24, rating: "7.9", lang: "ja", themes: ["anime","boxe","sport","scifi","action"], director: "You Moriyama", actors: [], pitch: "Un boxeur des bas-fonds défie l'élite de la boxe cybernétique sans exosquelette."),
        CloudVaultEntry(id: "tt1690397", type: "series", name: "Ashita no Joe", orig: "Tomorrow's Joe", year: 1970, runtime: 25, rating: "8.7", lang: "ja", themes: ["anime","boxe","sport","drame","classique"], director: "Osamu Dezaki", actors: [], pitch: "Le monument historique de l'animé de boxe des années 70 : le destin brûlant de Joe Yabuki."),
        CloudVaultEntry(id: "tt0965547", type: "series", name: "Slam Dunk", orig: "Slam Dunk", year: 1993, runtime: 24, rating: "8.7", lang: "ja", themes: ["anime","basket","sport","comedie","lycee","classique"], director: "Nobutaka Nishizawa", actors: [], pitch: "Le chef-d'œuvre absolu de l'animé de basket au lycée."),
        CloudVaultEntry(id: "tt2348803", type: "series", name: "Kuroko's Basket", orig: "Kuroko's Basketball", year: 2012, runtime: 24, rating: "8.2", lang: "ja", themes: ["anime","basket","sport","action","lycee"], director: "Shunsuke Tada", actors: [], pitch: "Le sixième homme fantôme de la Génération Miracle défie les meilleurs basketteurs du Japon."),
        CloudVaultEntry(id: "tt0294023", type: "series", name: "Captain Tsubasa (Olive et Tom)", orig: "Captain Tsubasa", year: 1983, runtime: 24, rating: "8.0", lang: "ja", themes: ["anime","foot","sport","classique"], director: "Isamu Imakake", actors: [], pitch: "L'animé de football le plus culte de l'histoire autour d'Olivier Atton."),
        CloudVaultEntry(id: "tt15222080", type: "series", name: "Blue Lock", orig: "Blue Lock", year: 2022, runtime: 24, rating: "8.2", lang: "ja", themes: ["anime","foot","sport","action","jeux_survie"], director: "Tetsuaki Watanabe", actors: [], pitch: "Trois cents jeunes attaquants enfermés dans un centre d'élite s'affrontent pour devenir le meilleur buteur."),
        CloudVaultEntry(id: "tt15792808", type: "series", name: "Ao Ashi", orig: "Aoashi", year: 2022, runtime: 24, rating: "8.2", lang: "ja", themes: ["anime","foot","sport","drame"], director: "Akira Sato", actors: [], pitch: "Un jeune footballeur instinctif intègre un grand centre de formation de Tokyo."),
        CloudVaultEntry(id: "tt3398540", type: "series", name: "Haikyu!!", orig: "Haikyuu!!", year: 2014, runtime: 24, rating: "8.7", lang: "ja", themes: ["anime","volley","sport","lycee","comedie"], director: "Susumu Mitsunaka", actors: [], pitch: "Un duo explosif redonne vie au club de volley de Karasuno dans des matchs d'une intensité folle."),
        CloudVaultEntry(id: "tt2942228", type: "series", name: "Yowamushi Pedal", orig: "Yowamushi Pedal", year: 2013, runtime: 24, rating: "7.7", lang: "ja", themes: ["anime","velo","sport","lycee"], director: "Osamu Nabeshima", actors: [], pitch: "Un lycéen otaku qui pédale 90 km par semaine rejoint le club de cyclisme sur route."),
        CloudVaultEntry(id: "tt4731072", type: "series", name: "Food Wars! Shokugeki no Soma", orig: "Food Wars: Shokugeki no Soma", year: 2015, runtime: 24, rating: "8.1", lang: "ja", themes: ["anime","cuisine","comedie","lycee"], director: "Yoshitomo Yonetani", actors: [], pitch: "Un jeune prodige de la cuisine intègre l'académie gastronomique la plus exigeante du Japon."),
        CloudVaultEntry(id: "tt0382932", type: "movie", name: "Ratatouille", orig: "Ratatouille", year: 2007, runtime: 111, rating: "8.1", lang: "en", themes: ["cuisine","comedie","famille","feelgood"], director: "Brad Bird", actors: [], pitch: "Rémy, un jeune rat doué d'un palais extraordinaire, rêve de devenir grand chef à Paris."),
        CloudVaultEntry(id: "tt14452776", type: "series", name: "The Bear", orig: "The Bear", year: 2022, runtime: 32, rating: "8.6", lang: "en", themes: ["cuisine","drame","famille"], director: "Christopher Storer", actors: ["jeremy allen white"], pitch: "Un jeune chef étoilé revient à Chicago reprendre la sandwicherie familiale."),
        CloudVaultEntry(id: "tt2883512", type: "movie", name: "Chef", orig: "Chef", year: 2014, runtime: 114, rating: "7.3", lang: "en", themes: ["cuisine","comedie","famille","feelgood"], director: "Jon Favreau", actors: ["jon favreau","scarlett johansson"], pitch: "Un chef renommé plaque son restaurant pour lancer un food truck avec son fils."),
        CloudVaultEntry(id: "tt0107290", type: "movie", name: "Jurassic Park", orig: "Jurassic Park", year: 1993, runtime: 127, rating: "8.2", lang: "en", themes: ["dinosaure","aventure","scifi","action","classique"], director: "Steven Spielberg", actors: ["sam neill","jeff goldblum"], pitch: "Un parc peuplé de véritables dinosaures clonés bascule dans la survie pure.")
    ]

    private static let cloudConceptRules: [(String, String)] = [
        ("kdrama", #"\b(k[\s-]?dramas?|coreen\w*|coree|seoul|chaebols?)\b"#),
        ("arabic", #"\b(arabes?|arabic|ramadan|egypt\w*|liban\w*|syri\w*|maroc\w*|tunis\w*|alger\w*|maghreb\w*|oriental\w*)\b"#),
        ("pdg", #"\b(pdg|patron\w*|boss|milliardair\w*|chaebols?|conglomerat\w*|entrepris\w*|dirigeant\w*|riche\w*)\b"#),
        ("famille", #"\b(famill\w*|parents?|pere|mere|frere\w*|soeur\w*|dynasti\w*)\b"#),
        ("heritage", #"\b(heritag\w*|heritier\w*|succession|testament)\b"#),
        ("boxe", #"\b(boxe\w*|ring\b|poids lourds|mma|ufc|arts? martiaux)\b"#),
        ("voiture", #"\b(voiture\w*|bagnole\w*|automobil\w*|course\w*\s*(?:de\s*voiture\w*|auto\w*|automobil\w*)|drift\w*|rallye\w*|formule\s*1|\bf1\b|pilote\w*\s*(?:de\s*course|auto)|circuit\w*\s*auto|street\s*racing|bolide\w*|tuning|karting)\b"#),
        ("moto", #"\b(motos?|motard\w*|motocycl\w*|biker\w*|superbike)\b"#),
        ("foot", #"\b(foot|football\w*|soccer|ballon rond|buteur\w*)\b"#),
        ("basket", #"\b(basket\w*|nba|dunk\w*)\b"#),
        ("volley", #"\b(volley\w*)\b"#),
        ("velo", #"\b(velo\w*|cyclism\w*|cyclist\w*|tour de france)\b"#),
        ("tennis", #"\b(tennis|raquette\w*|roland garros|wimbledon)\b"#),
        ("cuisine", #"\b(cuisin\w*|chef\w*\s*(?:cuisinier|etoile)|gastronomi\w*|restaurant\w*|patisseri\w*|food\s*truck|recette\w*)\b"#),
        ("dinosaure", #"\b(dinosaur\w*|t[\s-]?rex|jurass\w*)\b"#),
        ("vampire", #"\b(vampir\w*|dracula|nosferatu)\b"#),
        ("avion", #"\b(avion\w*|aviateur\w*|aviation|detournement d.?avion|pilote d.?avion|aeroport)\b"#),
        ("chien", #"\b(chiens?|chiot\w*|canin\w*)\b"#),
        ("echecs", #"\b(echecs|joueur d.?echecs|echiquier)\b"#),
        ("musique", #"\b(musiqu\w*|musicien\w*|chanteur\w*|chanteus\w*|rock\b|jazz\b|piano|guitar\w*|orchestr\w*|concert\w*)\b"#),
        ("medecin", #"\b(medecin\w*|docteur\w*|hopital|hopitaux|chirurgien\w*|medical\w*|urgences)\b"#),
        ("avocat", #"\b(avocat\w*|tribunal|proces|juridique|procureur\w*|juge\w*)\b"#),
        ("pompier", #"\b(pompier\w*|sapeur\w*|incendi\w*)\b"#),
        ("timetravel", #"\b(voyag\w* dans le temps|voyage temporel|boucle temporell\w*|temporel\w*|retour dans le passe)\b"#),
        ("voiture_temps", #"\b(delorean)\b"#),
        ("jeux_survie", #"\b(jeux? pour enfants?|jeux? d.?enfants?|jeux? de survie|jeu mortel|jeux? mortels?|un deux trois soleil|battle royale|squid game)\b"#),
        ("shonen_cosmique", #"\b(rayons? laser\w*|destruction de planete\w*|detrui\w* des? planete\w*|cheveux jaunes?|cheveux dores?|super saiyan\w*|kamehameha|transformation\w* cheveux)\b"#),
        ("anime", #"\b(dessins? animes?|animes?|mangas?|ghibli|shonen|seinen|animation\s*japonaise|serie\s*d.?animation|film\s*d.?animation|cartoon\w*)\b"#),
        ("yakuza", #"\b(yakuzas?|pegr\w* japonais\w*)\b"#),
        ("mafia", #"\b(mafia\w*|mafieux|gangster\w*|parrain\w*|camorra|pegr\w*)\b"#),
        ("superhero", #"\b(super[\s-]?heros?|superhero\w*|marvel|dc comics|batman|spider[\s-]?man|avengers)\b"#),
        ("braquage", #"\b(braquag\w*|braqueur\w*|casse\b|cambriolag\w*|heist|banque)\b"#),
        ("reve", #"\b(reves?|reveur\w*|subconscient|sommeil)\b"#),
        ("espace", #"\b(espac\w*|spatial\w*|astronaut\w*|planete\w*|galaxi\w*|mars|vaisseau\w*)\b"#),
        ("prison", #"\b(prison\w*|evasion\w*|detenu\w*|alcatraz)\b"#),
        ("horreur", #"\b(horreur|epouvant\w*|flippant\w*|terrifiant\w*|fantome\w*|demon\w*)\b"#)
    ]

    // UNIQUEMENT de vrais SUJETS (JAMAIS les formats "anime" ou "kdrama" !)
    private static let cloudSpecificConcepts: Set<String> = [
        "boxe","voiture","moto","foot","basket","volley","velo","tennis","cuisine","dinosaure",
        "vampire","avion","chien","echecs","musique","medecin","avocat","pompier",
        "timetravel","voiture_temps","jeux_survie","shonen_cosmique","pdg","famille",
        "heritage","yakuza","mafia","superhero","braquage","reve","espace","prison","horreur"
    ]

    // Verrou thématique strict FR+EN vérifié UNIQUEMENT sur les VRAIES métadonnées (titre + synopsis réel — JAMAIS la 'reason' du LLM)
    private static let themeVerifyPatterns: [String: String] = [
        "boxe": #"\b(boxe\w*|boxing|boxer\w*|prize\s?fight\w*|ring\b|heavyweight|poids lourds|mma\b|ufc\b|cage fight\w*|kickbox\w*|rocky\b|balboa|creed\b|lamotta|raging bull|muhammad ali|tyson|k\.o\.|ippo|megalo box|ashita no joe)\b"#,
        "voiture": #"\b(voiture\w*|car\b|cars\b|racing|racer|race\b|course\w*|drift\w*|street racing|rally\w*|rallye|formula|formule|f1\b|driver|pilote|motorsport|automobile|initial d|wangan|mf ghost|capeta|overtake|cyber formula|ex[\s-]?driver|speed racer|redline|igpx|fast\s*&?\s*furious|ford v ferrari|le mans|rush\b|gran turismo|taxi\b|baby driver|drive\b|kart\w*|circuit|volant|bolide|supercar|gt86|ae86|mach 5|nascar)\b"#,
        "moto": #"\b(moto\w*|motorcycle|motorbike|biker|superbike|sons of anarchy|akira|bakuon)\b"#,
        "foot": #"\b(foot\w*|soccer|tsubasa|olive et tom|blue lock|ao ashi|aoashi|inazuma|ballon|buteur|striker|goalkeeper|ted lasso)\b"#,
        "basket": #"\b(basket\w*|nba|slam dunk|kuroko|dunk|hoops|space jam|coach carter)\b"#,
        "volley": #"\b(volley\w*|haikyu\w*|karasuno)\b"#,
        "velo": #"\b(velo\w*|cycl\w*|bicycle|bike|yowamushi pedal|tour de france)\b"#,
        "tennis": #"\b(tennis|prince of tennis|challengers|king richard|wimbledon|roland garros|match point)\b"#,
        "cuisine": #"\b(cuisin\w*|cook\w*|chef\b|culinar\w*|gastronom\w*|restaurant\w*|food wars|shokugeki|ratatouille|the bear|burnt|boiling point|patisser\w*|food truck|kitchen|bistrot)\b"#,
        "dinosaure": #"\b(dinosaur\w*|jurassic|t[\s-]?rex|raptor|prehistor\w*)\b"#,
        "vampire": #"\b(vampir\w*|dracula|nosferatu|blade\b|hellsing|castlevania|underworld|twilight|buffy)\b"#,
        "avion": #"\b(avion\w*|airplane|plane\b|aircraft|aviation|flight|hijack|pilot\w*|air force|top gun|sully|non-stop|flightplan|porco rosso)\b"#,
        "chien": #"\b(chien\w*|dog\b|dogs\b|puppy|canin\w*|hachi|hatchi|marley|beethoven|lassie|belle et sebastien)\b"#,
        "echecs": #"\b(echec\w*|chess|queen.?s gambit|jeu de la dame|bobby fischer|grandmaster)\b"#,
        "musique": #"\b(musiqu\w*|music\w*|singer|chanteur|chanteuse|band\b|rock\b|jazz\b|piano|guitar|orchestr|concert|whiplash|bocchi|k-on|beck|nana|your lie in april)\b"#,
        "medecin": #"\b(medecin\w*|doctor|docteur|hospital|hopital|medical|surgeon|chirurg\w*|grey.?s anatomy|dr house|good doctor|urgences|scrubs|black jack)\b"#,
        "avocat": #"\b(avocat\w*|lawyer|attorney|courtroom|trial|proces|tribunal|suits|better call saul|daredevil|ace attorney|lincoln lawyer|juridique)\b"#,
        "pompier": #"\b(pompier\w*|firefighter|fireman|firemen|backdraft|fire force|chicago fire|incendie)\b"#,
        "timetravel": #"\b(time travel\w*|voyag\w* dans le temps|voyage temporel|time machine|time loop|boucle temporell\w*|delorean|paradox\w*|back to the future|retour vers le futur|terminator|steins;gate|erased|sent back in time|renvoye dans le passe)\b"#,
        "voiture_temps": #"\b(delorean|back to the future|retour vers le futur|voiture\w*|car\b|time machine)\b"#,
        "jeux_survie": #"\b(squid game|battle royale|hunger games|alice in borderland|liar game|pyramid game|the 8 show|night has come|survival game|death game|jeux? mortels?|jeux? de survie|jeux? d.?enfants?|children.?s games?)\b"#,
        "shonen_cosmique": #"\b(dragon ball|saiyan|goku|vegeta|saint seiya|zodiaque|yu yu hakusho|hunter x hunter|one punch man|naruto|bleach|sonic x|kamehameha|cosmos|ki\b|nen\b|shinigami|super pouvoir\w*|energy beam|planete)\b"#,
        "anime": #"\b(anime|animat\w*|dessin anime|manga|shonen|seinen|ghibli|cartoon|dragon ball|naruto|bleach|one piece|hunter x hunter|cowboy bebop|satoshi kon|initial d|wangan|mf ghost|capeta|overtake|cyber formula|ex[\s-]?driver|speed racer|redline|igpx|slam dunk|kuroko|tsubasa|blue lock|aoashi|haikyu|ippo|megalo box|shokugeki|food wars|yowamushi)\b"#,
        "pdg": #"\b(pdg|ceo\b|chaebol|milliardair\w*|billionaire|conglomerat\w*|tycoon|empire familial|patron\w*|heritier\w*|heir\b|executive|corporation|entreprise|boss\b|hotelier|riche\w*|wealthy)\b"#,
        "famille": #"\b(famill\w*|family|pere|mere|father|mother|frere\w*|soeur\w*|brother|sister|fils\b|fille\b|son\b|daughter|dynasti\w*|parents?|mariage|heritier\w*|heir)\b"#,
        "heritage": #"\b(heritag\w*|heritier\w*|heir\b|inheritance|succession|testament|dynasti\w*|fortune)\b"#,
        "yakuza": #"\b(yakuza|gokudo|triade?\w*|mafia japonaise|japanese mob|clan\b|tokyo|osaka|shinjuku|okinawa|kitano|miike)\b"#,
        "mafia": #"\b(mafia|mafieux|mob\b|mobster|gangster|cosa nostra|camorra|parrain|godfather|corleone|cartel|syndicat du crime|crime family|pegre|soprano|peaky blinders|scarface|affranchis|goodfellas|casino|donnie brasco)\b"#,
        "superhero": #"\b(super[\s-]?heros?|superhero|batman|joker|gotham|spider[\s-]?man|marvel|dc comics|avengers|wolverine|logan|x-men|watchmen|daredevil|invincible|the boys|superman|iron man|justicier|vigilante|mutant|superpouvoir|one punch)\b"#,
        "braquage": #"\b(heist|braquag\w*|braqueur\w*|bank rob\w*|robbery|casse\b|cambriolag\w*|voleur\w*|thief|thieves|ocean.?s|casa de papel|lupin|vault|coffre-fort|inception)\b"#,
        "reve": #"\b(dream\w*|reve\w*|subconscient|subconscious|inception|sommeil|sleep|nightmare|cauchemar|paprika)\b"#,
        "espace": #"\b(space\b|espace|spatial\w*|astronaut\w*|spaceship|vaisseau|planete?\w*|planet\w*|galax\w*|mars\b|moon\b|lune|interstellar|alien|nostromo|cosmos|orbit\w*)\b"#,
        "prison": #"\b(prison\w*|jail|inmate|detenu\w*|penitentiar\w*|alcatraz|shawshank|evasion|escape from|cellule|barreau\w*|carceral)\b"#,
        "horreur": #"\b(horror|horreur|epouvant\w*|terror|terreur|ghost|fantome|demon|haunted|hant\w*|slasher|vampire|zombie|possession|exorcis\w*|monster|monstre|evil|malefique|cauchemar|nightmare|surnaturel|supernatural)\b"#
    ]

    private struct CloudResolvedCandidate {
        let alt: CinephileAlternative
        let origTitle: String
        let realOverview: String
        let fromVault: Bool
        let vaultThemes: Set<String>
        let rank: Int
    }

    private static func titlesStrictlyMatch(_ candName: String, origTitle: String, titleFr: String) -> Bool {
        let cn = normTitle(candName)
        guard cn.count >= 2 else { return false }
        let tOrig = normTitle(origTitle)
        let tFr = normTitle(titleFr)
        let targets = [tOrig, tFr].filter { $0.count >= 2 }
        guard !targets.isEmpty else { return false }
        for t in targets {
            if cn == t { return true }
            if min(cn.count, t.count) >= 5 && (cn.hasPrefix(t) || t.hasPrefix(cn)) { return true }
        }
        return false
    }

    private static func passesStrictThemeGate(_ cand: CloudResolvedCandidate, subjectConcepts: [String], wantsAnime: Bool, unmatchedClues: [String], actors: [String]) -> Bool {
        if cand.fromVault {
            if wantsAnime && !cand.vaultThemes.contains("anime") { return false }
            if !subjectConcepts.isEmpty {
                let req = subjectConcepts.count <= 2 ? subjectConcepts.count : 2
                var hits = 0
                for tag in subjectConcepts where cand.vaultThemes.contains(tag) { hits += 1 }
                if hits < req { return false }
            }
            return true
        }
        let gStr = (cand.alt.preview.genres ?? []).joined(separator: " ")
        let blob = fold("\(cand.alt.preview.name) \(cand.origTitle) \(cand.realOverview) \(gStr)")
        guard blob.count >= 3 else { return false }
        if wantsAnime {
            let gLow = fold(gStr)
            let isAnim = gLow.contains("animat") || gLow.contains("anime") || (themeVerifyPatterns["anime"].map { blob.range(of: $0, options: .regularExpression) != nil } ?? false)
            if !isAnim { return false }
        }
        if !subjectConcepts.isEmpty {
            let req = subjectConcepts.count <= 2 ? subjectConcepts.count : 2
            var matched = 0
            for tag in subjectConcepts {
                if let pat = themeVerifyPatterns[tag], blob.range(of: pat, options: .regularExpression) != nil {
                    matched += 1
                }
            }
            if matched < req { return false }
        }
        if subjectConcepts.isEmpty && actors.isEmpty && !unmatchedClues.isEmpty {
            var anyClue = false
            for w in unmatchedClues where w.count >= 3 {
                if blob.contains(w) { anyClue = true; break }
            }
            if !anyClue { return false }
        }
        return true
    }

    private static func isFollowUpNextQuery(_ q: String) -> Bool {
        let f = fold(q)
        guard f.count < 48 else { return false }
        return f.range(of: #"^(un autre|une autre|autre|suivant|prochain|encore un|autre proposition|autre chose|pas celui|pas celle|deja vu|change)$"#, options: .regularExpression) != nil
    }

    private final class FrontierLlmPoolState: @unchecked Sendable {
        struct Provider {
            let id: String
            let url: String
            let model: String
            let jsonMode: Bool
            var cooldownUntil: Date
        }
        private let lock = NSLock()
        private var providers: [Provider] = [
            Provider(id: "mistral32", url: "https://mistral-small-3-2-24b-instruct-2506.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", model: "Mistral-Small-3.2-24B-Instruct-2506", jsonMode: false, cooldownUntil: .distantPast),
            Provider(id: "llama70b", url: "https://llama-3-3-70b-instruct.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", model: "Meta-Llama-3_3-70B-Instruct", jsonMode: false, cooldownUntil: .distantPast),
            Provider(id: "gpt120b", url: "https://gpt-oss-120b.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", model: "gpt-oss-120b", jsonMode: false, cooldownUntil: .distantPast),
            Provider(id: "deepseek", url: "https://oai.endpoints.kepler.ai.cloud.ovh.net/v1/chat/completions", model: "DeepSeek-V4.1-Flash-1017", jsonMode: false, cooldownUntil: .distantPast),
            Provider(id: "nemotron30b", url: "https://nemotron3-omni-30b.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", model: "nemotron3-omni-30b", jsonMode: false, cooldownUntil: .distantPast),
            Provider(id: "gpt20b", url: "https://gpt-oss-20b.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", model: "gpt-oss-20b", jsonMode: false, cooldownUntil: .distantPast),
            Provider(id: "gemma4", url: "https://gemma-4-26b-a4b.endpoints.kepler.ai.cloud.ovh.net/api/openai_compat/v1/chat/completions", model: "gemma-4-26b-a4b", jsonMode: false, cooldownUntil: .distantPast),
            Provider(id: "pollinations", url: "https://text.pollinations.ai/openai", model: "openai", jsonMode: true, cooldownUntil: .distantPast)
        ]
        private var rrIdx: Int = 0
        private var cache: [String: (ts: Date, data: Data)] = [:]

        func snapshotProviders() -> (start: Int, list: [Provider]) {
            lock.lock()
            defer { lock.unlock() }
            return (rrIdx, providers)
        }
        func markSuccess(index: Int) {
            lock.lock()
            defer { lock.unlock() }
            if !providers.isEmpty { rrIdx = (index + 1) % providers.count }
        }
        func markCooldown(index: Int, seconds: TimeInterval) {
            lock.lock()
            defer { lock.unlock() }
            if providers.indices.contains(index) {
                providers[index].cooldownUntil = Date().addingTimeInterval(seconds)
            }
        }
        func getCached(_ key: String) -> Data? {
            lock.lock()
            defer { lock.unlock() }
            guard let hit = cache[key], Date().timeIntervalSince(hit.ts) < 1200 else { return nil }
            return hit.data
        }
        func putCached(_ key: String, data: Data) {
            lock.lock()
            defer { lock.unlock() }
            if cache.count > 40 { cache.removeAll() }
            cache[key] = (Date(), data)
        }
    }

    private static let llmPoolState = FrontierLlmPoolState()

    private static func extractJsonDictionary(from raw: String) -> [String: Any]? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: #"^```(?:json)?\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*```$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let d = s.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            return obj
        }
        if let firstBrace = s.firstIndex(of: "{"), let lastBrace = s.lastIndex(of: "}"), firstBrace < lastBrace {
            let sub = String(s[firstBrace...lastBrace])
            if let d = sub.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                return obj
            }
        }
        return nil
    }

    private static func callFrontierLlmPool(rawQuery: String, excludedTitles: Set<String>) async -> [String: Any]? {
        let cleanQ = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQ.isEmpty else { return nil }
        let exclList = Array(excludedTitles.prefix(12))
        let ck = "\(fold(cleanQ))|\(exclList.prefix(6).joined(separator: ","))"
        if let cachedData = llmPoolState.getCached(ck),
           let cachedObj = try? JSONSerialization.jsonObject(with: cachedData) as? [String: Any] {
            return cachedObj
        }
        let userPrompt = exclList.isEmpty
            ? cleanQ
            : "\(cleanQ)\n(Ne propose PAS ces titres déjà vus/proposés : \(exclList.joined(separator: ", ")))"

        func tryPoolOnce() async -> [String: Any]? {
            let snap = llmPoolState.snapshotProviders()
            let n = snap.list.count
            for step in 0..<n {
                let idx = (snap.start + step) % n
                let prov = snap.list[idx]
                if Date() < prov.cooldownUntil { continue }
                guard let url = URL(string: prov.url) else { continue }
                var bodyObj: [String: Any] = [
                    "model": prov.model,
                    "temperature": 0.15,
                    "max_tokens": 1300,
                    "messages": [
                        ["role": "system", "content": cinechatSystemPrompt],
                        ["role": "user", "content": userPrompt]
                    ]
                ]
                if prov.jsonMode { bodyObj["response_format"] = ["type": "json_object"] }
                guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else { continue }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = 15.0
                req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                req.setValue("PirateFlix-Apple/7.2", forHTTPHeaderField: "User-Agent")
                req.httpBody = bodyData
                do {
                    let (data, resp) = try await URLSession.shared.data(for: req)
                    guard let http = resp as? HTTPURLResponse else {
                        llmPoolState.markCooldown(index: idx, seconds: 20)
                        continue
                    }
                    if http.statusCode == 401 || http.statusCode == 402 || http.statusCode == 429 || http.statusCode >= 500 {
                        let errStr = String(data: data, encoding: .utf8) ?? ""
                        var waitSec: TimeInterval = (http.statusCode == 429) ? 65 : 25
                        if let m = firstMatch(#"retry\s+after\s+(\d+)s"#, in: errStr.lowercased()), let sVal = Double(m[1]) {
                            waitSec = sVal + 2
                        }
                        llmPoolState.markCooldown(index: idx, seconds: waitSec)
                        continue
                    }
                    if (200...299).contains(http.statusCode),
                       let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let choices = root["choices"] as? [[String: Any]],
                       let msg = choices.first?["message"] as? [String: Any] {
                        let rawContent = ((msg["content"] as? String)?.isEmpty == false ? (msg["content"] as? String) : (msg["reasoning_content"] as? String)) ?? ""
                        if let parsed = extractJsonDictionary(from: rawContent),
                           let arr = parsed["results"] as? [[String: Any]], !arr.isEmpty {
                            llmPoolState.markSuccess(index: idx)
                            if let enc = try? JSONSerialization.data(withJSONObject: parsed) {
                                llmPoolState.putCached(ck, data: enc)
                            }
                            return parsed
                        }
                    }
                    llmPoolState.markCooldown(index: idx, seconds: 20)
                } catch {
                    llmPoolState.markCooldown(index: idx, seconds: 20)
                }
            }
            return nil
        }

        if let first = await tryPoolOnce() { return first }
        let snapAfter = llmPoolState.snapshotProviders()
        let soonest = snapAfter.list.map { max(0.0, $0.cooldownUntil.timeIntervalSinceNow) }.min() ?? 999.0
        if soonest > 0.0 && soonest <= 46.0 {
            try? await Task.sleep(nanoseconds: UInt64((soonest + 0.3) * 1_000_000_000.0))
            return await tryPoolOnce()
        }
        return nil
    }

    private static func extractCloudYearWindow(_ qf: String) -> (Int?, Int?, Int?) {
        if let m = firstMatch(#"annees?\s*(50|60|70|80|90)\s*(?:[-–/]|et|ou|a)\s*(50|60|70|80|90)"#, in: qf),
           let d1 = Int(m[1]), let d2 = Int(m[2]) {
            return (min(1900 + d1, 1900 + d2), max(1900 + d1, 1900 + d2) + 9, nil)
        }
        if let m = firstMatch(#"entre\s*(19\d{2}|20\d{2})\s*et\s*(19\d{2}|20\d{2})"#, in: qf),
           let y1 = Int(m[1]), let y2 = Int(m[2]) {
            return (min(y1, y2), max(y1, y2), (y1 + y2) / 2)
        }
        if let m = firstMatch(#"annees?\s*(50|60|70|80|90|2000|2010|2020)"#, in: qf), let v = Int(m[1]) {
            let base = v < 100 ? (1900 + v) : v
            return (base, base + 9, nil)
        }
        if let m = firstMatch(#"(?:vers|autour de|environ|en|de)\s*(19\d{2}|20\d{2})\b"#, in: qf), let ty = Int(m[1]) {
            return (ty - 2, ty + 2, ty)
        }
        if let m = firstMatch(#"\b(19[3-9]\d|20[0-2]\d)\b"#, in: qf), let ty = Int(m[1]) {
            return (ty - 1, ty + 1, ty)
        }
        return (nil, nil, nil)
    }

    private static func resolveCloudLlmItem(_ o: [String: Any], apiKey: String?, rank: Int) async -> CloudResolvedCandidate? {
        let titleFr = ((o["title_fr"] as? String)?.isEmpty == false ? (o["title_fr"] as! String) : (o["original_title"] as? String ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
        let orig = ((o["original_title"] as? String)?.isEmpty == false ? (o["original_title"] as! String) : titleFr).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titleFr.isEmpty || !orig.isEmpty else { return nil }
        let mtype = ((o["media_type"] as? String)?.lowercased() == "tv") ? "series" : "movie"
        let targetY = (o["year"] as? Int) ?? 0
        let reason = (o["reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let ntFr = normTitle(titleFr), ntOrig = normTitle(orig)

        if let v = cloudEncyclopedicVault.first(where: { (normTitle($0.name) == ntFr || normTitle($0.orig) == ntOrig) && (targetY == 0 || abs($0.year - targetY) <= 2) }) {
            let meta = MetaPreview(
                id: v.id, type: v.type, name: titleFr.isEmpty ? v.name : titleFr,
                poster: "https://images.metahub.space/poster/medium/\(v.id)/img",
                background: "https://images.metahub.space/background/medium/\(v.id)/img",
                description: reason.isEmpty ? v.pitch : reason, releaseInfo: String(v.year), imdbRating: v.rating, genres: nil
            )
            return CloudResolvedCandidate(
                alt: CinephileAlternative(preview: meta, runtimeMinutes: v.runtime, pitch: reason.isEmpty ? v.pitch : reason),
                origTitle: v.orig,
                realOverview: v.pitch,
                fromVault: true,
                vaultThemes: v.themes,
                rank: rank
            )
        }
        let tryTypes = (mtype == "series") ? ["series", "movie"] : ["movie", "series"]
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !key.isEmpty {
            for tTry in tryTypes {
                let ep = (tTry == "series") ? "tv" : "movie"
                let yrP = targetY > 0 ? "&\(ep == "tv" ? "first_air_date_year" : "year")=\(targetY)" : ""
                for qTry in Array(Set([orig, titleFr].filter { !$0.isEmpty })) {
                    guard let qEnc = qTry.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { continue }
                    let list = parseTmdbSimple(await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/search/\(ep)?api_key=\(key)&language=fr-FR&query=\(qEnc)\(yrP)"), type: tTry)
                    for item in list {
                        let ry = Int(firstMatch(#"\d{4}"#, in: item.releaseInfo ?? "")?.first ?? "") ?? 0
                        let yOk = targetY == 0 || ry == 0 || abs(ry - targetY) <= 3
                        if yOk && titlesStrictlyMatch(item.name, origTitle: orig, titleFr: titleFr) {
                            let realOv = item.description ?? ""
                            let p = reason.isEmpty ? realOv : reason
                            return CloudResolvedCandidate(
                                alt: CinephileAlternative(preview: item, runtimeMinutes: 0, pitch: p),
                                origTitle: orig,
                                realOverview: realOv,
                                fromVault: false,
                                vaultThemes: [],
                                rank: rank
                            )
                        }
                    }
                }
            }
        }
        for tTry in tryTypes {
            for qTry in Array(Set([orig, titleFr].filter { !$0.isEmpty })) {
                guard let enc = qTry.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { continue }
                let metas = parseCinemeta(await StremioClient.shared.fetchRawString("https://v3-cinemeta.strem.io/catalog/\(tTry)/top/search=\(enc).json"), type: tTry).prefix(10)
                var best: MetaPreview? = nil
                for m in metas {
                    let ry = Int(firstMatch(#"\d{4}"#, in: m.releaseInfo ?? "")?.first ?? "") ?? 0
                    let yOk = targetY == 0 || ry == 0 || abs(ry - targetY) <= 3
                    if yOk && titlesStrictlyMatch(m.name, origTitle: orig, titleFr: titleFr) {
                        best = m
                        break
                    }
                }
                if let best, best.id.hasPrefix("tt") {
                    let realOv = best.description ?? ""
                    let meta = MetaPreview(
                        id: best.id, type: tTry, name: titleFr.isEmpty ? best.name : titleFr,
                        poster: best.poster, background: best.background,
                        description: reason.isEmpty ? realOv : reason,
                        releaseInfo: best.releaseInfo ?? (targetY > 0 ? String(targetY) : nil),
                        imdbRating: best.imdbRating, genres: best.genres
                    )
                    return CloudResolvedCandidate(
                        alt: CinephileAlternative(preview: meta, runtimeMinutes: 0, pitch: reason.isEmpty ? realOv : reason),
                        origTitle: orig,
                        realOverview: realOv,
                        fromVault: false,
                        vaultThemes: [],
                        rank: rank
                    )
                }
            }
        }
        return nil
    }

    private static func callCloudDirectCinechatBrain(
        ctx: CinephileQueryContext,
        apiKey: String?,
        excludedIds: Set<String>,
        excludedTitles: Set<String>,
        summary: String,
        isExcl: (String, String, String) -> Bool
    ) async -> CinephileRecommendationResult? {
        // TOUJOURS prioriser ctx.topicQuery quand ctx.lastQuery est "Un autre" / "Suivant" !
        let rawSrc = isFollowUpNextQuery(ctx.lastQuery) ? ctx.topicQuery : (ctx.topicQuery.isEmpty ? ctx.lastQuery : ctx.topicQuery)
        let rawQ = rawSrc.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawQ.isEmpty else { return nil }
        let qf = fold(rawQ)

        // 1) Analyse sémantique AVANT tout appel LLM : séparation stricte FORMAT vs SUJET !
        let wantsMovieW = qf.range(of: #"\b(film|films|long[- ]metrage)\b"#, options: .regularExpression) != nil
        let wantsSeriesW = qf.range(of: #"\b(serie|series|mini[- ]serie|episodes?|saisons?|dramas?|dessins? animes?|animes?|shonen|animation)\b"#, options: .regularExpression) != nil
        let mentionsKdrama = qf.range(of: #"\b(k[\s-]?dramas?|drama\w* coreen\w*)\b"#, options: .regularExpression) != nil
        let hybridBoth = (wantsMovieW && mentionsKdrama) || (!wantsMovieW && !wantsSeriesW && !ctx.explicitType)
        let mediaType: String = {
            if wantsSeriesW && !wantsMovieW { return "series" }
            if wantsMovieW && !wantsSeriesW && !mentionsKdrama { return "movie" }
            if mentionsKdrama { return "series" }
            return ctx.type
        }()
        var concepts: [String] = []
        for (tag, pat) in cloudConceptRules {
            if qf.range(of: pat, options: .regularExpression) != nil {
                concepts.append(tag)
            }
        }
        let wantsAnime = concepts.contains("anime") || qf.range(of: #"\b(animation|anime|animes|manga|dessin anime)\b"#, options: .regularExpression) != nil
        var subjectConcepts: [String] = []
        for c in concepts where cloudSpecificConcepts.contains(c) {
            subjectConcepts.append(c)
        }
        if subjectConcepts.contains("voiture") && subjectConcepts.contains("timetravel") {
            subjectConcepts.removeAll { $0 == "voiture" }
            if !subjectConcepts.contains("voiture_temps") { subjectConcepts.append("voiture_temps") }
        }
        let requiredSubjects = subjectConcepts.count <= 2 ? subjectConcepts.count : 2
        let originLang: String = {
            if qf.range(of: #"\b(k[\s-]?dramas?|coreen\w*|coree|chaebols?)\b"#, options: .regularExpression) != nil { return "ko" }
            if qf.range(of: #"\b(japonais\w*|japon|animes?|mangas?|yakuzas?|samourais?|ghibli)\b"#, options: .regularExpression) != nil { return "ja" }
            if qf.range(of: #"\b(francais\w*|france)\b"#, options: .regularExpression) != nil { return "fr" }
            if qf.range(of: #"\b(americain\w*|etats[\s-]?unis|hollywood|britannique\w*)\b"#, options: .regularExpression) != nil { return "en" }
            return ""
        }()
        let (minYr, maxYr, targetYr) = extractCloudYearWindow(qf)
        var actorSet = Set<String>()
        for v in cloudEncyclopedicVault {
            for a in v.actors where a.count >= 5 && qf.contains(a) {
                actorSet.insert(a)
            }
        }
        let actors = Array(actorSet.prefix(2))
        let formatIgnoreWords: Set<String> = ["animation","anime","animes","dessin","dessins","japonais","japonaise","japon","coreen","coreenne","coree","francais","francaise","americain","americaine","serie","series","film","films","drama","dramas","kdrama","manga","mangas","classique","classiques","recent","recente","niche","acteur","actrice","annees","annee","histoire","genre","style","truc","chose","quelque","cherche","voudrais","regarder","propose","trouve"]
        var unmatchedFr: [String] = []
        for rawKw in ctx.freeKeywords {
            let w = fold(rawKw)
            if w.count < 4 || formatIgnoreWords.contains(w) { continue }
            var inActor = false
            for a in actors where a.contains(w) { inActor = true; break }
            if inActor { continue }
            var inConcept = false
            for (_, pat) in cloudConceptRules {
                if w.range(of: pat, options: .regularExpression) != nil { inConcept = true; break }
            }
            if !inConcept { unmatchedFr.append(w) }
        }

        func yearBonus(_ yr: Int, strongTheme: Bool) -> Double {
            guard yr > 0, (targetYr != nil || minYr != nil) else { return 0 }
            if let ty = targetYr, yr == ty { return 135 }
            if let ty = targetYr, abs(yr - ty) == 1 { return 100 }
            if let lo = minYr, let hi = maxYr, yr >= lo && yr <= hi { return 85 }
            if let lo = minYr, let hi = maxYr, yr >= lo - 6 && yr <= hi + 6 { return strongTheme ? 25 : -20 }
            if let ty = targetYr, abs(yr - ty) <= 6 { return strongTheme ? 35 : 10 }
            return strongTheme ? -25 : -95
        }

        var scored: [(Double, CinephileAlternative)] = []
        var llmInterp = ""
        var llmHitCount = 0

        // A) PRIORITÉ ABSOLUE : POOL MULTI-LLM FRONTIÈRE (8 modèles 24B–120B gratuits, 100 % Cloud 24h/24) !
        if rawQ.count >= 4,
           let parsed = await callFrontierLlmPool(rawQuery: rawQ, excludedTitles: excludedTitles),
           let arr = parsed["results"] as? [[String: Any]], !arr.isEmpty {
            llmInterp = (parsed["interpretation"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            for (idx, o) in arr.prefix(14).enumerated() {
                if let cand = await resolveCloudLlmItem(o, apiKey: apiKey, rank: idx + 1),
                   !isExcl(cand.alt.preview.id, cand.alt.preview.type, cand.alt.preview.name) {
                    var sc = 460.0 - min(180.0, Double(cand.rank - 1) * 14.0)
                    if !hybridBoth { sc += (cand.alt.preview.type == mediaType ? 45.0 : -25.0) }
                    if wantsAnime {
                        let gLow = fold("\((cand.alt.preview.genres ?? []).joined(separator: " ")) \(cand.alt.pitch)")
                        if gLow.contains("anim") || gLow.contains("manga") || gLow.contains("shonen") { sc += 30.0 }
                    }
                    scored.append((sc, cand.alt))
                    llmHitCount += 1
                }
            }
        }

        // B) Coffre encyclopédique vérifié (uniquement en complément ou si les 8 LLM Cloud sont tous indisponibles)
        if llmHitCount < 4 {
            for v in cloudEncyclopedicVault {
                if isExcl(v.id, v.type, v.name) { continue }
                var actorHits = 0
                for a in actors {
                    if v.actors.contains(where: { $0.contains(a) }) || fold(v.director).contains(a) {
                        actorHits += 1
                    }
                }
                if !actors.isEmpty && actorHits < actors.count { continue }
                let originOk = originLang.isEmpty || v.lang == originLang
                let allowAsia = originLang == "ko" && subjectConcepts.contains("jeux_survie") && v.themes.contains("jeux_survie")
                if ["ko","ja","fr"].contains(originLang) && !originOk && !allowAsia { continue }
                if wantsAnime && !v.themes.contains("anime") { continue }
                var ovAll = 0
                for c in concepts where v.themes.contains(c) { ovAll += 1 }
                var ovSpec = 0
                for c in subjectConcepts where v.themes.contains(c) { ovSpec += 1 }
                let vBlob = fold("\(v.name) \(v.orig) \(v.pitch)")
                let vWords = Set(vBlob.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 4 })
                var unmHits = 0
                for w in unmatchedFr where w.count >= 4 && vWords.contains(w) { unmHits += 1 }
                if actors.isEmpty {
                    if !subjectConcepts.isEmpty && ovSpec < requiredSubjects { continue }
                    if subjectConcepts.isEmpty && !unmatchedFr.isEmpty && unmHits == 0 { continue }
                    if subjectConcepts.isEmpty && unmatchedFr.isEmpty && ovAll == 0 && !( !originLang.isEmpty && originOk ) { continue }
                }
                var sc = 110.0 + Double(actorHits) * 190.0 + Double(ovSpec) * 115.0 + Double(ovAll) * 35.0 + Double(unmHits) * 120.0 + yearBonus(v.year, strongTheme: ovSpec > 0 || unmHits > 0)
                if !subjectConcepts.isEmpty && ovSpec == subjectConcepts.count { sc += 140.0 }
                if !originLang.isEmpty && originOk { sc += 65.0 }
                else if originLang.isEmpty && (v.themes.contains("kdrama") || v.lang == "ko" || v.lang == "zh") && !v.themes.contains("jeux_survie") { sc -= 75.0 }
                if !hybridBoth { sc += (v.type == mediaType ? 45.0 : -35.0) }
                if let mr = ctx.maxRuntime, v.runtime > 0 { sc += (v.runtime <= mr ? 20.0 : -40.0) }
                sc += (Double(v.rating) ?? 7.0) * 3.0
                let meta = MetaPreview(
                    id: v.id, type: v.type, name: v.name,
                    poster: "https://images.metahub.space/poster/medium/\(v.id)/img",
                    background: "https://images.metahub.space/background/medium/\(v.id)/img",
                    description: v.pitch, releaseInfo: String(v.year), imdbRating: v.rating, genres: nil
                )
                scored.append((sc, CinephileAlternative(preview: meta, runtimeMinutes: v.runtime, pitch: v.pitch)))
            }
        }

        // C) Complément Wikipédia FR Cloud si 0 résultat LLM et < 4 résultats
        if llmHitCount == 0 && scored.count < 4 && (!unmatchedFr.isEmpty || !subjectConcepts.isEmpty) {
            let parts = (wantsAnime ? ["anime"] : []) + Array((unmatchedFr + subjectConcepts).prefix(4))
            let wQuery = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            let wikiItems = wQuery.isEmpty ? [] : await searchWikipediaFrImdb(wQuery, wantType: mediaType)
            for w in wikiItems where !isExcl(w.id, w.type, w.name) {
                let cand = CloudResolvedCandidate(
                    alt: CinephileAlternative(preview: w, runtimeMinutes: 0, pitch: buildPitch(preview: w, runtime: 0, ctx: ctx)),
                    origTitle: w.name,
                    realOverview: w.description ?? "",
                    fromVault: false,
                    vaultThemes: [],
                    rank: 20
                )
                if !passesStrictThemeGate(cand, subjectConcepts: subjectConcepts, wantsAnime: wantsAnime, unmatchedClues: unmatchedFr, actors: actors) { continue }
                scored.append((95.0, cand.alt))
            }
        }

        guard !scored.isEmpty else { return nil }
        scored.sort { $0.0 > $1.0 }
        let topSc = scored[0].0
        let minKeep = max(85.0, topSc * 0.45)
        var seenIds = Set<String>(), seenNt = Set<String>()
        var unique: [CinephileAlternative] = []
        for (scVal, alt) in scored {
            if unique.count >= 6 && scVal < minKeep { break }
            let nt = normTitle(alt.preview.name)
            guard seenIds.insert(alt.preview.id).inserted && (nt.isEmpty || seenNt.insert(nt).inserted) else { continue }
            unique.append(alt)
            if unique.count >= 20 { break }
        }
        guard let main = unique.first else { return nil }
        return CinephileRecommendationResult(
            preview: main.preview,
            runtimeMinutes: main.runtimeMinutes,
            pitch: main.pitch,
            criteriaSummary: llmInterp.isEmpty ? "Sélection CinéChat Cloud pour « \(String(rawQ.prefix(65))) »." : llmInterp,
            alternatives: Array(unique.dropFirst().prefix(19))
        )
    }

    static func findRecommendation(
        ctx: CinephileQueryContext,
        apiKey: String?,
        excludedIds: Set<String>,
        excludedTitles: Set<String>,
        kidsMode: Bool
    ) async -> CinephileRecommendationResult? {
        func isExcl(_ id: String, _ type: String, _ name: String) -> Bool {
            let k = "\(type):\(id)"
            let nt = normTitle(name)
            return excludedIds.contains(k) || excludedIds.contains(id) || (!nt.isEmpty && excludedTitles.contains(nt))
        }

        let topicLabels = ctx.topics.compactMap { k in topicLibraries.first { $0.key == k }?.label }
        var sumParts = [ctx.type == "series" ? "Série" : "Film"]
        if let firstTopic = topicLabels.first { sumParts.append(firstTopic) }
        else if let sk = ctx.styleKey { sumParts.append(style(for: sk).label) }
        if let mr = ctx.maxRuntime { sumParts.append("≤ \(formatDuration(mr))") }
        if ctx.classic { sumParts.append("Classique") } else if ctx.recent { sumParts.append("Récent") }
        if ctx.niche { sumParts.append("De niche") }
        let summary = sumParts.joined(separator: " • ")

        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // 0) Moteur IA CinéChat 100 % Cloud (ZERO dépendance PC — fonctionne 24h/24)
        if !kidsMode,
           let cloudRes = await callCloudDirectCinechatBrain(ctx: ctx, apiKey: apiKey, excludedIds: excludedIds, excludedTitles: excludedTitles, summary: summary, isExcl: isExcl) {
            let enrichedMain = await StremioClient.shared.enrichPreviewFrench(cloudRes.preview, apiKey: apiKey)
            return CinephileRecommendationResult(
                preview: enrichedMain,
                runtimeMinutes: cloudRes.runtimeMinutes,
                pitch: cloudRes.pitch,
                criteriaSummary: cloudRes.criteriaSummary,
                alternatives: cloudRes.alternatives
            )
        }

        // 1) Bibliothèques thématiques universelles (K-Drama PDG/Famille, Yakuza, Mafia, Super-héros, Braquage, Sous-marin, Échecs, etc.)
        if !ctx.topics.isEmpty {
            let qFold = fold(ctx.lastQuery)
            let isHybridKdrama = (qFold.contains("kdrama") || qFold.contains("k-drama") || qFold.contains("k drama")) && qFold.contains("film")
            var scored: [(Double, TopicEntry, String)] = []
            for (tIdx, tKey) in ctx.topics.enumerated() {
                guard let lib = topicLibraries.first(where: { $0.key == tKey }) else { continue }
                for entry in lib.items {
                    if ctx.explicitType && !isHybridKdrama && entry.type != ctx.type { continue }
                    if isExcl(entry.id, entry.type, entry.name) { continue }
                    if let mr = ctx.maxRuntime, entry.runtime > mr { continue }
                    if ctx.classic && entry.year > 2005 { continue }
                    if ctx.recent && entry.year < 2015 { continue }
                    let sc = (tIdx == 0 ? 25.0 : 5.0) + (entry.type == ctx.type ? 20.0 : (isHybridKdrama ? 16.0 : 5.0)) + (Double(entry.rating) ?? 7.0) * 2.0 + Double.random(in: 0...5)
                    scored.append((sc, entry, lib.label))
                }
            }
            let sorted = scored.sorted { $0.0 > $1.0 }
            if let best = sorted.first {
                let chosen = best.1
                func toMeta(_ e: TopicEntry, _ l: String) -> MetaPreview {
                    MetaPreview(
                        id: e.id, type: e.type, name: e.name,
                        poster: "https://images.metahub.space/poster/medium/\(e.id)/img",
                        background: "https://images.metahub.space/background/medium/\(e.id)/img",
                        description: e.pitch, releaseInfo: String(e.year),
                        imdbRating: e.rating, genres: [l]
                    )
                }
                let raw = toMeta(chosen, best.2)
                let enriched = await StremioClient.shared.enrichPreviewFrench(raw, apiKey: apiKey)
                let pitch = buildPitch(preview: enriched, runtime: chosen.runtime, ctx: ctx, director: chosen.director, customNote: chosen.pitch)
                let alts = sorted.dropFirst().prefix(6).map { (_, e, l) -> CinephileAlternative in
                    let am = toMeta(e, l)
                    return CinephileAlternative(preview: am, runtimeMinutes: e.runtime, pitch: buildPitch(preview: am, runtime: e.runtime, ctx: ctx, director: e.director, customNote: e.pitch))
                }
                return CinephileRecommendationResult(preview: enriched, runtimeMinutes: chosen.runtime, pitch: pitch, criteriaSummary: summary, alternatives: alts)
            }
        }

        // 2) Recherche universelle « comme X », « avec/de Personne » ou mots-clés libres (TMDB + Wikipédia FR/Wikidata + Cinemeta)
        var specificCandidates: [MetaPreview] = []
        let epName = (ctx.type == "movie") ? "movie" : "tv"
        if !key.isEmpty && !ctx.referenceTitle.isEmpty,
           let qEnc = ctx.referenceTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let sr = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/search/multi?api_key=\(key)&language=fr-FR&query=\(qEnc)"),
           let sData = sr.data(using: .utf8),
           let sRoot = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
           let arr = sRoot["results"] as? [[String: Any]],
           let seed = arr.first(where: { let mt = $0["media_type"] as? String; return mt == "movie" || mt == "tv" }),
           let mt = seed["media_type"] as? String,
           let sid = seed["id"] as? Int {
            let recTxt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/\(mt)/\(sid)/recommendations?api_key=\(key)&language=fr-FR")
            specificCandidates.append(contentsOf: parseTmdbSimple(recTxt, type: mt == "tv" ? "series" : "movie").filter { !isExcl($0.id, $0.type, $0.name) })
        }
        if !key.isEmpty && !ctx.personName.isEmpty && specificCandidates.isEmpty,
           let pEnc = ctx.personName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let pr = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/search/person?api_key=\(key)&language=fr-FR&query=\(pEnc)"),
           let pData = pr.data(using: .utf8),
           let pRoot = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
           let pid = (pRoot["results"] as? [[String: Any]])?.first?["id"] as? Int,
           let cr = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/person/\(pid)/combined_credits?api_key=\(key)&language=fr-FR"),
           let cData = cr.data(using: .utf8),
           let cRoot = try? JSONSerialization.jsonObject(with: cData) as? [String: Any] {
            var works: [(Int, [String: Any])] = []
            for o in (cRoot["crew"] as? [[String: Any]]) ?? [] where (o["job"] as? String) == "Director" {
                works.append((((o["vote_count"] as? Int) ?? 0) + 500, o))
            }
            for o in (cRoot["cast"] as? [[String: Any]]) ?? [] {
                works.append(((o["vote_count"] as? Int) ?? 0, o))
            }
            for (_, o) in works.sorted(by: { $0.0 > $1.0 }).prefix(20) {
                let mt = ((o["media_type"] as? String) == "tv") ? "series" : "movie"
                if ctx.explicitType && mt != ctx.type { continue }
                guard let id = o["id"] as? Int else { continue }
                let title = ((mt == "movie" ? o["title"] : o["name"]) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !title.isEmpty && !isExcl("tmdb:\(id)", mt, title) {
                    let poster = (o["poster_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w500\($0)" }
                    let bg = (o["backdrop_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w1280\($0)" }
                    let rel = ((mt == "movie" ? o["release_date"] : o["first_air_date"]) as? String).map { String($0.prefix(4)) }
                    specificCandidates.append(MetaPreview(id: "tmdb:\(id)", type: mt, name: title, poster: poster, background: bg, description: o["overview"] as? String, releaseInfo: rel, imdbRating: nil, genres: nil))
                }
            }
        }
        let freeTerm = ctx.freeKeywords.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSpecificTopic = !ctx.topics.isEmpty || !ctx.referenceTitle.isEmpty || !ctx.personName.isEmpty || (!freeTerm.isEmpty && ctx.styleKey == nil)
        if !freeTerm.isEmpty && specificCandidates.isEmpty {
            if !key.isEmpty,
               let fEnc = freeTerm.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let kwTxt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/search/keyword?api_key=\(key)&query=\(fEnc)"),
               let kData = kwTxt.data(using: .utf8),
               let kRoot = try? JSONSerialization.jsonObject(with: kData) as? [String: Any],
               let kArr = kRoot["results"] as? [[String: Any]] {
                let ids = kArr.prefix(3).compactMap { $0["id"] as? Int }.map(String.init).joined(separator: "|")
                if !ids.isEmpty, let idEnc = ids.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                    let disc = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/discover/\(epName)?api_key=\(key)&language=fr-FR&with_keywords=\(idEnc)&sort_by=vote_count.desc&vote_average.gte=6.0")
                    specificCandidates.append(contentsOf: parseTmdbSimple(disc, type: ctx.type).filter { !isExcl($0.id, $0.type, $0.name) })
                }
            }
            if specificCandidates.isEmpty {
                let wiki = await searchWikipediaFrImdb(freeTerm, wantType: ctx.type)
                specificCandidates.append(contentsOf: wiki.filter { !isExcl($0.id, $0.type, $0.name) })
            }
            if specificCandidates.isEmpty, let fEnc = freeTerm.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
                let cmTxt = await StremioClient.shared.fetchRawString("https://v3-cinemeta.strem.io/catalog/\(ctx.type)/top/search=\(fEnc).json")
                specificCandidates.append(contentsOf: parseCinemeta(cmTxt, type: ctx.type).filter { !isExcl($0.id, $0.type, $0.name) }.prefix(10))
            }
        }
        if !specificCandidates.isEmpty, let chosen = specificCandidates.prefix(6).shuffled().first {
            let enriched = await StremioClient.shared.enrichPreviewFrench(chosen, apiKey: apiKey)
            return CinephileRecommendationResult(preview: enriched, runtimeMinutes: 0, pitch: buildPitch(preview: enriched, runtime: 0, ctx: ctx), criteriaSummary: summary)
        }
        let rawTopicFold = fold(ctx.topicQuery.isEmpty ? ctx.lastQuery : ctx.topicQuery)
        var rawHasSpecificConcept = false
        for (tag, pat) in cloudConceptRules {
            if cloudSpecificConcepts.contains(tag) && rawTopicFold.range(of: pat, options: .regularExpression) != nil {
                rawHasSpecificConcept = true
                break
            }
        }
        if hasSpecificTopic || rawHasSpecificConcept {
            return nil
        }

        let vaultMatches = curatedVault.filter { v in
            v.type == ctx.type &&
            !isExcl(v.id, v.type, v.name) &&
            (ctx.styleKey == nil || v.styles.contains(ctx.styleKey!)) &&
            (ctx.maxRuntime == nil || v.runtime <= ctx.maxRuntime!) &&
            (ctx.minRuntime == nil || v.runtime >= ctx.minRuntime!) &&
            (ctx.decadeStart == nil || (v.year >= ctx.decadeStart! && v.year <= (ctx.decadeEnd ?? 2099))) &&
            (!ctx.classic || v.year <= 2002) &&
            (!ctx.recent || v.year >= 2015) &&
            (ctx.lang == nil || v.lang == ctx.lang!)
        }.sorted { a, b in
            let sa = (ctx.niche && a.niche ? 25 : 0) + (ctx.classic && a.classic ? 20 : 0) + Int.random(in: 0...7)
            let sb = (ctx.niche && b.niche ? 25 : 0) + (ctx.classic && b.classic ? 20 : 0) + Int.random(in: 0...7)
            return sa > sb
        }

        if let chosen = vaultMatches.first, (ctx.niche || ctx.classic || key.isEmpty) {
            let raw = MetaPreview(
                id: chosen.id, type: chosen.type, name: chosen.name,
                poster: "https://images.metahub.space/poster/medium/\(chosen.id)/img",
                background: "https://images.metahub.space/background/medium/\(chosen.id)/img",
                description: chosen.pitch, releaseInfo: String(chosen.year),
                imdbRating: chosen.rating, genres: chosen.styles.map { style(for: $0).label }
            )
            let enriched = await StremioClient.shared.enrichPreviewFrench(raw, apiKey: apiKey)
            let pitch = buildPitch(preview: enriched, runtime: chosen.runtime, ctx: ctx, director: chosen.director, customNote: chosen.pitch)
            return CinephileRecommendationResult(preview: enriched, runtimeMinutes: chosen.runtime, pitch: pitch, criteriaSummary: summary)
        }

        var candidates: [MetaPreview] = []
        let opt = ctx.styleKey.map { style(for: $0) }
        if !key.isEmpty {
            let ep = (ctx.type == "movie") ? "movie" : "tv"
            let dKey = (ctx.type == "movie") ? "primary_release_date" : "first_air_date"
            var url = "https://api.themoviedb.org/3/discover/\(ep)?api_key=\(key)&language=fr-FR&include_adult=false&sort_by=\(ctx.niche ? "vote_average.desc" : "popularity.desc")"
            if let opt {
                if let g = (ctx.type == "movie" ? opt.tmdbMovieGenre : opt.tmdbTvGenre) { url += "&with_genres=\(g)" }
                if let l = opt.origLang { url += "&with_original_language=\(l)" }
            }
            if let l = ctx.lang { url += "&with_original_language=\(l)" }
            if let mr = ctx.maxRuntime { url += "&with_runtime.lte=\(mr)" }
            if let minR = ctx.minRuntime { url += "&with_runtime.gte=\(minR)" }
            if let ds = ctx.decadeStart {
                url += "&\(dKey).gte=\(ds)-01-01&\(dKey).lte=\(ctx.decadeEnd ?? (ds + 9))-12-31"
            } else if ctx.classic {
                url += "&\(dKey).lte=1999-12-31"
            } else if ctx.recent {
                url += "&\(dKey).gte=2018-01-01"
            }
            url += ctx.niche ? "&vote_average.gte=6.8&vote_count.gte=60&vote_count.lte=2200" : "&vote_average.gte=6.4&vote_count.gte=120"

            let page = Int.random(in: 1...6)
            var list = parseTmdbSimple(await StremioClient.shared.fetchRawString("\(url)&page=\(page)"), type: ctx.type)
            if list.isEmpty && page > 1 {
                list = parseTmdbSimple(await StremioClient.shared.fetchRawString("\(url)&page=1"), type: ctx.type)
            }
            candidates.append(contentsOf: list.filter { !isExcl($0.id, $0.type, $0.name) && (!kidsMode || StremioClient.isAllowedInKidsMode($0)) })
        }

        if candidates.isEmpty {
            let pool = await fetchDeepRandomPool(type: ctx.type, styleKey: ctx.styleKey ?? "all", apiKey: apiKey)
            candidates.append(contentsOf: pool.filter { m in
                guard !isExcl(m.id, m.type, m.name) else { return false }
                let yr = Int(firstMatch(#"\d{4}"#, in: m.releaseInfo ?? "")?.first ?? "") ?? 0
                if ctx.classic && yr > 2002 { return false }
                if ctx.recent && yr > 0 && yr < 2016 { return false }
                if let ds = ctx.decadeStart, yr > 0, (yr < ds || yr > (ctx.decadeEnd ?? 2099)) { return false }
                return !kidsMode || StremioClient.isAllowedInKidsMode(m)
            })
        }

        if candidates.isEmpty, let v = vaultMatches.first {
            let raw = MetaPreview(
                id: v.id, type: v.type, name: v.name,
                poster: "https://images.metahub.space/poster/medium/\(v.id)/img",
                background: "https://images.metahub.space/background/medium/\(v.id)/img",
                description: v.pitch, releaseInfo: String(v.year),
                imdbRating: v.rating, genres: v.styles.map { style(for: $0).label }
            )
            return CinephileRecommendationResult(preview: raw, runtimeMinutes: v.runtime, pitch: buildPitch(preview: raw, runtime: v.runtime, ctx: ctx, director: v.director, customNote: v.pitch), criteriaSummary: summary)
        }

        guard let chosen = candidates.shuffled().first else { return nil }
        let enriched = await StremioClient.shared.enrichPreviewFrench(chosen, apiKey: apiKey)
        var rt = 0
        if !key.isEmpty && enriched.id.hasPrefix("tmdb:") {
            let tid = String(enriched.id.dropFirst(5))
            let ep = (enriched.type == "movie") ? "movie" : "tv"
            if let dTxt = await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/\(ep)/\(tid)?api_key=\(key)&language=fr-FR"),
               let data = dTxt.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let r = obj["runtime"] as? Int, r > 0 { rt = r }
                else if let arr = obj["episode_run_time"] as? [Int], let r = arr.first, r > 0 { rt = r }
            }
        }
        return CinephileRecommendationResult(preview: enriched, runtimeMinutes: rt, pitch: buildPitch(preview: enriched, runtime: rt, ctx: ctx), criteriaSummary: summary)
    }

    private static func parseCinemeta(_ txt: String?, type: String) -> [MetaPreview] {
        guard let txt, let data = txt.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["metas"] as? [[String: Any]] else { return [] }
        return arr.compactMap { o in
            guard let id = o["id"] as? String, !id.isEmpty,
                  let name = o["name"] as? String, !name.isEmpty else { return nil }
            let poster = (o["poster"] as? String).flatMap { $0.hasPrefix("http") ? $0 : nil }
            let bg = (o["background"] as? String).flatMap { $0.hasPrefix("http") ? $0 : nil }
            let gs = o["genres"] as? [String]
            return MetaPreview(
                id: id, type: type, name: name, poster: poster, background: bg,
                description: o["description"] as? String,
                releaseInfo: o["releaseInfo"] as? String,
                imdbRating: o["imdbRating"] as? String,
                genres: StremioClient.translateGenres(gs)
            )
        }
    }

    private static func parseTmdbSimple(_ txt: String?, type: String) -> [MetaPreview] {
        guard let txt, let data = txt.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["results"] as? [[String: Any]] else { return [] }
        return arr.compactMap { o in
            guard let id = o["id"] as? Int, id > 0 else { return nil }
            let name = ((type == "movie" ? o["title"] : o["name"]) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let poster = (o["poster_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w500\($0)" }
            let bg = (o["backdrop_path"] as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/w1280\($0)" }
            let rel = (type == "movie" ? o["release_date"] : o["first_air_date"]) as? String ?? ""
            let yr = rel.count >= 4 ? String(rel.prefix(4)) : nil
            let vote = o["vote_average"] as? Double ?? 0
            return MetaPreview(
                id: "tmdb:\(id)", type: type, name: name, poster: poster, background: bg,
                description: (o["overview"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                releaseInfo: yr,
                imdbRating: vote > 0 ? String(format: "%.1f", vote) : nil,
                genres: nil
            )
        }
    }
}

/// Contrôleur vocal natif (Synthèse vocale française AVSpeechSynthesizer sur iOS/iPadOS/macOS/tvOS + Reconnaissance vocale SFSpeechRecognizer sur iOS/iPadOS/macOS)
@MainActor
final class CinephileVoiceController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    @Published var isSpeaking: Bool = false
    @Published var isListening: Bool = false
    @Published var liveTranscript: String = ""
    @Published var voiceError: String? = nil

    private let synthesizer = AVSpeechSynthesizer()
    private var neuralAudioPlayer: AVAudioPlayer?
    private var neuralSpeechTask: Task<Void, Never>?
    var lastSpokenText: String = ""

    #if os(iOS)
    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?
    private var onFinalRecognized: ((String) -> Void)?
    #endif

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String, preferredVoice: String = "fr-FR-VivienneMultilingualNeural", autoEnabled: Bool = true, force: Bool = false) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        stopSpeaking()
        lastSpokenText = clean
        if !force && !autoEnabled { return }

        let safeVoice = (!preferredVoice.isEmpty && preferredVoice != "fr-FR-HenriNeural")
            ? preferredVoice
            : "fr-FR-VivienneMultilingualNeural"
        isSpeaking = true
        neuralSpeechTask = Task { [weak self] in
            let mp3 = await EdgeNeuralTtsClient.shared.synthesize(text: String(clean.prefix(360)), voice: safeVoice, rate: 1.02)
            guard !Task.isCancelled, let self else { return }
            if let mp3, mp3.count >= 128 {
                #if canImport(AVFoundation)
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
                try? AVAudioSession.sharedInstance().setActive(true)
                #endif
                if let player = try? AVAudioPlayer(data: mp3) {
                    player.delegate = self
                    self.neuralAudioPlayer = player
                    player.prepareToPlay()
                    if player.play() {
                        return
                    }
                }
            }
            guard !Task.isCancelled else { return }
            #if canImport(AVFoundation)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
            let utt = AVSpeechUtterance(string: clean)
            utt.voice = AVSpeechSynthesisVoice.speechVoices().first(where: { $0.language.hasPrefix("fr") && $0.quality == .premium })
                ?? AVSpeechSynthesisVoice.speechVoices().first(where: { $0.language.hasPrefix("fr") && $0.quality == .enhanced })
                ?? AVSpeechSynthesisVoice(language: "fr-FR")
            utt.rate = 0.50
            self.synthesizer.speak(utt)
        }
    }

    func stopSpeaking() {
        neuralSpeechTask?.cancel()
        neuralSpeechTask = nil
        if let player = neuralAudioPlayer {
            player.stop()
            neuralAudioPlayer = nil
        }
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }

    #if os(iOS)
    func toggleListening(onFinal: @escaping (String) -> Void) {
        if isListening {
            finishListeningAndEmit()
            return
        }
        stopSpeaking()
        voiceError = nil
        liveTranscript = ""
        onFinalRecognized = onFinal

        SFSpeechRecognizer.requestAuthorization { [weak self] auth in
            Task { @MainActor in
                guard let self else { return }
                guard auth == .authorized else {
                    self.voiceError = "Autorisez la reconnaissance vocale dans Réglages pour parler à l'assistant."
                    return
                }
                AVAudioApplication.requestRecordPermission { granted in
                    Task { @MainActor in
                        if granted {
                            self.beginAudioRecognition()
                        } else {
                            self.voiceError = "Autorisez le microphone dans Réglages pour parler à l'assistant."
                        }
                    }
                }
            }
        }
    }

    private func beginAudioRecognition() {
        stopListeningInternal()
        guard let speechRecognizer, speechRecognizer.isAvailable else {
            voiceError = "Reconnaissance vocale temporairement indisponible."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            recognitionRequest = req

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                req.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            isListening = true

            recognitionTask = speechRecognizer.recognitionTask(with: req) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.liveTranscript = result.bestTranscription.formattedString
                        self.silenceTimer?.invalidate()
                        self.silenceTimer = Timer.scheduledTimer(withTimeInterval: 1.7, repeats: false) { _ in
                            Task { @MainActor in self.finishListeningAndEmit() }
                        }
                        if result.isFinal {
                            self.finishListeningAndEmit()
                        }
                    } else if error != nil {
                        self.finishListeningAndEmit()
                    }
                }
            }
        } catch {
            voiceError = "Impossible d'activer le microphone."
            stopListeningInternal()
        }
    }

    private func finishListeningAndEmit() {
        let spoken = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        let cb = onFinalRecognized
        stopListeningInternal()
        if !spoken.isEmpty {
            cb?(spoken)
        }
    }

    func stopListeningInternal() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isListening = false
    }
    #endif
}
