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
    var styleKey: String? = nil
    var maxRuntime: Int? = nil
    var minRuntime: Int? = nil
    var classic: Bool = false
    var recent: Bool = false
    var niche: Bool = false
    var decadeStart: Int? = nil
    var decadeEnd: Int? = nil
    var lang: String? = nil
    var lastQuery: String = ""
}

struct CinephileRecommendationResult {
    let preview: MetaPreview
    let runtimeMinutes: Int
    let pitch: String
    let criteriaSummary: String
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

    static func parseFrenchVoiceQuery(_ rawText: String, previous: CinephileQueryContext, defaultType: String) -> CinephileQueryContext {
        let q = fold(rawText)
        let isFollowUp = q.range(of: #"\b(un autre|une autre|autre chose|pas celui|pas celle|deja vu|suivant|prochain|encore un|autre proposition|change)\b"#, options: .regularExpression) != nil && q.count < 48
        let isRefine = q.range(of: #"\b(plutot|plus court|plus long|plus recent|plus vieux|plus ancien|moins connu|plus niche|en serie|en film|a la place|sinon|un peu plus)\b"#, options: .regularExpression) != nil
        var ctx = (isFollowUp || isRefine) ? previous : CinephileQueryContext(type: defaultType)
        ctx.lastQuery = rawText

        if q.range(of: #"\b(serie|series|mini-serie|mini serie|episodes?|saisons?)\b"#, options: .regularExpression) != nil {
            ctx.type = "series"
        } else if q.range(of: #"\b(film|films|long metrage|long-metrage|cinema)\b"#, options: .regularExpression) != nil {
            ctx.type = "movie"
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

        var sumParts = [ctx.type == "series" ? "Série" : "Film"]
        if let sk = ctx.styleKey { sumParts.append(style(for: sk).label) }
        if let mr = ctx.maxRuntime { sumParts.append("≤ \(formatDuration(mr))") }
        if ctx.classic { sumParts.append("Classique") } else if ctx.recent { sumParts.append("Récent") }
        if ctx.niche { sumParts.append("De niche") }
        let summary = sumParts.joined(separator: " • ")

        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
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
