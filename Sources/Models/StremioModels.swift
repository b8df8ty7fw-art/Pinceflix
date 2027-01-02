import Foundation

struct WatchProgress: Codable, Identifiable, Equatable {
    var id: String { episodeId ?? item.uniqueKey }
    let item: MetaPreview
    let episodeId: String?
    let episodeTitle: String?
    let positionSeconds: Double
    let durationSeconds: Double
    let updatedAt: Date
    var isUpNext: Bool? = nil

    var progressFraction: Double {
        if isUpNext == true { return 0.04 }
        guard durationSeconds > 1 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }
}

struct AddonProfile: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var manifestURL: String
    var colorHex: String? = "#B91C1C"
    var tmdbApiKey: String? = nil
    var nuvioProfileIndex: Int? = nil
    var isTvMode: Bool? = nil
    var isKidsMode: Bool? = nil
    var extraManifestURLs: [String]? = nil
    var avatarImageBase64: String? = nil
    var avatarImageUrl: String? = nil
}

struct TvChannelItem: Codable, Identifiable, Hashable {
    let id: String
    let type: String
    let name: String
    let logo: String?
    let category: String
    let genres: [String]
    let channelNumber: Int
    let sourceBaseUrl: String

    var uniqueKey: String { "\(type):\(id)" }

    func toMetaPreview() -> MetaPreview {
        MetaPreview(
            id: id,
            type: type,
            name: name,
            poster: logo,
            background: logo,
            description: category,
            releaseInfo: nil,
            imdbRating: nil,
            genres: genres
        )
    }
}

struct StremioManifest: Codable {
    let id: String
    let name: String
    let version: String?
    let description: String?
    let catalogs: [CatalogDescriptor]?
}

struct CatalogDescriptor: Codable, Identifiable, Hashable {
    let type: String
    let id: String
    let name: String?
    let extra: [CatalogExtra]?

    var uniqueKey: String { "\(type)|\(id)" }
    var displayName: String { name ?? id }

    var isSearchable: Bool {
        guard let extra else { return false }
        let hasSearch = extra.contains { $0.name.lowercased() == "search" }
        let hasOtherRequired = extra.contains { ($0.isRequired ?? false) && $0.name.lowercased() != "search" }
        return hasSearch && !hasOtherRequired
    }

    var isHomeVisible: Bool {
        guard let extra else { return true }
        return !extra.contains { $0.isRequired ?? false }
    }

    var isTvCatalog: Bool {
        let t = type.lowercased()
        let n = "\(name ?? "") \(id)".lowercased()
        let tvTypes: Set<String> = ["tv", "channel", "channels", "live", "iptv", "radio", "events", "sports"]
        if tvTypes.contains(t) { return true }
        if t == "movie" || t == "series" || t == "anime" {
            let keywords = ["tv", "tnt", "chaîne", "chaine", "live", "direct", "iptv", "canal+", "bein", "rmc", "tf1"]
            return keywords.contains { n.contains($0) }
        }
        return true
    }
}

struct CatalogExtra: Codable, Hashable {
    let name: String
    let isRequired: Bool?
    let options: [String]?
}

struct CatalogResponse: Codable {
    let metas: [MetaPreview]?
}

struct MetaPreview: Codable, Identifiable, Hashable {
    let id: String
    let type: String
    let name: String
    let poster: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let imdbRating: String?
    let genres: [String]?
    var logo: String? = nil

    var uniqueKey: String { "\(type):\(id)" }

    /// Détecte une fiche incomplète (titre brut type `tmdb:12345` / `tt12345` ou affiche absente)
    var needsMetadataRepair: Bool {
        let trimmedPoster = poster?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedPoster.isEmpty { return true }
        return Self.looksLikeRawID(name, id: id)
    }

    static func looksLikeRawID(_ title: String, id: String? = nil) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return true }
        if let id, !id.isEmpty, t.caseInsensitiveCompare(id) == .orderedSame { return true }
        let low = t.lowercased()
        if low.hasPrefix("tmdb:") || low.hasPrefix("imdb:") || low.hasPrefix("kitsu:") || low.hasPrefix("mal:") || low.hasPrefix("trakt:") {
            return true
        }
        if low.hasPrefix("tt"), low.count >= 6, low.dropFirst(2).allSatisfy(\.isNumber) {
            return true
        }
        if t.allSatisfy(\.isNumber) { return true }
        return false
    }
}

struct MetaResponse: Codable {
    let meta: MetaDetail?
}

struct MetaDetail: Codable, Identifiable {
    let id: String
    let type: String
    let name: String
    let poster: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let imdbRating: String?
    let genres: [String]?
    let runtime: String?
    let videos: [VideoEpisode]?
    let imdb_id: String?
    let original_language: String?
    let country: String?
    let language: String?
    let status: String?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let rawReleaseInfo: String?

