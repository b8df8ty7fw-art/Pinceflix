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
        RandomStyleOption(key: "music", label: "Musique", cinemetaGenre: "Music", tmdbMovieGenre: "10402", tmdbTvGenre: "10402", origLang: nil, keywords: ["musique", "musical", "concert", "chanson", "rock", "jazz"])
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
            return parseCinemeta(await StremioClient.shared.fetchRawString("https://v3-cinemeta.strem.io/catalog/\(type)/top/genre=\(encGenre)&skip=\(skip1).json"), type: type)
        }()
        async let b: [MetaPreview] = {
            guard styleKey != "kdrama" else { return [] }
            return parseCinemeta(await StremioClient.shared.fetchRawString("https://v3-cinemeta.strem.io/catalog/\(type)/top/genre=\(encGenre)&skip=\(skip2).json"), type: type)
        }()
        async let c: [MetaPreview] = {
            guard styleKey == "all" else { return [] }
            return parseCinemeta(await StremioClient.shared.fetchRawString("https://v3-cinemeta.strem.io/catalog/\(type)/imdbRating/skip=\(skipRated).json"), type: type)
        }()
        async let d: [MetaPreview] = {
            guard let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return [] }
            let ep = (type == "movie") ? "movie" : "tv"
            let gVal: String? = (styleKey != "all")
                ? (type == "movie" ? opt.tmdbMovieGenre : opt.tmdbTvGenre)
                : (type == "movie"
                    ? ["28","12","16","35","80","99","18","14","36","27","9648","10749","878","53","10752","37"].randomElement()
                    : ["10759","16","35","80","99","18","9648","10765","10768","37"].randomElement())
            let sort = ["vote_average.desc", "vote_count.desc", "popularity.desc", "primary_release_date.desc"].randomElement() ?? "popularity.desc"
            let page = Int.random(in: 1...35)
            let minY = Int.random(in: 1965...2022)
            let dateP = (type == "movie") ? "primary_release_date.gte=\(minY)-01-01" : "first_air_date.gte=\(minY)-01-01"
            let langP = opt.origLang.map { "&with_original_language=\($0)" } ?? ""
            let gQ = gVal.map { "&with_genres=\($0)" } ?? ""
            return parseTmdbSimple(await StremioClient.shared.fetchRawString("https://api.themoviedb.org/3/discover/\(ep)?api_key=\(key)&language=fr-FR\(gQ)&sort_by=\(sort)&vote_count.gte=25&\(dateP)\(langP)&page=\(page)"), type: type)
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

    private static var cachedGatewayUrl: String = ""
    private static var cachedGatewayAt: Date = .distantPast

    private static func resolveUniversalGatewayUrl() async -> String {
        if !cachedGatewayUrl.isEmpty && Date().timeIntervalSince(cachedGatewayAt) < 300 {
            return cachedGatewayUrl
        }
        let ts = Int(Date().timeIntervalSince1970)
        guard let url = URL(string: "https://gist.githubusercontent.com/b8df8ty7fw-art/e7a0f88b59d4d410e66be60768bfa6ba/raw/pirateflix-gateway.json?ts=\(ts)") else {
            return cachedGatewayUrl
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3.5
        req.setValue("PirateFlix-Apple/6.2", forHTTPHeaderField: "User-Agent")
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let cloud = (obj["cloudUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           cloud.hasPrefix("https://") {
            cachedGatewayUrl = cloud.hasSuffix("/") ? String(cloud.dropLast()) : cloud
            cachedGatewayAt = Date()
        }
        return cachedGatewayUrl
    }

    private static func callRemoteUniversalBrain(
        ctx: CinephileQueryContext,
        apiKey: String?,
        excludedIds: Set<String>,
        excludedTitles: Set<String>,
        summary: String,
        isExcl: (String, String, String) -> Bool
    ) async -> CinephileRecommendationResult? {
        let rawQ = (ctx.lastQuery.isEmpty ? ctx.topicQuery : ctx.lastQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawQ.isEmpty else { return nil }
        let gw = await resolveUniversalGatewayUrl()
        guard !gw.isEmpty, let url = URL(string: "\(gw)/cinechat/recommend") else { return nil }

        let qFold = fold(rawQ)
        let isHybridKdrama = (qFold.contains("kdrama") || qFold.contains("k-drama") || qFold.contains("k drama")) && qFold.contains("film")
        var body: [String: Any] = [
            "query": rawQ,
            "type": (ctx.explicitType && !isHybridKdrama) ? ctx.type : "",
            "tmdbKey": apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            "excludedIds": Array(excludedIds),
            "excludedTitles": Array(excludedTitles),
            "classic": ctx.classic,
            "recent": ctx.recent
        ]
        if let mr = ctx.maxRuntime { body["maxRuntime"] = mr }
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12.0
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("PirateFlix-Apple/6.5", forHTTPHeaderField: "User-Agent")
        req.httpBody = bodyData

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (root["ok"] as? Bool) == true,
              let pickObj = root["pick"] as? [String: Any] else { return nil }

        func parseAlt(_ o: [String: Any]) -> CinephileAlternative? {
            guard let id = (o["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty,
                  let name = (o["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
            let t = ((o["type"] as? String)?.isEmpty == false ? (o["type"] as! String) : ctx.type)
            if isExcl(id, t, name) { return nil }
            let poster = (o["poster"] as? String).flatMap { $0.hasPrefix("http") ? $0 : nil }
                ?? (id.hasPrefix("tt") ? "https://images.metahub.space/poster/medium/\(id)/img" : nil)
            let bg = (o["background"] as? String).flatMap { $0.hasPrefix("http") ? $0 : nil }
                ?? (id.hasPrefix("tt") ? "https://images.metahub.space/background/medium/\(id)/img" : nil)
            let genres = StremioClient.translateGenres(o["genres"] as? [String])
            let meta = MetaPreview(
                id: id, type: t, name: name, poster: poster, background: bg,
                description: (o["description"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                releaseInfo: (o["releaseInfo"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                imdbRating: (o["imdbRating"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                genres: genres
            )
            let rt = (o["runtimeMinutes"] as? Int) ?? (o["runtime"] as? Int) ?? 0
            let pitch = ((o["pitch"] as? String)?.isEmpty == false ? (o["pitch"] as! String) : buildPitch(preview: meta, runtime: rt, ctx: ctx))
            return CinephileAlternative(preview: meta, runtimeMinutes: rt, pitch: pitch)
        }

        guard let mainPick = parseAlt(pickObj) else { return nil }
        let altsRaw = (root["alternatives"] as? [[String: Any]]) ?? []
        let alts = Array(altsRaw.compactMap(parseAlt).prefix(19))
        let interp = (root["interpretation"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return CinephileRecommendationResult(
            preview: mainPick.preview,
            runtimeMinutes: mainPick.runtimeMinutes,
            pitch: mainPick.pitch,
            criteriaSummary: (interp?.isEmpty == false ? interp! : summary),
            alternatives: alts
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

        // 0) Cerveau Universel CinéChat serveur (multi-facettes : origine + concepts + TMDB AND/OR + Wikipédia EN/FR + multi-choix)
        if !kidsMode,
           let remote = await callRemoteUniversalBrain(ctx: ctx, apiKey: apiKey, excludedIds: excludedIds, excludedTitles: excludedTitles, summary: summary, isExcl: isExcl) {
            let enrichedMain = await StremioClient.shared.enrichPreviewFrench(remote.preview, apiKey: apiKey)
            return CinephileRecommendationResult(
                preview: enrichedMain,
                runtimeMinutes: remote.runtimeMinutes,
                pitch: remote.pitch,
                criteriaSummary: remote.criteriaSummary,
                alternatives: remote.alternatives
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
        if hasSpecificTopic && ctx.styleKey == nil {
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