    init(
        id: String,
        type: String,
        name: String,
        poster: String?,
        background: String?,
        description: String?,
        releaseInfo: String?,
        imdbRating: String?,
        genres: [String]?,
        runtime: String?,
        videos: [VideoEpisode]?,
        imdb_id: String? = nil,
        original_language: String? = nil,
        country: String? = nil,
        language: String? = nil,
        status: String? = nil,
        numberOfSeasons: Int? = nil,
        numberOfEpisodes: Int? = nil,
        rawReleaseInfo: String? = nil
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.poster = poster
        self.background = background
        self.description = description
        self.releaseInfo = releaseInfo
        self.imdbRating = imdbRating
        self.genres = genres
        self.runtime = runtime
        self.videos = videos
        self.imdb_id = imdb_id
        self.original_language = original_language
        self.country = country
        self.language = language
        self.status = status
        self.numberOfSeasons = numberOfSeasons
        self.numberOfEpisodes = numberOfEpisodes
        self.rawReleaseInfo = rawReleaseInfo ?? releaseInfo
    }
}

struct VideoEpisode: Codable, Identifiable, Hashable {
    let id: String
    let title: String?
    let name: String?
    let season: Int?
    let episode: Int?
    let released: String?
    let overview: String?
    let thumbnail: String?

    var displayTitle: String {
        let epTitle = title ?? name ?? "Épisode \(episode ?? 0)"
        if let s = season, let e = episode {
            return String(format: "S%02dE%02d • %@", s, e, epTitle)
        }
        return epTitle
    }
}

struct StreamsResponse: Codable {
    let streams: [StremioStream]?
}

struct StreamBehaviorHints: Codable {
    let filename: String?
    let bingeGroup: String?
}

struct StremioStream: Codable, Identifiable {
    var id: String { (url ?? "") + (name ?? "") + (title ?? "") + (description ?? "") }
    let name: String?
    let title: String?
    let description: String?
    let url: String?
    let infoHash: String?
    let sources: [String]?
    let behaviorHints: StreamBehaviorHints?

    init(
        name: String?,
        title: String?,
        description: String?,
        url: String?,
        infoHash: String? = nil,
        sources: [String]? = nil,
        behaviorHints: StreamBehaviorHints? = nil
    ) {
        self.name = name
        self.title = title
        self.description = description
        self.url = url
        self.infoHash = infoHash
        self.sources = sources
        self.behaviorHints = behaviorHints
    }

    var displayName: String {
        (name ?? "Flux").replacingOccurrences(of: "\n", with: " ")
    }

    var displayDetails: String {
        (description ?? title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Bouclier Anti-P2P & HTTPS strict :
    /// Bloque 100 % des flux BitTorrent/P2P (infoHash, magnet:, .torrent, trackers, marqueurs [P2P]),
    /// exige HTTPS chiffré pour les films & séries, et bloque les IP privées ainsi que les exécutables.
    func isSafeDirectStream(allowHttpLiveTv: Bool = false) -> Bool {
        if let ih = infoHash?.trimmingCharacters(in: .whitespacesAndNewlines), !ih.isEmpty {
            return false
        }
        if let srcs = sources, srcs.contains(where: {
            let l = $0.lowercased()
            return l.hasPrefix("tracker:") || l.hasPrefix("dht:")
        }) {
            return false
        }
        guard let rawUrl = url?.trimmingCharacters(in: .whitespacesAndNewlines), !rawUrl.isEmpty else {
            return false
        }
        let low = rawUrl.lowercased()
        if low.hasPrefix("magnet:") || low.hasPrefix("bittorrent:") || low.hasPrefix("udp:") ||
            low.hasPrefix("dht:") || low.hasPrefix("file:") || low.hasPrefix("javascript:") || low.hasPrefix("data:") ||
            low.contains("btih:") {
            return false
        }
        guard let parsed = URL(string: rawUrl), let scheme = parsed.scheme?.lowercased() else {
            return false
        }
        if allowHttpLiveTv {
            guard scheme == "https" || scheme == "http" else { return false }
        } else {
            guard scheme == "https" else { return false }
        }
        guard let host = parsed.host?.lowercased(), !host.isEmpty else { return false }
        if host.range(of: #"^(?:localhost|0\.0\.0\.0|127\.|10\.|192\.168\.|169\.254\.|172\.(?:1[6-9]|2\d|3[01])\.|::1|::ffff:|fc[0-9a-f]{2}:|fd[0-9a-f]{2}:|fe80:|metadata\.google\.internal$|.*\.local$|.*\.internal$|\d+$|0x[0-9a-f]+$)"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return false
        }
        if parsed.path.range(of: #"\.(?:torrent|exe|msi|apk|dmg|pkg|bat|cmd|sh|scr|vbs|jar|iso|dll|com|zip|rar|7z|tar|gz|php|html|htm|svg)$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return false
        }
        if !allowHttpLiveTv {
            let blob = "\(name ?? "") \(title ?? "") \(description ?? "")"
            if blob.range(of: #"(?:\[\s*p2p\s*\]|\bp2p\b|direct[\s._-]*torrent|uncached[\s._-]*p2p|⚡\s*p2p|bittorrent|magnet:)"#, options: [.regularExpression, .caseInsensitive]) != nil {
                return false
            }
        }
        return true
    }

    var playableURL: URL? {
        guard isSafeDirectStream(allowHttpLiveTv: true), let url, let parsed = URL(string: url) else {
            return nil
        }
        return parsed
    }
}

struct SubtitlesResponse: Codable {
    let subtitles: [StremioSubtitle]?
}

struct StremioSubtitle: Codable, Identifiable, Hashable {
    let id: String
    let url: String
    let lang: String?

    var isFrench: Bool {
        let l = (lang ?? "").lowercased()
        return l == "fre" || l == "fra" || l == "fr" || l.hasPrefix("fr-") || l.contains("french") || l.contains("fran")
    }

    var displayLabel: String {
        let l = (lang ?? "Inconnu").uppercased()
        return isFrench ? "Français (\(l))" : l
    }
}

struct CastMember: Identifiable, Hashable {
    let id: String
    let name: String
    let roleFr: String
    let character: String?
    let photoUrl: String?
    let tmdbPersonId: Int?
    let wikidataId: String?
    let isDirectorMode: Bool

    init(
        id: String,
        name: String,
        roleFr: String,
        character: String? = nil,
        photoUrl: String? = nil,
        tmdbPersonId: Int? = nil,
        wikidataId: String? = nil,
        isDirectorMode: Bool = false
    ) {
        self.id = id
        self.name = name
        self.roleFr = roleFr
        self.character = character
        self.photoUrl = photoUrl
        self.tmdbPersonId = tmdbPersonId
        self.wikidataId = wikidataId
        self.isDirectorMode = isDirectorMode
    }
}

struct PersonCredit: Identifiable, Hashable {
    var id: String { "\(preview.uniqueKey)_\(year ?? "")_\(runtimeMinutes)" }
    let preview: MetaPreview
    let roleFr: String?
    let year: String?
    let runtimeMinutes: Int

    init(preview: MetaPreview, roleFr: String?, year: String?, runtimeMinutes: Int = 0) {
        self.preview = preview
        self.roleFr = roleFr
        self.year = year
        self.runtimeMinutes = runtimeMinutes
    }
}

struct DirectorSagaSuggestion: Identifiable, Hashable {
    var id: String { "\(sagaName)_\(sourceWorkTitle)" }
    let sagaName: String
    let sourceWorkTitle: String
    let items: [PersonCredit]
}

struct DirectorFilmographyBuckets {
    let features: [PersonCredit]
    let mediums: [PersonCredit]
    let shorts: [PersonCredit]
    let series: [PersonCredit]
    let sagas: [DirectorSagaSuggestion]

    var totalDirectedCount: Int {
        features.count + mediums.count + shorts.count + series.count
    }
}

struct AlphanemaDirectorEntry: Identifiable, Hashable {
    var id: String { "\(name.lowercased())_\(tmdbId ?? 0)_\(wikidataId ?? "")" }
    let name: String
    let tmdbId: Int?
    let wikidataId: String?
    let score: Int

    init(name: String, tmdbId: Int?, wikidataId: String?, score: Int = 0) {
        self.name = name
        self.tmdbId = tmdbId
        self.wikidataId = wikidataId
        self.score = score
    }

    var letter: String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard let ch = folded.first, ch >= "A" && ch <= "Z" else { return "#" }
        return String(ch)
    }
}

struct PersonProfile {
    let name: String
    let photoUrl: String?
    let professionFr: String?
    let birthInfoFr: String?
    let biographyFr: String?
    let filmography: [PersonCredit]
    let directorBuckets: DirectorFilmographyBuckets?

    init(
        name: String,
        photoUrl: String?,
        professionFr: String?,
        birthInfoFr: String?,
        biographyFr: String?,
        filmography: [PersonCredit],
        directorBuckets: DirectorFilmographyBuckets? = nil
    ) {
        self.name = name
        self.photoUrl = photoUrl
        self.professionFr = professionFr
        self.birthInfoFr = birthInfoFr
        self.biographyFr = biographyFr
        self.filmography = filmography
        self.directorBuckets = directorBuckets
    }
}

